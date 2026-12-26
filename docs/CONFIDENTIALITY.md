# Confidentiality (v2)

Who can read what, what leaks, and how much a prober can learn about the weights. v2 has had one testnet run
(`docs/DEPLOYMENTS.md`); the probing numbers have not been checked on chain. Access rules and formulas are checked by tests in `test/SealedSeason.t.sol`. The probing numbers
are calculations, marked as such.

## Per-party table

"No" means no ACL on the handle (tests: `test_noAclOnSealedValuesBeforeReveal`,
`test_userCanDecryptOwnStateAndAclSurvivesUpdates`). "No" is about decrypt access only. Values marked * can still be
inferred, see below.

| Item | Everyone | User (own) | Operator | Stranger |
|---|---|---|---|---|
| weights wF, wL | after reveal | after reveal | after reveal (never ACL before) | after reveal |
| thresholds t1..t3 | after reveal | after reveal | knows them (it chose them) | after reveal |
| deposit amount and locked request | no* | yes (they chose them) | no* | no* |
| flexible and locked balances | no* | yes | no* | no* |
| accF, accL | no* | yes | no* | no* |
| points P | no* | no* | no* | no* |
| tier | no | yes (after each refresh) | no | no |
| total | after reveal | after reveal | after reveal | after reveal |
| reward | no* | yes (after claim) | no* | no* |
| funded | after reveal | after reveal | yes (the token allows the funder on the transferred amount) | after reveal |

`maxAcc` and the weight ranges are public from the start.

## Public leaks

- Addresses of all participants, and how many there are.
- The timing of every deposit, withdrawal, refresh, finalize and claim. Amounts are encrypted.
- Pool size, season window, epoch length, `maxAcc`, participant limit, weight ranges.
- Wrapping USDC into cUSDC reveals that amount, and unwrapping does too. A deposit equal to the amount just wrapped is
  easy to guess.
- The test-preset thresholds, which are written in `scripts/deploy.ts`. The public preset scales each of its values by
  an unprinted random 70% to 140%, so only their rough range is public. The operator's script picks them, so the
  operator could record them.

## What the total gives away

`total` is the sum of all participants' P and is public after the reveal. So are the weights. A participant can decrypt
their own `accF` and `accL` and compute their own P.

- 1 participant: `total` is their points.
- 2 participants: `total - own P` is the other's exact points.
- More: the total minus your own is the sum of the others'. All others colluding can isolate one.

What follows from the other's exact points P, writing `f = min(accF, maxAcc) >> 10` and `l` likewise for locked:

- Their reward, exactly.
- `P = wF * f + wL * l` is **one equation with two unknowns**. It does not give the split. It bounds `f <= P / wF` and
  `l <= P / wL`, and puts `f + l` between `P / max(wF, wL)` and `P / min(wF, wL)`. With realistic amounts many pairs
  (f, l) solve it.
- Public transaction times can close the gap. If they made one deposit and never withdrew, the holding time is known.
  Their total balance is then bounded to within a factor `max(wF, wL) / min(wF, wL)`. If they are also known to have
  deposited a particular amount (for example the amount they just wrapped), the flexible and locked parts follow from
  two equations, unless `wF = wL` or `maxAcc` was reached.

Privacy after the reveal depends on having enough independent participants.

## Tier probing

The only signal about the weights during the season is the tier: `refreshTier` tells a wallet how many thresholds its
own P has reached. A prober chooses its own deposits and refresh times, so it knows its own `accF` and `accL` exactly.
It can use many wallets, all refreshing in the same epoch. Counting the possible tier sequences of one address says
nothing about such a prober. For one address the tier never falls (`testFuzz_transcriptMonotone`), and a particular
pair of weight vectors can give the same tiers but different payouts at dust scale (`test_indistinguishableWeights`).
Neither is a general defence.

All numbers in this section are calculated, not tested on chain. The calculation enumerates all 512 x 1024 weight
pairs, assuming both weights are uniform and independent in their ranges.

### Before any probe

- `P(wL > wF) = 450368/524288 = 85.90%`. `P(wL = wF) = 384/524288`.
- `wL / wF`: mean 1.92, median 1.75, 5% quantile 0.76, 95% quantile 3.77 (a factor of 4.96 between them).

### If the prober knows the thresholds

The operator does. So does anyone if the values in `scripts/deploy.ts` are used unchanged.

An all-flexible wallet reaches threshold t when `wF * (accF >> 10) >= t`. A group of all-flexible and a group of
all-locked wallets on a grid of balances therefore reads each weight to about the grid spacing, in one epoch.

**One pair**, one flexible and one locked wallet with the same balance, one refresh, balance chosen so that
`t1 / (acc >> 10) = 626` (the choice that leaves the least uncertainty; about 95 cUSDC each for one day at the
public preset):

- whether `wL > wF` is settled in 61.7% of draws; the remaining uncertainty drops from 0.587 to 0.249 bit;
- the average 95%/5% factor of `wL / wF` drops from 4.96 to 2.75.

**A grid of N wallets per side**, public preset (`t1 = 5e12`), balances geometric over each weight range, one refresh
each after one day. "Capital" is the sum of the balances, each in place for that day. The balances differ between
wallets and sides, so the N = 1 row is not the equal-balance pair above.

