# HCU

Measured on v2 with `test/HCU.t.sol` on the local `@fhevm/forge` cleartext stack (`resetHCU()` then `lastHCU()`), HCU
limits left on. The token is the OZ `ERC7984` mock, so `fundPool`, `deposit`, `withdraw`, `claim` and
`emergencyWithdraw` include a real ERC7984 transfer. Protocol caps: 20,000,000 per transaction, 5,000,000 depth
(`maxHandle`). Not measured on chain 97.

| Function | Transaction HCU | Depth (maxHandle) |
|---|---|---|
| setup | 314,032 | 157,000 |
| fundPool | 586,096 | 369,032 |
| deposit (first) | 1,291,064 | 750,000 |
| deposit (subsequent, same second) | 1,291,032 | 750,000 |
| deposit (subsequent, accrual pending) | 2,345,032 | 750,000 |
| withdraw (same second) | 952,032 | 573,000 |
| withdraw (accrual pending) | 2,006,032 | 573,000 |
| refreshTier (accrual pending) | 3,408,096 | 1,797,032 |
| finalize (1 user) | 2,938,000 | 1,631,000 |
| finalize (6 users) | 17,628,000 | 2,441,000 |
| requestReveal | 0 | 0 |
| submitReveal | 0 | 0 |
| claim | 2,831,128 | 2,452,064 |
| claim (rewards disabled) | 910,096 | 693,000 |
| emergencyWithdraw | 748,064 | 531,000 |

Findings:

- Every function is under both caps. `refreshTier` has the highest single-user transaction cost (3.41M). `claim` has
  the highest depth (2.45M, 49% of the cap).
- **The largest `finalize` batch is 6** (`test_hcuFinalizeMaxBatch`). 7 users revert with
  `HCUTransactionLimitExceeded` (`test_hcuFinalizeOverMaxBatchReverts`). The limits were not disabled. Each user costs
  2,938,000, so 6 users use 88% of the cap. Depth grows by 162,000 per extra user because the total is one running sum.
- The batch users were in the fullest state: both parts nonzero, tier already set, accrual pending. A user with zero
  parts, only one part, or both costs the same 2,938,000, in the first batch and in later ones
  (`test_hcuFinalizeCostIsIndependentOfUserState`). Accrual is always pending at `finalize`, since no one can be
  touched at or after `end`. Non-participants and already finalized users are skipped without FHE operations.
- **Finalize cost asymmetry.** Each participant costs the finalizer 2,938,000 HCU, while a joiner pays only the
  first-deposit cost (1,291,064 HCU, and a deposit of 0 is enough). With P participants the season needs at least
  ceil(P / 6) finalize transactions before `requestReveal`: 84 at the public preset's 500.
- `requestReveal` and `submitReveal` show 0: they do no FHE operations that the meter counts
  (`makePubliclyDecryptable` and `checkSignatures` are ACL and signature checks).
