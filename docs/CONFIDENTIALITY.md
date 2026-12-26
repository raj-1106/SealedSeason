# Confidentiality (v2.1)

Who can read what and what leaks. v2.1 has had one end-to-end testnet run; the older runs in `docs/DEPLOYMENTS.md`
used the v2 build. Access rules and formulas are checked by tests in `test/SealedSeason.t.sol` on the local
cleartext stack.

## Per-party table

"No" means no ACL on the handle (tests: `test_noAclOnSealedValuesBeforeReveal`,
`test_userCanDecryptOwnStateAndAclSurvivesUpdates`). "No" is about decrypt access only. Values marked * can still be
inferred, see below.

| Item | Everyone | User (own) | Operator | Stranger |
|---|---|---|---|---|
| weights wF, wL | after reveal | after reveal | after reveal (never ACL before) | after reveal |
| deposit amount and locked request | no* | yes (they chose them) | no* | no* |
| flexible and locked balances | no* | yes | no* | no* |
| accF, accL | no* | yes | no* | no* |
| points P | no* | no* | no* | no* |
| total | after reveal | after reveal | after reveal | after reveal |
| reward | no* | yes (after claim) | no* | no* |
| funded (`pool` or 0) | after `fundPool` | after `fundPool` | after `fundPool` | after `fundPool` |

`maxAcc` and the weight ranges are public from the start.

## Public leaks

- Addresses of all participants, and how many there are.
- The timing of every deposit, withdrawal, finalize and claim. Amounts are encrypted.
- Pool size, season window, `maxAcc`, participant limit, weight ranges.
- The funded amount, by design: it is publicly decryptable so that the contract can check it before deposits open. A 0
  shows that the operator held less than the pool.
- Wrapping USDC into cUSDC reveals that amount, and unwrapping does too. A deposit equal to the amount just wrapped is
  easy to guess.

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

## During the season

No value that a user can decrypt during the season depends on the weights. During the season a user is allowed only on
their token balance and transfer amounts and on their flexible part, locked part, `accF` and `accL`. None is computed
from the weights. The weights are used only in `_score`, which runs only in `finalize`, after `end`, and the
points it produces are allowed to the contract only.

The earlier v2 build had tiers, which could leak the ratio `wL / wF` to a funded multi-wallet prober early in the
season. v2.1 removes them.

## Trust assumptions

- **Zama KMS committee.** Decryption is done by a threshold committee. A colluding threshold could decrypt weights,
  balances and points early. It could also sign false cleartexts: the contract accepts any public decryption result
  that carries enough KMS signatures (`FHE.checkSignatures`) and cannot check the value itself. A false funded value
  would open deposits without a pool. A false total that is too small would overpay early claimers out of other users'
  principal. The signature check is in `@fhevm/solidity` `lib/FHE.sol`. How the committee holds the decryption key and
  what collusion it tolerates is not stated in the repository dependencies and has not been checked.
- **Coprocessor correctness.** The chain records FHE operations symbolically and the coprocessor computes them off chain
  (`@fhevm/solidity` `README.md`). The contract cannot verify the results, so a wrong one would change balances or
  rewards without any revert. How the coprocessors are checked against each other has not been verified here.

## Other limits

- **The weak point.** Someone who never needs the money back will lock anyway, because locking pays more on average. The
  sealed weights matter mostly to people who value liquidity. If everyone locks 100%, the weights change nothing
  (`test_allLocked_weightsCancel`).
- The operator never gets ACL on the weights.
- Splitting across wallets gets around `maxAcc`.
- Slot squatting: a deposit of 0 still takes a participant slot.
- Each participant costs the finalizer 2,938,000 HCU, while joining costs 1,291,064. At most 6 users fit in one
  `finalize` transaction, so 500 participants need at least 84 ([HCU.md](HCU.md)).
- Principal is locked from `end` until the reveal. The reveal window closes at `end + 7 days`. After a missed reveal,
  `emergencyWithdraw` returns principal only and the operator gets the pool back with `recoverPool`.
