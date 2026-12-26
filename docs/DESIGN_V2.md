# Design v2: flexible or locked (built; two end-to-end testnet runs and a browser season)

**Changed since (v2.1):** tiers, their thresholds and `refreshTier` are removed, and deposits
open only after the pool funding is confirmed with a KMS public decryption. The text below describes v2 as built and is
kept as history.

This is the design record. Where it differs from [SPEC.md](SPEC.md), the spec is right. The open items were settled in
the build as noted under [What the build settled](#what-the-build-settled).

## Problem in v1

The balance term is about 10^11 per weight unit, the check-in and hold terms about 10^3. The sealed weights do not
change payouts. Even rescaled, every term rewards the same behaviour, so knowing the weights would not change what
anyone does.

## Proposal

A depositor splits an encrypted deposit into two parts:

- **Flexible:** can be withdrawn during the season.
- **Locked:** stays until claim.

    P = wF * min(accF, maxAcc) + wL * min(accL, maxAcc)

- `acc` is balance x time for each part, so both terms have the same unit and both weights matter.
- `wF = 256 + rand(2^9)` gives [256, 768). `wL = 384 + rand(2^10)` gives [384, 1408). Locking usually pays more,
  sometimes less. Both are sealed, operator included.
- `maxAcc` is **public**. It only prevents uint64 overflow.
- **Removed:** check-in term, hold bonus, `minAcc`, sealed caps `c1`, `c2`. The operator then has no sealed
  parameter that affects payouts. It still sets the encrypted tier thresholds, which affect tiers only.
- The split is hidden: one encrypted transfer, then `locked = min(requested, received)`, `flexible = received - locked`.
- Reveal, claim, finalize, keeper and emergency withdraw keep their current shape.

## What it gives and what it does not

- Knowing the weights now tells you whether giving up liquidity pays. Tiers leak a little of that during the season,
  so probing has a purpose and a cost.
- **Weak point:** someone who never needs the money back will lock anyway, because locking pays more on average.
  The sealed weights matter most to users who value liquidity.
- Splitting across wallets no longer earns extra bonuses (there are none). It can still get around `maxAcc`.
- Privacy after the reveal still needs several independent participants.

## Alternative

Two symmetric options (A and B) with weights from the same range. Knowing the weights matters to everyone, but for a
user who does not know them the choice is a blind bet, and it is harder to call that a finance product.

## To verify while building

- HCU: two accruals per user will likely lower the `finalize` batch below 7. Measure.
- Choose `maxAcc` and the time unit so `maxParticipants * perUserMax < 2^64` still allows realistic deposits
  (accruing in minutes instead of seconds is the likely choice).
- Test at real scale (100+ cUSDC): two weight pairs must change a payout by more than 5%.
- Redeploy, rerun the end-to-end script and update the app, docs and tests.

## What the build settled

- **Time unit:** accrual stays in seconds and exact; scoring shifts by 10 bits (units of 1024 seconds). Minutes were not
  used, because accrual in a coarse unit either drops remainders or gives credit for time not held. So the formula is
  `P = wF * (min(accF, maxAcc) >> 10) + wL * (min(accL, maxAcc) >> 10)`.
- **`maxAcc`:** 1.6e16 base units x seconds per part in both presets, with 500 participants inside the 2^64 bound.
- **`finalize` batch:** 6 users (2,938,000 HCU each); 7 exceed the limit. See [HCU.md](HCU.md).
- **Real-scale test:** passes; the two weight pairs move the payouts by 33.04% and 36.19%
  (`test_realScale_weightsChangePayoutByMoreThanFivePercent`).
- **Probing:** a funded multi-wallet prober could learn much more than "a little" from tiers. This is why v2.1
  removes them ([CONFIDENTIALITY.md](CONFIDENTIALITY.md#during-the-season)).
- **Still open:** public season.
