# SealedSeason spec (v2.1)

`contracts/SealedSeason.sol` (solc 0.8.27, `ZamaBscConfig`). An incentive vault over an ERC-7984 token (cUSDC). Users
deposit encrypted amounts and split them into a flexible and a locked part. A pre-funded pool is split by points
computed with two encrypted weights that stay sealed until the season ends. Unaudited.

v2.1 has had one end-to-end testnet run (`DEPLOYMENTS.md`). The older runs there and the hosted app use the v2 build,
which had tiers and did not confirm the funding before deposits.

## Points

For user u:

    P      = wF * (min(accF, maxAcc) >> 10) + wL * (min(accL, maxAcc) >> 10)
    reward = floor(P * pool / total)                      (total = sum of all P)

- `accF`, `accL`: balance x time of the flexible and locked part, in token base units x seconds (cUSDC has 6
  decimals). On every touch, `acc += part * dt` with `dt = min(now, end) - last`. A same-block deposit and withdraw
  accrues nothing (`test_sameBlockDepositWithdrawEarnsNothing`).
- `wF = WF_BASE + rand(WF_RANGE)` is in [256, 768). `wL = WL_BASE + rand(WL_RANGE)` is in [384, 1408). Both are drawn
  at `setup` and allowed to the contract only.
- `maxAcc`: public, base units x seconds, applied to each part separately at scoring. The raw `acc` is not capped.
- If every participant locks 100%, `wL` divides out of every share and the weights do not change any payout
  (`test_allLocked_weightsCancel`).

### Why seconds, then a shift

Accrual is in seconds and exact. The unit of 1024 seconds (`ACC_SHIFT = 10`) is applied only at scoring. Accruing in a
coarse unit would either drop the remainder on every touch, so that frequent touching loses time, or carry it up, so
that a hold from second 59 to the next minute counts as a full minute and the same capital collects it again in other
wallets. Tests: `test_frequentTouchingMatchesUntouchedTwin`, `testFuzz_touchedAccEqualsUntouchedTwin`,
`test_shortHoldsAreNotRoundedUp`.

## Constants and immutables

Public constants: `WF_BASE = 256`, `WF_RANGE = 512`, `WL_BASE = 384`, `WL_RANGE = 1024`, `ACC_SHIFT = 10` (`uint8`),
`RESCUE_DELAY = 7 days` (`uint256`). The first four are `uint64`.

Immutables: `token`, `operator` (the deployer), `start`, `end`, `pool`, `maxAcc`, `maxParticipants`.

## Constructor

`(token, start, end, pool, maxAcc, maxParticipants)`. Reverts `BadConfig` unless `token != 0`, `start < end`,
`pool > 0`, `maxAcc >> 10 > 0`, `maxParticipants > 0`, and

    maxParticipants * (767 + 1407) * (maxAcc >> 10) < 2^64

767 and 1407 are the largest possible weights, so neither a user's points nor the total can overflow `uint64`. For the
presets (`maxAcc = 1.6e16`, `maxAcc >> 10 = 15,625,000,000,000`) and 500 participants the left side is 1.698e19, under
2^64 = 1.845e19. The largest participant count for that `maxAcc` is 543 (`test_constructorBound`).

`maxAcc = 1.6e16` is about 46,296 cUSDC in one part for 4 days.

## Presets (`scripts/deploy.ts`)

| | test (default) | public (`--public`) |
|---|---|---|
| Season | 1 hour | 4 days |
| Pool | 50 cUSDC | 500 cUSDC |
| `maxParticipants` | 100 | 500 |
| `maxAcc` | 1.6e16 | 1.6e16 |

## Functions

| Function | Who / when | Effect |
|---|---|---|
| `setup()` | operator, `now < start`, once | draw weights, `total = 0` |
| `fundPool()` | operator, `now < start`, after setup, while not funded | pull `pool` with `confidentialTransferFrom` and make the amount received publicly decryptable; the operator must `setOperator(season, until)` first |
| `confirmFunding(cleartexts, proof)` | anyone, funded and unconfirmed, `now < end` | `FHE.checkSignatures` over `fundedHandle()`; if the amount is `pool`, deposits open; otherwise the funding is rejected |
| `deposit(amount, lockedRequest, proof)` | anyone, `start <= now < end`, funding confirmed | one proof for both inputs, in that order; `received` is what the token moved; `locked += min(lockedRequest, received)`; the rest is added to flexible |
| `withdraw(amount, proof)` | participant, in the window | transfers `min(amount, flexible)`; the locked part is never touched |
| `finalize(users[])` | anyone, `now >= end` | for each participant not yet finalized: accrue to `end`, store P, `total += P`; others are skipped |
| `requestReveal()` | anyone, `end <= now < end + 7 days`, once, funding confirmed, all participants finalized | makes the 3 reveal handles publicly decryptable |
| `submitReveal(cleartexts, proof)` | anyone, once, after the request, `now < end + 7 days` | `FHE.checkSignatures`, stores the values, sets `rewardsEnabled` |
| `claim()` | participant, once, after the reveal | pays reward + flexible + locked in one transfer |
| `emergencyWithdraw()` | participant, once, `now >= end + 7 days`, reveal not submitted | returns flexible + locked; no reward; blocks `claim` |
| `recoverPool()` | operator, once | see below |

