# Confidentiality

Who can read what, what leaks, and how much a prober can learn about the weights. Every number below is derived in
this file or checked by a test in `test/SealedSeason.t.sol`.

## Per-party table

"No" means no ACL on the handle (tests: `test_operatorCannotDecryptWeights`,
`test_operatorHasNoAclOnSealedParametersBeforeReveal`, `test_strangerCannotDecryptTierOrPoints`,
`test_userCannotDecryptPoints`, `test_userCanDecryptOwnBalAccTierAndAclSurvivesUpdates`).
"No" is about decrypt access only. Values marked * can still be inferred after the reveal, see
[What the total gives away](#what-the-total-gives-away).

| Item | Everyone | User (own) | Operator | Stranger |
|---|---|---|---|---|
| weights w1..w3 | after reveal | no, after reveal | no (never ACL; knows only the public ranges), after reveal | no, after reveal |
| caps c1,c2 / thresholds t1..t3 | after reveal | no, after reveal | knows them (it chose them) | no, after reveal |
| deposit amount | no* (token transfer amount is encrypted) | yes | no* | no* |
| bal (balance) | no* | yes | no* | no* |
| acc | no* | yes | no* | no* |
| points P | no* | no* | no* | no* |
| tier | no | yes (after each refresh) | no | no |
| total | after reveal | after reveal | after reveal | after reveal |
| reward | no* | yes (after claim) | no* | no* |
| funded | after reveal | no | yes (the token allows the funder on the transferred amount) | after reveal |

The user cannot decrypt P, so before the reveal a user learns tiers only. After reveal the weights, caps,
thresholds and total are public, and a user can decrypt their own acc, so they can then compute their own P.

## What the total gives away

`total` is the sum of all participants' P and is public after the reveal.

- 2 participants: `total - own P` is the other's exact points.
- 1 participant: `total` is their points.
- More: all the others could collude and subtract their points to get the remaining one's.

From exact points, with the weights and caps public and `checkins` and `held` public anyway, follow the reward
and, when the target is under cap c1, their acc (balance x time). With the public transaction times, that gives
roughly their deposit. Privacy after the reveal therefore depends on having enough independent participants.
The finished test season had 2 participants, so this applies to it.

## Public leaks

- Addresses of all participants (`participants`, events).
- Timing of every deposit, withdraw and refresh (transactions are public, amounts are not).
- f2: `checkins[u]`, the public count of `refreshTier` calls.
- f3: `held[u]`, whether the user has ever called `withdraw`.
- Pool size (constructor), season window, epoch length, weight ranges.
- The wrap amount: wrapping (shielding) USDC into cUSDC reveals that amount. A deposit equal to the amount just
  wrapped is easy to guess.
- The unwrap amount: unwrapping cUSDC to USDC at the token reveals that amount.
- Token transfer events carry encrypted handles, not amounts.

## Weight-probing math

**Current limitation.** At realistic amounts the weights do not change payouts: `w1 * min(acc, c1)` is about 10^11 times a weight, the other two terms are about 10^3 at most, so `w1` cancels out of `P / total`. The bounds below are about reading the weights, not about money.

A prober who can open positions sees one tier (0..3, 2 bits) per `refreshTier`, at most one refresh per epoch.

- Per address, over E epochs, P is non-decreasing except for one drop when `held` flips (test:
  `testFuzz_transcriptMonotone`). A non-decreasing tier sequence over E refreshes with values in 0..3 is a multiset of
  size E over 4 values: C(E+3, 3) possibilities. The single `held` flip multiplies the count by about 2.
- E = 5: C(8,3) = 56, log2 56 = 5.8 bits (x2 for the held step: 112, 6.8 bits).
- E = 120 (daily epochs for a long season): C(123,3) = 302,621, log2 = 18.2 bits.
- If the weights carry 24 bits of randomness (k = 8 for each of three weights), pinning them needs at least
  ceil(24 / 6.8) = 4 address transcripts. This is an information bound, and it is optimistic for the prober: each
  tier flip is an inequality, not a free bit, and the prober also does not know c and t.
- Test: `test_indistinguishableWeights` shows two weight vectors (3,500,2) and (4,500,2) that give the same tier
  transcript 0,1,2,3,3 across 5 epochs while the payout differs. A tier transcript alone does not separate them. The test uses dust-scale deposits; the payout difference does not carry over to realistic amounts.

## Honest limits

- A funded sybil ring can learn the rough ordering of the weights from several transcripts (bound above).
- The operator knows the caps and thresholds. It can farm the caps (open accounts that sit at the caps) and tune
  thresholds against a known set of participants.
- Zero- or dust-capital accounts earn nothing beyond `w1 * min(acc, c1)` until `acc >= minAcc` (no f2, no f3), so
  probing and check-in farming cost at least `minAcc` of capital-time (base units x seconds) per sybil
  (`test_zeroCapitalEarnsNothing`, `test_dustBelowMinAccEarnsNoCheckinOrHeld`). A sybil that reaches `minAcc` still
  earns f2 and f3 normally, so this is a cost, not a block.
- Slot squatting: `deposit(0)` still takes one of the `maxParticipants` slots, so a prober can fill the cap and lock
  out real users.
- Finalize cost asymmetry: each participant costs the finalizer about 2.6M to 2.7M HCU (2,583,032 for one, 19,215,224
  for seven, docs/HCU.md), while joining costs 748,096 HCU. At most 7 users fit in one finalize tx
  (`test_hcuFinalizeEightUsersExceedsTxCap`).
- The pool stays stuck if rewards are disabled or the reveal never happens; the operator has no recovery. After
  `end + 7 days` without a reveal, participants can `emergencyWithdraw` their principal only.
- A participant who calls `emergencyWithdraw` (only possible if the reveal is more than 7 days late) can still be
  finalized, so their points stay in `total`. The others are then paid floor(P*pool/total) against that inflated total,
  and the forfeited share stays locked in the contract, because the operator has no recovery path. The sum of rewards
  is still <= pool. This is not fixed in v1.
- The operator is ACL-allowed on `funded` via the token (it is the funder), so it can decrypt that value early.
- The mock `randEuint64` is deterministic on the local stack. The randomness claim holds only on a real FHEVM host.
- The e2e uses short epochs. The leak math above assumes daily epochs (E = 5 or 120). With epochs of seconds, a
  prober gets many more refreshes per season.
- Funds are locked after `end` until the reveal. Reveal depends on anyone running `finalize` for all participants and
  on KMS public decryption.
