# SealedSeason spec (v2)

`contracts/SealedSeason.sol` (solc 0.8.27, `ZamaBscConfig`). An incentive vault over an ERC-7984 token (cUSDC). Users
deposit encrypted amounts and split them into a flexible and a locked part. A pre-funded pool is split by points
computed with two encrypted weights that stay sealed until the season ends. Unaudited. Run once on testnet (`DEPLOYMENTS.md`).

## Points

For user u:

    P      = wF * (min(accF, maxAcc) >> 10) + wL * (min(accL, maxAcc) >> 10)
    tier   = [P >= t1] + [P >= t2] + [P >= t3]            (0..3, encrypted)
    reward = floor(P * pool / total)                      (total = sum of all P)

- `accF`, `accL`: balance x time of the flexible and locked part, in token base units x seconds (cUSDC has 6
  decimals). On every touch, `acc += part * dt` with `dt = min(now, end) - last`. A same-block deposit and withdraw
  accrues nothing (`test_sameBlockDepositWithdrawEarnsNothing`).
- `wF = WF_BASE + rand(WF_RANGE)` is in [256, 768). `wL = WL_BASE + rand(WL_RANGE)` is in [384, 1408). Both are drawn
  at `setup` and allowed to the contract only.
- `t1, t2, t3`: encrypted operator inputs, in points. Their order is not enforced. They affect tiers only.
- `maxAcc`: public, base units x seconds, applied to each part separately at scoring. The raw `acc` is not capped.

### Why seconds, then a shift

Accrual is in seconds and exact. The unit of 1024 seconds (`ACC_SHIFT = 10`) is applied only at scoring. Accruing in a
coarse unit would either drop the remainder on every touch, so that frequent touching loses time, or carry it up, so
that a hold from second 59 to the next minute counts as a full minute and the same capital collects it again in other
wallets. Tests: `test_frequentTouchingMatchesUntouchedTwin`, `testFuzz_touchedAccEqualsUntouchedTwin`,
`test_shortHoldsAreNotRoundedUp`.

## Constants and immutables

Public constants: `WF_BASE = 256`, `WF_RANGE = 512`, `WL_BASE = 384`, `WL_RANGE = 1024`, `ACC_SHIFT = 10` (`uint8`),
`RESCUE_DELAY = 7 days` (`uint256`). The first four are `uint64`.

Immutables: `token`, `operator` (the deployer), `start`, `end`, `epochLen`, `pool`, `numEpochs`, `maxAcc`,
`maxParticipants`.

## Constructor

`(token, start, end, epochLen, pool, maxAcc, maxParticipants)`. Reverts `BadConfig` unless `token != 0`,
`start < end`, `epochLen > 0`, `(end - start) % epochLen == 0`, `pool > 0`, `maxAcc >> 10 > 0`,
`maxParticipants > 0`, and

    maxParticipants * (767 + 1407) * (maxAcc >> 10) < 2^64

767 and 1407 are the largest possible weights, so neither a user's points nor the total can overflow `uint64`. For the
presets (`maxAcc = 1.6e16`, `maxAcc >> 10 = 15,625,000,000,000`) and 500 participants the left side is 1.698e19, under
2^64 = 1.845e19. The largest participant count for that `maxAcc` is 543 (`test_constructorBound`).

`maxAcc = 1.6e16` is about 46,296 cUSDC in one part for 4 days.

## Presets (`scripts/deploy.ts`)

| | test (default) | public (`--public`) |
|---|---|---|
| Season | 1 hour, 6 epochs of 600 s | 4 days, 4 daily epochs |
| Pool | 50 cUSDC | 50 cUSDC |
| `maxParticipants` | 100 | 500 |
| Thresholds | 4e10, 1.6e11, 1e12 | 5e12, 6e13, 2.4e14 |
| `maxAcc` | 1.6e16 | 1.6e16 |

For scale: 100 cUSDC for 4 days at the mean weights gives about 1.7e13 points if flexible (512) and 3.0e13 if locked
(896). The threshold values are in a public file, so they are hidden only if the operator changes them.

## Functions

| Function | Who / when | Effect |
|---|---|---|
| `setup(thresholds[3], proof)` | operator, `now < start`, once | draw weights, store thresholds, `total = 0` |
| `fundPool()` | operator, `now < start`, once, after setup | pull `pool` with `confidentialTransferFrom`; the operator must `setOperator(season, until)` first |
| `deposit(amount, lockedRequest, proof)` | anyone, `start <= now < end`, set up and funded | one proof for both inputs, in that order; `received` is what the token moved; `locked += min(lockedRequest, received)`; the rest is added to flexible |
| `withdraw(amount, proof)` | participant, in the window | transfers `min(amount, flexible)`; the locked part is never touched |
| `refreshTier()` | participant, in the window, once per epoch | accrue, recompute the tier; the user can decrypt it |
| `finalize(users[])` | anyone, `now >= end` | for each participant not yet finalized: accrue to `end`, store P, `total += P`; others are skipped |
| `requestReveal()` | anyone, `now >= end`, once, all participants finalized | makes the 7 reveal handles publicly decryptable |
| `submitReveal(cleartexts, proof)` | anyone, once, after the request | `FHE.checkSignatures`, stores the values, sets `rewardsEnabled` |
| `claim()` | participant, once, after the reveal | pays reward + flexible + locked in one transfer |
| `emergencyWithdraw()` | participant, once, `now >= end + 7 days`, reveal not submitted | returns flexible + locked; no reward; blocks `claim` |

