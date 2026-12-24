# HCU

Measured with `test/HCU.t.sol` on the local `@fhevm/forge` cleartext stack (`resetHCU()` then `lastHCU()`), HCU limits
left on. The token is the OZ `ERC7984` mock, so `fundPool`, `deposit`, `withdraw` and `claim` include a real ERC7984
transfer. Protocol caps: 20,000,000 per transaction, 5,000,000 depth (`maxHandle`). Not measured on chain 97.
Default season (real `randEuint64` mock weights, 3 weights, 2 caps, 3 thresholds).

| Function | Transaction HCU | Depth (maxHandle) |
|---|---|---|
| setup | 621,032 | 157,000 |
| fundPool | 586,096 | 369,032 |
| deposit (first) | 748,096 | 369,000 |
| deposit (subsequent) | 1,275,032 | 527,000 |
| withdraw | 1,479,032 | 573,000 |
| refreshTier | 2,688,128 | 1,453,032 |
| finalize (1 user) | 2,583,032 | 1,666,000 |
| finalize (7 users) | 19,215,224 | 2,638,000 |
| requestReveal | 0 | 0 |
| submitReveal | 0 | 0 |
| claim | 2,669,128 | 2,452,064 |
| emergencyWithdraw | 586,064 | 369,000 |

Findings:

- Every function is under both caps. `claim` has the highest depth (2.45M, 49% of the cap).
- **`finalize` batches are limited.** One user costs 2,583,032, 7 users 19,215,224 (96% of the cap, about 2.74M per
  user). A single `finalize` over 8 users already exceeds 20M and reverts with `HCUTransactionLimitExceeded`
  (`test_hcuFinalizeEightUsersExceedsTxCap`, and 10 users in `test_hcuFinalizeTenUsersExceedsTxCap`). The limits were
  not disabled. The largest batch is **7** (`test_hcuFinalizeSevenUsers`).
- **Finalize cost asymmetry.** Each participant costs the finalizer about 2.6M to 2.7M HCU, while a joiner pays only
  the first-deposit cost (748,096 HCU, and a deposit of 0 is enough). With `maxParticipants` = P the season needs at
  least ceil(P / 7) finalize transactions before `requestReveal`.
- `emergencyWithdraw` costs 586,064 HCU: one `confidentialTransfer` and no scoring.
- `requestReveal` and `submitReveal` show 0: they do no FHE operations that the meter counts
  (`makePubliclyDecryptable` and `checkSignatures` are ACL and signature checks).
- `refreshTier` and `finalize` got the `minAcc` gate (one `ge`, one `select`); `setup` got one scalar `min` for the c1 clamp.
  Numbers above are re-measured after those changes.
- Falling back to 2 features was not needed.