Views: `revealHandles`, `flexHandle`, `lockedHandle`, `accFHandle`, `accLHandle`, `pointsHandle`, `rewardHandle`,
`weightHandle(i)` (0 = wF, 1 = wL), `totalHandle`, `fundedHandle`, `participantCount`.

Public state: `setupDone`, `poolFunded`, `fundingConfirmed`, `revealRequested`, `revealed`, `rewardsEnabled`,
`poolRecovered`, `participants`, `finalizedCount`, `isParticipant`, `finalized`, `claimed`, `revealedWeights(i)`,
`totalClear`.

Events: `Setup`, `PoolFunded`, `FundingConfirmed`, `FundingRejected(uint64 amount)`, `Deposited`, `Withdrawn`,
`Finalized`, `RevealRequested`, `Revealed(uint64[2] weights, uint64 total)`, `Claimed`, `EmergencyWithdrawn`,
`PoolRecovered`.

## Funding

The token moves all or nothing, so the amount received is `pool` or 0. It is made public and the KMS-signed value is
checked on chain before any deposit is accepted.

- `confirmFunding` is permissionless. `deploy.ts` calls it, and `keeper.ts` can.
- A rejected funding sets `poolFunded = false`. The operator can call `fundPool` again, before `start`.
- From `end` on, `confirmFunding` reverts, so an unconfirmed season stays unconfirmed.
- A proof is bound to one handle. A new attempt gets a new handle, even in the same block, because the token derives
  the amount moved from the operator's balance handle, which every transfer replaces
  (`test_fundingProofCannotBeReplayed`, `test_sameBlockFundingAttemptsGetFreshHandles`).

## Pool recovery

`recoverPool()` returns what `fundPool` pulled, and only when the pool can never be paid:

- the reveal disabled rewards (`total = 0`), or
- the funding is confirmed and there is no reveal at `end + 7 days`, or
- the funding is still unconfirmed at `end`. No deposit was ever possible.

A rejected funding moved nothing and is not recoverable. `requestReveal` and `submitReveal` revert with `RevealClosed`
from `end + 7 days`, so a reveal can never follow an emergency withdrawal or a recovery after a missed reveal.

## Access rules

A user is allowed on their own flexible, locked, `accF`, `accL` and reward handles. Nobody outside the contract is
allowed on points, total or weights before the reveal. See [CONFIDENTIALITY.md](CONFIDENTIALITY.md).

## Reveal order

`revealHandles()` and the cleartexts: `wF, wL, total` (3 values). `rewardsEnabled = totalClear > 0`. If false, `claim`
returns principal only.

## Lifecycle

1. Deploy (operator). Public: window, pool size, `maxAcc`, participant limit, weight ranges.
2. `setup`, then the operator calls `token.setOperator(season, until)` and `fundPool`, all before `start`.
3. Public decryption of `fundedHandle()` (off chain), then `confirmFunding`. Do it before `start`, so that a rejected
   funding can be retried.
4. During `[start, end)`: users `setOperator`, then deposit and withdraw.
5. After `end`: `finalize` in batches of at most 6, `requestReveal`, KMS public decryption (off chain),
   `submitReveal`, `claim`. `scripts/keeper.ts` does the steps up to `submitReveal`.

Principal is locked after `end` until `submitReveal`, or until `emergencyWithdraw` from `end + 7 days`.

## Failure paths

- **Operator short at `fundPool`.** The token moves 0, the funding is rejected and no deposit can be made until a new
  `fundPool` is confirmed (`test_underfundedOperator_rejectedAndDepositsStayClosed`,
  `test_retryAfterRejectionSucceeds`).
- **Nobody confirms.** Deposits stay closed. From `end`, `recoverPool` returns the pool
  (`test_recoverPoolUnconfirmedOnlyFromEnd`).
- **User short at `deposit`.** The token moves 0, nothing is added or locked, and a new address still takes a
  participant slot (`test_shortWalletLocksNothing`).
- **Nobody scored** (`total = 0`). Rewards are disabled, principal is returned
  (`test_zeroTotalGivesNoRewardAndReturnsPrincipal`).
- **Reveal never happens.** From `end + 7 days`, `emergencyWithdraw` returns both parts and `recoverPool` returns the
  pool to the operator. No reveal can be submitted after that point.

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
- **A late keeper forfeits rewards.** A reveal not submitted within 7 days of `end` can never be submitted.
- **Token.** `token` is trusted to be a plain ERC-7984: it moves all or nothing and has no hooks on
  `confidentialTransfer(From)`. A token that moved only part of the pool would leave that part in the contract after a
  rejection.