Views: `revealHandles`, `flexHandle`, `lockedHandle`, `accFHandle`, `accLHandle`, `tierHandle`, `pointsHandle`,
`rewardHandle`, `weightHandle(i)` (0 = wF, 1 = wL), `totalHandle`, `fundedHandle`, `participantCount`, `epoch`
(reverts `OutsideWindow` outside `[start, end)`).

Public state: `setupDone`, `poolFunded`, `revealRequested`, `revealed`, `rewardsEnabled`, `participants`,
`finalizedCount`, `isParticipant`, `finalized`, `claimed`, `lastRefreshEpoch` (epoch + 1, 0 = never),
`revealedWeights(i)`, `revealedThresholds(i)`, `totalClear`, `fundedClear`.

Events: `Setup`, `PoolFunded`, `Deposited`, `Withdrawn`, `TierRefreshed`, `Finalized`, `RevealRequested`,
`Revealed(uint64[2] weights, uint64 total)`, `Claimed`, `EmergencyWithdrawn`.

## Access rules

A user is allowed on their own flexible, locked, `accF`, `accL`, tier and reward handles. Nobody outside the contract
is allowed on points or weights before the reveal. See [CONFIDENTIALITY.md](CONFIDENTIALITY.md).

## Reveal order

`revealHandles()` and the cleartexts: `wF, wL, t1, t2, t3, total, funded` (7 values).

`rewardsEnabled = fundedClear == pool && totalClear > 0`. If false, `claim` returns principal only.

## Lifecycle

1. Deploy (operator). Public: window, epoch length, pool size, `maxAcc`, participant limit, weight ranges.
2. `setup`, then the operator calls `token.setOperator(season, until)` and `fundPool`, all before `start`.
3. During `[start, end)`: users `setOperator`, then deposit, withdraw and refresh.
4. After `end`: `finalize` in batches of at most 6, `requestReveal`, KMS public decryption (off chain),
   `submitReveal`, `claim`. `scripts/keeper.ts` does the steps up to `submitReveal`.

Principal is locked after `end` until `submitReveal`, or until `emergencyWithdraw` from `end + 7 days`.

## Failure paths

- **Operator short at `fundPool`.** The token moves 0, `funded` decrypts to 0 and rewards are disabled
  (`test_fundingShortfallPaysPrincipalOnly`).
- **User short at `deposit`.** The token moves 0, nothing is added or locked, and a new address still takes a
  participant slot (`test_shortWalletLocksNothing`).
- **Nobody scored** (`total = 0`). Rewards are disabled, principal is returned
  (`test_zeroTotalGivesNoRewardAndReturnsPrincipal`).
- **Reveal never happens.** From `end + 7 days`, `emergencyWithdraw` returns both parts. The pool stays in the
  contract.
- **Emergency withdraw, then a late reveal.** `emergencyWithdraw` zeroes both parts without accruing first. If the user
  had not been finalized, the later `finalize` adds a zero balance for the time since their last touch (deposit,
  withdraw or refresh), so they are scored only up to that touch. `total` is then smaller than it would have been and
  the others' shares larger. Whatever the rescued user did score is still in `total` but can never be claimed, so that
  share of the pool stays in the contract. A user finalized before rescuing keeps full points, with the same unclaimable
  share. Calling `finalize` soon after `end` removes the first effect. This follows from the code; the existing test
  (`test_emergencyWithdrawReturnsBothPartsOnceAndBlocksClaim`) covers the payout and the blocked `claim`, not the
  points.

## Limits

- **Raw `acc` is not checked for overflow.** It is balance x seconds in `uint64`. A wrap reduces it mod 2^64, so it can
  only lower that user's own points. It needs more than 53 million cUSDC in one part for 4 days
  (`test_accWrapOnlyLowersOwnPoints`).
- **`maxAcc` is per wallet.** Splitting across wallets gets around it.
- **`finalize` batch.** 2,938,000 HCU per user; 6 users fit under the 20M per-transaction limit and 7 do not
  (`test_hcuFinalizeMaxBatch`, `test_hcuFinalizeOverMaxBatchReverts`, [HCU.md](HCU.md)). 500 participants need at least
  84 transactions. Joining costs 1,291,064 HCU.
- **Participant slots are capped and can be squatted** with zero deposits. The season cannot reveal until every
  participant is finalized.
- **Rounding.** Each reward is floored; the remainder stays in the contract
  (`test_rewardsSumToPoolAndPayoutsConserve`).
- **No operator recovery** of the pool.
- **Token.** `token` is trusted to be a plain ERC-7984 with no hooks on `confidentialTransfer(From)`.
