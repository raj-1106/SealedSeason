<div align="center">

# Sealed Season

**A liquidity-mining vault whose reward formula stays encrypted until the season ends.**

Deposit cUSDC, earn a share of a reward pool, take your principal back. Built with Zama FHE for BNB Smart Chain testnet.

![Solidity](https://img.shields.io/badge/Solidity-0.8.27-363636)
![Zama fhEVM](https://img.shields.io/badge/@fhevm%2Fsolidity-0.14.9-ffd208)

</div>

## What it is

**Problem.** A points program with a public formula can be farmed: people optimise for the formula and drain the incentives. A hidden off-chain formula asks users to trust whoever holds it, and insiders can still use it.

**Solution.** Sealed Season computes points on chain under fully homomorphic encryption. The weights are drawn at random on chain inside public ranges, and the contract never gives the operator permission to decrypt them. Deposits are encrypted too. After the season, the weights and the total are made public with a proof from Zama's key management service (KMS), checked on chain.

## How it works

**Sealed setup.** The operator sets the public parameters (season window, pool size, weight ranges), then submits encrypted caps and tier thresholds. The contract draws three weights with `FHE.randEuint64`.

**Encrypted deposits.** Users deposit an ERC-7984 token. The contract accumulates balance × seconds under encryption, so a deposit withdrawn in the same block earns nothing.

**Tiers, not points.** Once per epoch a user can refresh and decrypt their own tier (0 to 3). Exact points are never decryptable by anyone.

**Reveal and claim.** After the end, anyone can finalize participants and request the reveal. `submitReveal` verifies the KMS signatures with `FHE.checkSignatures`. Each participant then claims principal plus `floor(points × pool / total)` as an encrypted transfer.

```
P = w1·min(acc, c1) + (acc ≥ minAcc ? w2·min(c2, checkins) + (held ? w3 : 0) : 0)
```

`acc` is the time-integral of the balance, `checkins` counts tier refreshes, and `held` stays true until the first withdraw.

## What is live today

Nothing is deployed yet. Everything below runs on the local `@fhevm/forge` cleartext stack, which checks contract logic and access rules but does no real encryption.

| Piece | Evidence |
|---|---|
| Vault contract | [contracts/SealedSeason.sol](contracts/SealedSeason.sol) |
| 55 tests passing, including access-rule, reveal-proof and payout checks | `forge test` |
| Indistinguishability example: two weight vectors give the same tier sequence but different payouts | `test_indistinguishableWeights` in [test/SealedSeason.t.sol](test/SealedSeason.t.sol) |
| HCU (FHE compute cost) per function, all under the per-transaction limits | [docs/HCU.md](docs/HCU.md), [test/HCU.t.sol](test/HCU.t.sol) |
| End-to-end script for BSC testnet, written and type-checked, not yet run | [scripts/e2e.ts](scripts/e2e.ts) |

**Not done yet**

- BSC testnet deployment and end-to-end run
- Web app (join, tier, reveal and claim)
- Keeper script for finalize and reveal
- A public season with outside users
- Security audit

## Live deployment

None yet. The script uses these existing chain 97 mock tokens:

| Token | Address |
|---|---|
| cUSDC mock (ERC-7984) | `0xbD875FBC6048461f703691793049Da082CeF9e78` |
| USDC mock | `0xf468c93b4f9c5fc72698d0674b7c5c61ced124dc` |

**How Zama and BNB are used.** The contract uses `@fhevm/solidity` for encrypted math, random weights, access control and proof checks, with `ZamaBscConfig` for the BSC network settings. The token interface is OpenZeppelin's ERC-7984. The script uses `@zama-fhe/sdk` to encrypt inputs and decrypt values.

## Trust and limitations

Full table and leak math: [docs/CONFIDENTIALITY.md](docs/CONFIDENTIALITY.md).

| Item | Everyone | The user | The operator |
|---|---|---|---|
| Weights | after reveal | after reveal | after reveal |
| Caps and thresholds | after reveal | after reveal | always (they set them) |
| Balance and deposit amounts | never | own | never |
| Points | never | never directly; can be derived from their reward after reveal | never |
| Tier | never | own | never |
| Total points | after reveal | after reveal | after reveal |
| Reward | never | own | never |

- **Public:** participant addresses, timing of deposits, withdrawals and refreshes, check-in counts, whether someone has ever withdrawn, pool size, and any amount unwrapped to USDC.
- **Weights can be partly probed.** With 5 epochs, one address sees at most 112 distinct tier sequences (6.8 bits). Several funded addresses can still learn the rough ordering of the weights.
- **The operator can farm the caps,** because they chose them.
- **Participant slots can be squatted:** a zero deposit takes one of the capped slots.
- **Principal is locked from the season end until the reveal.** If no reveal happens within 7 days, `emergencyWithdraw` returns principal only.
- **The pool has no recovery path.** If rewards are disabled or never revealed, it stays in the contract.
- **Not audited.** Testnet only.

## Under the hood

| Path | Contents |
|---|---|
| [contracts/](contracts/) | `SealedSeason.sol`, one season per deployment |
| [test/](test/) | Forge tests, HCU measurements, mocks |
| [scripts/](scripts/) | End-to-end run and SDK setup |
| [docs/](docs/) | Spec, confidentiality, HCU |

`finalize` takes at most 7 participants per transaction because of the 20M HCU limit.

## Setup and checks

Needs Node 22+ and Foundry (tested with 1.8.3).

```bash
npm ci
forge soldeer install
forge test
npx tsc -p .
```

The testnet run sends real transactions and takes about 17 minutes. Copy `.env.example` to `.env`, fill in testnet-only keys that hold tBNB, then:

```bash
forge build
npx tsx scripts/e2e.ts --yes
```

## Documentation

- [Spec](docs/SPEC.md)
- [Confidentiality](docs/CONFIDENTIALITY.md)
- [HCU costs](docs/HCU.md)

## License

The contract carries the `BSD-3-Clause-Clear` SPDX identifier. The repository has no license file yet.