| N per side | Capital (cUSDC) | of it locked | wL vs wF settled | Remaining bit | 95%/5% factor of wL/wF |
|---|---|---|---|---|---|
| 1 | 214 | 81 | 24.1% | 0.241 | 2.26 |
| 2 | 437 | 165 | 69.8% | 0.185 | 1.73 |
| 4 | 887 | 336 | 80.3% | 0.107 | 1.39 |
| 8 | 1,792 | 681 | 89.4% | 0.060 | 1.20 |
| 16 | 3,605 | 1,371 | 94.1% | 0.031 | 1.10 |
| 32 | 7,234 | 2,753 | 97.1% | 0.016 | 1.05 |
| 64 | 14,493 | 5,517 | 98.6% | 0.008 | 1.03 |
| 250 | 56,687 | 21,583 | 99.7% | 0.002 | 1.01 |

- One wallet needs 77 to 231 cUSDC (flexible) or 42 to 154 (locked) for a day to sit on `t1`. The same probe on `t2`
  costs 12 times as much, on `t3` 48 times. Refreshing after one hour needs 24 times the balance; after four days, a
  quarter. The test preset's `t1` is 125 times lower than the public one.
- Flexible probe capital can be withdrawn after the refresh. Locked probe capital stays until claim. The probe wallets
  also earn rewards.
- Reading both weights exactly with one refresh per wallet would take 1,534 wallets, more than the 500 slots. Refreshing
  the same wallets again in later epochs adds more cut points; this calculation does not count that, so the table
  understates what a patient prober learns.

### If the prober does not know the thresholds

It does not need them. Let `uF*` be the smallest `accF >> 10` at which all-flexible wallets reach a given tier, and
`uL*` the same for all-locked wallets. Then `wF * uF* ~ t ~ wL * uL*`, so

    wL / wF = uF* / uL*

and t drops out. (On integers, at `t1 = 5e12`, the error is below 3e-10.) On a grid with ratio r between neighbouring
balances, each crossing is known to one step and the weight ratio to within a factor r^2. The price is that the grid
must also cover the prober's doubt about t. Assuming only `t1` in [1e12, 1e14], balances after one day run from 8 to
4,630 cUSDC:

| Grid ratio r | Ratio known to a factor of | Wallets (both sides) | Capital (cUSDC) |
|---|---|---|---|
| 2 | 4.00 | 20 | 24,425 |
| 1.25 | 1.56 | 55 | 42,887 |
| 1.1 | 1.21 | 124 | 85,653 |
| 1.05 | 1.10 | 241 | 165,373 |

This is a single non-adaptive round. Searching coarsely first and finely in a later epoch would cost less; that is not
calculated here.

With a single equal-balance pair and unknown thresholds, the prober learns the sign only when the two tiers differ,
which needs a threshold to fall between `wF * u` and `wL * u`. Even at the best possible balance this happens in at most
64.1% of draws, and without t the prober cannot aim for that balance.

### Why early knowledge matters

Money can move from flexible to locked mid-season (withdraw, deposit again with a locked request). It cannot move from
locked to flexible. A prober that learns the ratio after one day of a four-day season can use it for the other three,
for existing flexible funds and new ones.

### Conclusion

**Tiers can leak the weight ratio to a funded multi-wallet prober early in the season. While tiers exist, the weights
are not secret in any strong sense.** For the public preset, a prober who knows the thresholds needs about 16 wallets
and 1,800 cUSDC for one day to narrow the ratio to a factor of about 1.2.

What limits it:

- **Capital x time.** A tier above 0 needs balance left in place for a while. On testnet the mock token is free to mint, so this
  limits nothing there.
- **Epoch length.** One refresh per wallet per epoch. It does not limit a prober with many wallets.
- **Participant slots.** 500 in the public preset. The probes above fit inside it, and take slots from real users.
- **Threshold height.** Higher thresholds cost more to reach. Unreachable ones would stop the leak and make tiers
  useless. The operator chooses them, and users cannot check them before the reveal.

Nothing in the contract prevents this.

## Other limits

- **The weak point.** Someone who never needs the money back will lock anyway, because locking pays more on average. The
  sealed weights matter mostly to people who value liquidity.
- The operator knows the thresholds and can probe at the lowest cost. It never gets ACL on the weights.
- Splitting across wallets gets around `maxAcc`.
- Slot squatting: a deposit of 0 still takes a participant slot.
- Each participant costs the finalizer 2,938,000 HCU, while joining costs 1,291,064. At most 6 users fit in one
  `finalize` transaction, so 500 participants need at least 84 ([HCU.md](HCU.md)).
- Principal is locked from `end` until the reveal. After `end + 7 days` without one, `emergencyWithdraw` returns
  principal only. The pool cannot be recovered.
- A user who uses `emergencyWithdraw` before being finalized is scored with a zero balance since their last touch, which
  raises the others' shares if the reveal still happens (see [SPEC.md](SPEC.md#failure-paths)).
- The local stack's randomness and encryption are mocks. Secrecy and uniformity of the weights rest on
  `FHE.randEuint64` on a real FHEVM host, which these tests do not check.
- Not audited. Testnet and mock tokens only.
