<div align="center">

# Sealed Season

**A liquidity-mining vault with encrypted deposits and reward weights sealed until the season ends.**

Deposit cUSDC, earn a share of a reward pool, take your principal back. Built with Zama FHE for BNB Smart Chain testnet.

![Solidity](https://img.shields.io/badge/Solidity-0.8.27-363636)
![Zama fhEVM](https://img.shields.io/badge/@fhevm%2Fsolidity-0.14.9-ffd208)

</div>

## What it is

**Problem.** A points program with a public formula can be farmed: people optimise for the formula and drain the incentives. A hidden off-chain formula asks users to trust whoever holds it, and insiders can still use it.

**Solution.** Sealed Season computes points on chain under fully homomorphic encryption. The weights are drawn at random on chain inside public ranges, and the contract never gives the operator permission to decrypt them. Deposits are encrypted too. After the season, the weights and the total are made public with a proof from Zama's key management service (KMS), checked on chain.

> **Known flaw in the deployed contract.** The sealed weights do not change payouts. The balance term is in base units x seconds (about 10^11), while the check-in and hold terms are about 10^3 at most, so the first weight cancels out of `points / total` and the other two are negligible. In practice rewards are split by capped balance-time. A fix is being designed.

## How it works

**Sealed setup.** The operator sets the public parameters (season window, pool size, weight ranges), then submits encrypted caps and tier thresholds. The contract draws three weights with `FHE.randEuint64`.

**Encrypted deposits.** Users deposit an ERC-7984 token. The contract accumulates balance × seconds under encryption, so a deposit withdrawn in the same block earns nothing.

**Tiers, not points.** Once per epoch a user can refresh and decrypt their own tier (0 to 3). The contract gives nobody decrypt access to exact points, but after the reveal they can be inferred when participants are few (see [Trust and limitations](#trust-and-limitations)).

**Reveal and claim.** After the end, anyone can finalize participants and request the reveal. `submitReveal` verifies the KMS signatures with `FHE.checkSignatures`. Each participant then claims principal plus `floor(points × pool / total)` as an encrypted transfer.

```
P = w1·min(acc, c1) + (acc ≥ minAcc ? w2·min(c2, checkins) + (held ? w3 : 0) : 0)
```

`acc` is the time-integral of the balance, `checkins` counts tier refreshes, and `held` stays true until the first withdraw.

## What is live today

The full season loop has run once on BSC testnet with real FHE, using our own wallets and a 10-minute season. No outside user has used it. Tests run on the local `@fhevm/forge` cleartext stack, which checks logic and access rules but does no real encryption.

| Piece | Evidence |
|---|---|
| Vault contract | [contracts/SealedSeason.sol](contracts/SealedSeason.sol) |
| 55 tests passing, including access-rule, reveal-proof and payout checks | `forge test` |
| Indistinguishability example at dust-scale deposits only: two weight vectors give the same tier sequence but different payouts. It does not hold at realistic amounts (see the known flaw) | `test_indistinguishableWeights` in [test/SealedSeason.t.sol](test/SealedSeason.t.sol) |
| HCU (FHE compute cost) per function, all under the per-transaction limits | [docs/HCU.md](docs/HCU.md), [test/HCU.t.sol](test/HCU.t.sol) |
| Testnet run, 53 of 53 checks passed: deposit, refused decrypts, reveal with on-chain proof check, claim | [docs/DEPLOYMENTS.md](docs/DEPLOYMENTS.md), [scripts/e2e.ts](scripts/e2e.ts) |
| Web app (join, my season, reveal and audit) | [sealed-season.vercel.app](https://sealed-season.vercel.app/), [app/](app/) |
| Browser run with a real wallet (the operator's own, the only participant): deposit, withdraw, decrypt balance and tier, claim, decrypt reward, verify reward | [docs/DEPLOYMENTS.md](docs/DEPLOYMENTS.md) |
| Test season contract on chain 97, source verified | [`0x6f475f519f5b88e73845275362ca7b0101507f5a`](https://testnet.bscscan.com/address/0x6f475f519f5b88e73845275362ca7b0101507f5a) |

**Not done yet**

- A public season with outside users
- Security audit

## Live deployment

A finished test season is at [`0x6f475f519f5b88e73845275362ca7b0101507f5a`](https://testnet.bscscan.com/address/0x6f475f519f5b88e73845275362ca7b0101507f5a) on chain 97; every transaction is listed in [docs/DEPLOYMENTS.md](docs/DEPLOYMENTS.md). The web app is hosted at [sealed-season.vercel.app](https://sealed-season.vercel.app/) and shows this season by default. The vault uses these existing mock tokens:

| Token | Address |
|---|---|
| cUSDC mock (ERC-7984) | `0xbD875FBC6048461f703691793049Da082CeF9e78` |
| USDC mock | `0xf468c93b4f9c5fc72698d0674b7c5c61ced124dc` |

**How Zama and BNB are used.** The contract uses `@fhevm/solidity` for encrypted math, random weights, access control and proof checks, with `ZamaBscConfig` for the BSC network settings. The token interface is OpenZeppelin's ERC-7984. The web app and the script use `@zama-fhe/sdk` to encrypt inputs and decrypt values.

## Trust and limitations

Full table and leak math: [docs/CONFIDENTIALITY.md](docs/CONFIDENTIALITY.md).

| Item | Everyone | The user | The operator |
|---|---|---|---|
| Weights | after reveal | after reveal | after reveal |
| Caps and thresholds | after reveal | after reveal | always (they set them) |
| Balance and deposit amounts | no access* | own | no access* |
| Points | no access* | no access; can compute their own after reveal | no access* |
| Tier | never | own | never |
| Total points | after reveal | after reveal | after reveal |
| Reward | no access* | own | no access* |

\* "No access" means the contract gives no decrypt permission. It does not mean the value stays unknown after the reveal.

- **Public:** participant addresses, timing of deposits, withdrawals and refreshes, check-in counts, whether someone has ever withdrawn, pool size, every amount wrapped (shielded) from USDC into cUSDC, and any amount unwrapped to USDC.
- **Privacy after the reveal depends on having enough independent participants.** The total points become public, and each participant can compute their own. With 2 participants, total minus your own points is the other's exact points; from those follow their reward and, if they are under the cap c1, their balance-time, and with the public transaction times roughly their deposit. With 1 participant, the total is their points. With more, all the others could collude to do the same to the one left. The finished test season had 2 participants, so this applies to it.
- **Weights currently have no effect on payouts** (see the known flaw above), so the probing bound below protects nothing yet.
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
| [app/](app/) | Web app (Vite, React) |
| [scripts/](scripts/) | End-to-end run, test-season deploy, keeper (`keeper.ts`) and SDK setup |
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

Run the web app locally with `npm run app` (http://localhost:5173), or build it with `npm run build:app`. It shows a finished test season by default. To pick another season, add `?season=0x...` to the URL or set `VITE_SEASON` (in the shell or `app/.env`; `VITE_REVEAL_TX` optionally sets its reveal transaction link).

The testnet run sends real transactions and takes about 17 minutes. Copy `.env.example` to `.env`, fill in testnet-only keys that hold tBNB, then:

```bash
forge build
npx tsx scripts/e2e.ts --yes
```

## Documentation

- [Spec](docs/SPEC.md)
- [Testnet deployments](docs/DEPLOYMENTS.md)
- [Confidentiality](docs/CONFIDENTIALITY.md)
- [HCU costs](docs/HCU.md)

## License

[BSD-3-Clause-Clear](LICENSE).
