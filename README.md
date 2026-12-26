<div align="center">

# Sealed Season

**Lock or stay flexible, without knowing which pays more until the season ends.**

A reward vault where deposits are encrypted and the two reward weights stay sealed, built with Zama FHE for BNB Smart Chain testnet. The code here is v2, which has run on BSC testnet with our own wallets only.

![Solidity](https://img.shields.io/badge/Solidity-0.8.27-363636)
![Zama fhEVM](https://img.shields.io/badge/@fhevm%2Fsolidity-0.14.9-ffd208)
[![License](https://img.shields.io/badge/license-BSD--3--Clause--Clear-blue)](LICENSE)

</div>

## What it is

**Problem.** A points program with a public formula gets farmed: people optimise for the formula. A hidden off-chain formula asks users to trust whoever holds it, and insiders can still use it.

**Solution.** Each deposit is split into a flexible part and a locked part. Both earn points for balance x time, each with its own weight. The weights are drawn at random on chain inside public ranges, stored encrypted, and the contract never gives anyone permission to decrypt them before the reveal. So a user choosing to give up liquidity does not know what it will pay. Tier probing can narrow this down (see [Trust and limitations](#trust-and-limitations)).

**History.** In v1 the sealed weights did not change payouts, because one term was many orders of magnitude larger than the others. v2 replaces the formula.

**Why FHE.** With commit-reveal or a private backend, someone has to know the weights during the season, and users have to trust that person not to use them. Here the weights are generated on chain already encrypted, so nobody can decrypt them before the reveal. The same contract computes rewards on encrypted deposits, so users do not have to publish their balances either. Tiers do leak some information about the weights (see [Trust and limitations](#trust-and-limitations)).

## How it works

**Sealed setup.** The operator deploys a season with a public window, epoch length, pool size and limits, submits three encrypted tier thresholds, and funds the pool. The contract draws `wF` in [256, 768) and `wL` in [384, 1408) with `FHE.randEuint64`.

**Encrypted split deposits.** A user deposits an ERC-7984 token and asks for part of it to be locked. Amount and split are encrypted. The flexible part can be withdrawn during the season. The locked part comes back at claim.

```
P      = wF * (min(accF, maxAcc) >> 10) + wL * (min(accL, maxAcc) >> 10)
reward = floor(P * pool / total)
```

`accF` and `accL` are balance x seconds for each part. The shift makes the scoring unit 1024 seconds. `maxAcc` is public and exists to prevent overflow.

**Tiers, not points.** Once per epoch a user can refresh and decrypt their own tier (0 to 3). Nobody gets decrypt access to exact points.

**Reveal and claim.** After the end, anyone can finalize participants and request the reveal. `submitReveal` checks the signatures of Zama's key management service (KMS) with `FHE.checkSignatures`. Each participant then claims both parts of the principal plus the reward, as one encrypted transfer.

**Do the weights matter?** A test at real scale says yes. Two users put in 100 cUSDC each for 4 days, pool 50 cUSDC, alice 75/25 flexible/locked and bob 25/75:

| Weights (wF, wL) | alice | bob |
|---|---|---|
| (600, 500) | 26.136363 | 23.863636 |
| (300, 1200) | 17.5 | 32.5 |

`test_realScale_weightsChangePayoutByMoreThanFivePercent` in [test/SealedSeason.t.sol](test/SealedSeason.t.sol). The difference is 33.04% for alice and 36.19% for bob.

## Screenshots

The v2 app. **All three use simulated data:** the RPC responses were mocked in a headless browser, and no season exists at the addresses shown.

**Join (simulated data)**

![Join page with mint, shield, operator approval and split deposit, simulated data](docs/images/join.png)

**My Season (simulated data)**

![My Season page with status, tier, withdraw and claim, simulated data](docs/images/my-season.png)

**Reveal and audit (simulated data)**

![Reveal page with revealed weights, thresholds and total, simulated data](docs/images/reveal.png)

## What is live today

**The hosted app is still v1.** v2 has run end to end on BSC testnet with real FHE, using our own wallets. No outside user has used either version.

| Piece | Version | Evidence |
|---|---|---|
| Finished test season, source verified | v1 | [`0x6f475f519f5b88e73845275362ca7b0101507f5a`](https://testnet.bscscan.com/address/0x6f475f519f5b88e73845275362ca7b0101507f5a) |
| End-to-end run on that season, 53 of 53 checks | v1 | [docs/DEPLOYMENTS.md](docs/DEPLOYMENTS.md) |
| Second test season, used from a browser wallet | v1 | [`0x7990e3A36d8a2B73Df4DF0dB99675710b9BA79B0`](https://testnet.bscscan.com/address/0x7990e3A36d8a2B73Df4DF0dB99675710b9BA79B0) |
| Hosted web app, built from the v1 code | v1 | [sealed-season.vercel.app](https://sealed-season.vercel.app/) |
| Vault contract | v2 | [contracts/SealedSeason.sol](contracts/SealedSeason.sol) |
| End-to-end testnet run, 75 of 75 checks, on [`0x1c39e250ab480aff5a0c7731863aaa84b5f8777d`](https://testnet.bscscan.com/address/0x1c39e250ab480aff5a0c7731863aaa84b5f8777d) | v2 | [docs/DEPLOYMENTS.md](docs/DEPLOYMENTS.md) |
| 68 tests passing on the local cleartext stack | v2 | `forge test` |
| HCU (FHE compute cost) per function, all under the per-transaction limits, local measurement | v2 | [docs/HCU.md](docs/HCU.md), [test/HCU.t.sol](test/HCU.t.sol) |
| Web app for v2, run locally. One browser run with a real wallet (the operator's own, the only participant): deposit, claim, reward verification | v2 | [app/](app/), [docs/DEPLOYMENTS.md](docs/DEPLOYMENTS.md) |

The local `@fhevm/forge` stack checks logic and access rules. It does no real encryption.

**Not done yet**

- Updating the hosted app to v2.
- A public season with outside users.
- Security audit.

## Live deployment

The only v2 season so far was a finished 15-minute test run, and the v1 seasons are finished too. Transactions are listed in [docs/DEPLOYMENTS.md](docs/DEPLOYMENTS.md).

**App pages** (v2 code):

| Page | What it does |
|---|---|
| Join | Mint mock USDC, shield it into cUSDC, approve the season as operator, deposit with a locked amount |
| My Season | Decrypt your balances and tier, refresh the tier, withdraw flexible funds, claim, emergency withdraw |
| Reveal and audit | Read the revealed values, recompute your own reward, try decrypts that should be refused |

**How Zama is used.** The contract uses `@fhevm/solidity` for encrypted math, random weights, access control and the KMS proof check, with `ZamaBscConfig` for BSC testnet. The token interface is OpenZeppelin's ERC-7984. The app and scripts use `@zama-fhe/sdk` to encrypt inputs and decrypt values.

**How BNB is used.** The target chain is BNB Smart Chain testnet (chain 97). Gas is paid in tBNB. The season uses these existing mock tokens:

| Token | Address |
|---|---|
| cUSDC mock (ERC-7984) | `0xbD875FBC6048461f703691793049Da082CeF9e78` |
| USDC mock | `0xf468c93b4f9c5fc72698d0674b7c5c61ced124dc` |

## Trust and limitations

Full table and calculations: [docs/CONFIDENTIALITY.md](docs/CONFIDENTIALITY.md).

| Item | Everyone | The user | The operator |
|---|---|---|---|
| Weights | after reveal | after reveal | after reveal |
| Tier thresholds | after reveal | after reveal | always (they set them) |
| Balances and amounts | no access* | own | no access* |
| Points | no access* | no access; can compute their own after reveal | no access* |
| Tier | never | own | never |
| Total points | after reveal | after reveal | after reveal |
| Reward | no access* | own | no access* |

\* "No access" means the contract gives no decrypt permission. It does not mean the value stays unknown.

- **The weak point.** Someone who never needs the money back will lock anyway, because locking pays more on average (`wL > wF` for about 86% of weight pairs). The sealed weights matter mostly to people who value liquidity.
- **Tiers can leak the weight ratio.** A prober with several funded wallets who knows the thresholds can learn a lot early in the season. Calculated for the public preset: 16 wallets and about 1,800 cUSDC for one day settle whether locking pays more in about 89% of draws. Nothing in the contract prevents it, and the mock token is free to mint.
- **Thresholds are only partly hidden.** The test values are public in `scripts/deploy.ts`. The public preset scales each by an unprinted random 70% to 140%, so a prober still knows the rough range. The operator's own script picks them, so the operator could record them. Hiding them raises the cost of probing but does not prevent it: the ratio `wL / wF` [can be recovered without them](docs/CONFIDENTIALITY.md#if-the-prober-does-not-know-the-thresholds).
- **Privacy after the reveal needs several independent participants.** The total becomes public. With 2 participants, total minus your own points is the other's exact points.
- **Public:** participant addresses, the timing of deposits, withdrawals and refreshes, the pool size, and amounts wrapped into or unwrapped from cUSDC.
- **Splitting across wallets gets around `maxAcc`.**
- **Participant slots can be squatted:** a zero deposit takes one of them.
- **Principal is locked from the season end until the reveal.** The reveal must be submitted within 7 days of the end. After that it is closed and `emergencyWithdraw` returns principal only.
- **The operator can take the pool back only when it can never be paid:** the reveal disabled rewards, or no reveal arrived within 7 days. A late keeper therefore costs participants their rewards.
- **The last two rules are tested locally only.** The latest testnet season has them, but the run did not exercise them.

## Under the hood

| Path | Contents |
|---|---|
| [contracts/](contracts/) | `SealedSeason.sol`, one season per deployment |
| [test/](test/) | Forge tests, HCU measurements, mocks |
| [app/](app/) | Web app (Vite, React) |
| [scripts/](scripts/) | Deploy (`deploy.ts`), keeper (`keeper.ts`), end-to-end run (`e2e.ts`), SDK setup |
| [docs/](docs/) | Spec, confidentiality, deployments, design, HCU |

`finalize` takes at most 6 participants per transaction because of the 20M HCU limit. A full public season of 500 needs at least 84 `finalize` transactions before the reveal can be requested. Each costs 2,938,000 HCU per user, while joining costs 1,291,064.

## Setup and checks

Needs Node 22+ and Foundry (tested with 1.8.3).

```bash
npm ci
forge soldeer install
forge test
npx tsc -p .
```

Run the web app with `npm run app` (http://localhost:5173), or build it with `npm run build:app`. It has no default season: add `?season=0x...` to the URL or set `VITE_SEASON` (in the shell or `app/.env`; `VITE_REVEAL_TX` optionally sets the reveal transaction link). It works only with a v2 season.

The scripts send real transactions on chain 97. Copy `.env.example` to `.env` and fill in testnet-only keys that hold tBNB.

```bash
forge build
npx tsx scripts/deploy.ts --yes              # 1-hour test season
npx tsx scripts/deploy.ts --yes --public     # 4-day public season
npx tsx scripts/keeper.ts 0xSeason --yes     # settle an ended season
npx tsx scripts/e2e.ts --yes                 # end-to-end run, about 25 minutes
```

## Documentation

- [Spec](docs/SPEC.md)
- [Confidentiality](docs/CONFIDENTIALITY.md)
- [HCU costs](docs/HCU.md)
- [Design record for v2](docs/DESIGN_V2.md)
- [Testnet deployments](docs/DEPLOYMENTS.md)
- [Path to mainnet](docs/MAINNET.md)

## License

[BSD-3-Clause-Clear](LICENSE).
