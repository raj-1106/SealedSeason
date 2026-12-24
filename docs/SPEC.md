# SealedSeason spec

`contracts/SealedSeason.sol` (solc 0.8.27, `ZamaBscConfig`). An incentive vault over an ERC-7984 token (cUSDC).
Users deposit encrypted amounts. A pre-funded reward pool is split by points computed from encrypted weights, caps
and thresholds that stay sealed until the season ends. Unaudited.

## Points

For user u, with public `checkins[u]` and public `held[u]`:

    P = w1 * min(acc, c1) + (acc >= minAcc ? w2 * min(c2, checkins) + (held ? w3 : 0) : 0)
    tier = [P >= t1] + [P >= t2] + [P >= t3]            (0..3, encrypted)
    reward = floor(P * pool / total)                    (total = sum of all P)

- `w1..w3` are drawn at `setup` as `base_i + randEuint64(2^k_i)`, so `w_i` is in `[base_i, base_i + 2^k_i)`. They are
  allowed to the contract only. The operator gets no ACL on them.
- `c1, c2, t1<=t2<=t3` are encrypted operator inputs (order of thresholds is not enforced). `setup` clamps
  `c1 = min(c1, maxC1)`.
- `minAcc` (public constructor value, must be > 0 and should be meaningfully large: 1 base unit held for 1 second clears a minAcc of 1) gates the f2 and f3 terms: below it a user earns only `w1 * min(acc, c1)`.
- `acc` is the time-integral of balance: units are **token base units x seconds** (cUSDC has 6 decimals).
  `acc += bal * dt` with `dt = min(now, end) - last`. A same-block deposit and withdraw accrues nothing.
- `checkins` counts `refreshTier()` calls (at most one per epoch), not "epochs with balance". Balance is encrypted, so
  the contract cannot test it.
- `held` is set on a user's first deposit and cleared by any `withdraw` call. It is never set again.

## Interface

Constructor `(token, start, end, epochLen, pool, base[3], k[3], minAcc, maxC1, maxParticipants)`. Reverts `BadConfig`
unless `start < end`, `epochLen > 0`, `(end - start) % epochLen == 0`, `base_i >= 1`, `1 <= k_i <= 16`, `pool > 0`,
`token != 0`, `maxParticipants > 0` and `maxParticipants * perUserMax < 2^64`, where
`perUserMax = (base1 + 2^k1 - 1) * maxC1 + (base2 + 2^k2 - 1) * numEpochs + (base3 + 2^k3 - 1)`.
`operator = msg.sender`. `numEpochs = (end - start) / epochLen`.

| Function | Who / when | Effect |
|---|---|---|
| `setup(caps[2], thresholds[3], proof)` | operator, `now < start`, once | store c, t, draw w, total = 0 |
| `fundPool()` | operator, `now < start`, once, after setup | pull `pool` via `confidentialTransferFrom`; operator must `setOperator(season, until)` first |
| `deposit(amount, proof)` | anyone, `start <= now < end`, setup and funded | pull `amount` via `confidentialTransferFrom` (caller must `setOperator` first); `bal += transferred` |
| `withdraw(amount, proof)` | participant, in window | transfers `min(amount, bal)`; clears `held` |
| `refreshTier()` | participant, in window, once per epoch | `checkins++`, recompute tier (user can decrypt) |
| `finalize(users[])` | anyone, `now >= end` | per new participant: accrue to end, store P, `total += P`; others skipped |
| `requestReveal()` | anyone, once, all participants finalized | makes 10 handles publicly decryptable |
| `submitReveal(cleartexts, proof)` | anyone, once | `FHE.checkSignatures`, stores values, sets `rewardsEnabled` |
| `claim()` | participant, once, after reveal | pays `bal + reward` |
| `emergencyWithdraw()` | participant, once, `now >= end + 7 days`, reveal not submitted | returns `bal` only, reward forfeited; blocks `claim` |

Reveal handle order (`revealHandles()`): `w1, w2, w3, c1, c2, t1, t2, t3, total, funded`.

`rewardsEnabled = fundedClear == pool && totalClear > 0`. The overflow bound is enforced in the constructor instead
(no reveal-time check). If rewards are disabled, `claim` returns principal only (reward = 0). Principal is returned at
`claim`, or by `emergencyWithdraw()` after `end + 7 days` if the reveal never happens (reward forfeited).
A participant who calls `emergencyWithdraw` (only possible if the reveal is more than 7 days late) can still be
finalized, but finalize accrues on a zero balance, so their points freeze at the pre-rescue value. Those frozen points
stay in `total`; the inflation is only that amount. The others are paid floor(P*pool/total) against it,
and the forfeited share stays locked in the contract, because the operator has no recovery path. The sum of rewards is
still <= pool. This is not fixed in v1.

Views, events and custom errors are in the contract. `epoch()` reverts outside `[start, end)`.

## Lifecycle

1. Deploy (operator). Public: window, epoch length, pool size, weight ranges.
2. `setup`, then operator `token.setOperator(season, until)` and `fundPool`, all before `start`.
3. Users `setOperator`, then deposit, withdraw, refresh during `[start, end)`.
4. After `end`: `finalize` in batches, `requestReveal`, KMS public decryption (off chain), `submitReveal`, `claim`.

Principal is locked after `end` until `submitReveal` (or `emergencyWithdraw` from `end + 7 days`). A user cannot
withdraw after `end`; they claim.

## Limits (stated, not all enforced)

- **Overflow bound.** Per user, `bal x season length` must stay below 2^64 (base units x seconds). It is not
  enforced. If it wraps, `acc` wraps; since `min(acc, c1)` bounds f1, a wrap can only change that user's own points.
  The total cannot overflow: the constructor requires `maxParticipants * perUserMax < 2^64` and `c1 <= maxC1`.
  Example: 1e12 base units (1e6 USDC at 6 decimals) held for 432,000 s (5 days) is 4.32e17, under 2^64 (about 1.8e19).
- **`finalize` batch size.** 2,583,032 HCU for one user and 19,215,224 for 7 (about 2.74M per user): 7 users fit
  under the 20M per transaction cap, 8 do not (`test_hcuFinalizeEightUsersExceedsTxCap`, docs/HCU.md). Batch 7 or fewer.
- **Participant list is capped, not free.** At most `maxParticipants` addresses join, and a zero deposit still takes
  a slot (slot squatting). Each participant adds finalize work, and the season cannot reveal until every participant
  is finalized.
- **No operator recovery.** If rewards are disabled (shortfall, zero total), or the reveal never happens, the pool
  stays in the contract. There is no sweep function in this version.
- **Shortfall.** If the operator is short at `fundPool`, the token moves 0, `funded` decrypts to 0 and rewards are
  disabled.
- **Token.** `token` is trusted to be a plain ERC-7984 with no hooks on `confidentialTransfer(From)`.
