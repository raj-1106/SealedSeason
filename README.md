<div align="center">

# Sealed Season

**Earn rewards without revealing your position.**

A reward vault where your deposit and how much of it you lock stay encrypted, built with Zama FHE for BNB Smart Chain testnet. The code here is v2.1, run end to end on testnet with our own wallets.

![Solidity](https://img.shields.io/badge/Solidity-0.8.27-363636)
![Zama fhEVM](https://img.shields.io/badge/@fhevm%2Fsolidity-0.14.9-ffd208)
[![License](https://img.shields.io/badge/license-BSD--3--Clause--Clear-blue)](LICENSE)

</div>

## What it is

**Problem.** You should be able to earn rewards without revealing your position. On a public chain, a normal rewards vault shows every deposit, every balance and every reward to anyone who looks.

**Solution.** You deposit an encrypted amount and choose, also encrypted, how much of it to lock. The flexible part can be withdrawn during the season. The locked part stays until claim. Each part earns points for balance x time with its own weight. After the season one contract scores everyone and pays a share of a funded pool.

The two weights are drawn at random on chain inside public ranges and stored encrypted until the reveal. So you choose whether to give up liquidity without knowing what it will pay.

**Why FHE.** If the only goal were hiding the weights during the season, FHE would not be needed. Drawing them after the end, with VRF or a randomness beacon, would do that. FHE is needed for the positions: deposits, balances, the flexible and locked split, points and rewards stay encrypted while the contract scores everyone and pays out on chain. The sealed weights are the second property. What can still be inferred is listed under [Trust and limitations](#trust-and-limitations).

## How it works

**Sealed setup.** The operator deploys a season with a public window, pool size and limits. `setup` draws `wF` in [256, 768) and `wL` in [384, 1408) with `FHE.randEuint64`.

**Funding checked first.** `fundPool` pulls the pool and makes the amount received public. Anyone can then call `confirmFunding` with the value signed by Zama's key management service (KMS). Deposits open only if the full pool arrived.

**Encrypted split deposits.** A user deposits an ERC-7984 token and asks for part of it to be locked. Amount and split are encrypted.

```
P      = wF * (min(accF, maxAcc) >> 10) + wL * (min(accL, maxAcc) >> 10)
reward = floor(P * pool / total)
```

`accF` and `accL` are balance x seconds for each part. The shift makes the scoring unit 1024 seconds. `maxAcc` is public and exists to prevent overflow.

**Settle, reveal, claim.** After the end, any wallet can settle: finalize participants in batches, request the reveal, and submit the KMS-signed weights and total. The app has a button for this and `scripts/keeper.ts` does the same. Each participant then claims both parts of the principal plus the reward in one encrypted transfer.

**Do the weights matter?** Only if people split differently. If everyone locks 100%, the weights cancel out of the shares and payouts are plain balance x time (`test_allLocked_weightsCancel`). Locking usually pays more (`wL > wF` in about 86% of draws), so the choice matters mainly to people who value liquidity. When splits differ, the weights change payouts. Two users put in 100 cUSDC each for 4 days, pool 50 cUSDC, alice 75/25 flexible/locked and bob 25/75:

| Weights (wF, wL) | alice | bob |
|---|---|---|
| (600, 500) | 26.136363 | 23.863636 |
| (300, 1200) | 17.5 | 32.5 |

Both tests are in [test/SealedSeason.t.sol](test/SealedSeason.t.sol). The table is `test_realScale_weightsChangePayoutByMoreThanFivePercent`.

## Screenshots

The v2.1 app. **All three use simulated data:** the RPC and wallet were mocked in a headless browser, and no season exists at the addresses shown.

**Join (simulated data)**

![Join page with mint, shield, operator approval and split deposit, simulated data](docs/images/join.png)

**My Season (simulated data)**

![My Season page with status, balances, withdraw and claim, simulated data](docs/images/my-season.png)

**Reveal and audit (simulated data)**

![Reveal page with revealed weights and total, simulated data](docs/images/reveal.png)

## What is live today

**The hosted app serves v2. This repository holds v2.1.** Both ran on BSC testnet with real FHE, using our own wallets. v2.1 removes tiers, checks the pool funding on chain before deposits open, and adds a settle button. **v2.1 has had one scripted testnet run; its app has not been tried with a real wallet.** No outside user has used it.

| Piece | Version | Evidence |
|---|---|---|
| Hosted web app | v2 | [sealed-season.vercel.app](https://sealed-season.vercel.app/) |
| End-to-end testnet run, 75 of 75 checks, source verified | v2 | [`0x1c39e250ab480aff5a0c7731863aaa84b5f8777d`](https://testnet.bscscan.com/address/0x1c39e250ab480aff5a0c7731863aaa84b5f8777d), [transactions](docs/DEPLOYMENTS.md) |
| End-to-end testnet run, 78 of 78 checks | v2 | [`0xbed4dfe293f12d95acbcc8c6bd8d713d962455eb`](https://testnet.bscscan.com/address/0xbed4dfe293f12d95acbcc8c6bd8d713d962455eb), [transactions](docs/DEPLOYMENTS.md) |
| Browser test season with one participant (our own wallet): deposit, claim, reward verification | v2 | [`0x21a2197BCAc50ef1aB66CaBc063621548313AD0f`](https://testnet.bscscan.com/address/0x21a2197BCAc50ef1aB66CaBc063621548313AD0f), [transactions](docs/DEPLOYMENTS.md) |
| End-to-end testnet run, 71 of 71 checks, including funding confirmation, source verified | v2.1 | [`0xd1e8646ba79c63fc7fb85632a5cbb6fd9884b216`](https://testnet.bscscan.com/address/0xd1e8646ba79c63fc7fb85632a5cbb6fd9884b216), [transactions](docs/DEPLOYMENTS.md) |
| Vault contract | v2.1 | [contracts/SealedSeason.sol](contracts/SealedSeason.sol) |
| Web app with settle button, checked against a mocked RPC and wallet | v2.1, not hosted | [app/](app/) |
| 79 tests passing on the local cleartext stack | v2.1 | `forge test` |
| HCU (FHE compute cost) per function, local measurement | v2.1 | [docs/HCU.md](docs/HCU.md), [test/HCU.t.sol](test/HCU.t.sol) |

The local `@fhevm/forge` stack checks logic and access rules. It does no real encryption.

**Not done yet**

- Trying the v2.1 app, including the settle button, with a real wallet on testnet.
- Updating the hosted app to v2.1.
- A public season with outside users.
- Security audit.

## Live deployment

[sealed-season.vercel.app](https://sealed-season.vercel.app/) serves v2. There have been several v2 testnet seasons, all finished: the 75-check run, the 78-check run and the browser test season. Transactions are in [docs/DEPLOYMENTS.md](docs/DEPLOYMENTS.md). v2.1 has one finished test season from its end-to-end run.

**App pages** (v2.1 code):

| Page | What it does |
|---|---|
| Join | Mint mock USDC, shield it into cUSDC, approve the season as operator, deposit with a locked amount |
| My Season | Decrypt your balances, withdraw flexible funds, claim, emergency withdraw |
| Reveal and audit | Settle an ended season, read the revealed values, recompute your own reward, try decrypts that should be refused |

**How Zama is used.** The contract uses `@fhevm/solidity` for encrypted math, random weights, access control and the KMS proof checks (funding and reveal), with `ZamaBscConfig` for BSC testnet. The token interface is OpenZeppelin's ERC-7984. The app and scripts use `@zama-fhe/sdk` to encrypt inputs and decrypt values.

**How BNB is used.** The target chain is BNB Smart Chain testnet (chain 97). Gas is paid in tBNB. A season uses these existing mock tokens:

| Token | Address |
|---|---|
| cUSDC mock (ERC-7984) | `0xbD875FBC6048461f703691793049Da082CeF9e78` |
| USDC mock | `0xf468c93b4f9c5fc72698d0674b7c5c61ced124dc` |

## Trust and limitations

Full table and calculations: [docs/CONFIDENTIALITY.md](docs/CONFIDENTIALITY.md).

| Item | Everyone | The user | The operator |
|---|---|---|---|
| Weights | after reveal | after reveal | after reveal |
| Balances and amounts | no access* | own | no access* |
| Points | no access* | no access; can compute their own after reveal | no access* |
| Total points | after reveal | after reveal | after reveal |
| Reward | no access* | own | no access* |
| Funded amount (the pool or 0) | public | public | public |

\* "No access" means the contract gives no decrypt permission. It does not mean the value stays unknown.

- **Zama's KMS committee is trusted.** Enough of its members colluding could decrypt values early or sign false ones, and the contract could not tell.
- **Zama's coprocessor is trusted to compute correctly.** The contract cannot check the results.
- **The weak point.** Someone who never needs the money back will lock anyway, because locking pays more on average. If everyone does, the weights change nothing.
- **Privacy after the reveal needs several independent participants.** The total becomes public. With 2 participants, total minus your own points is the other's exact points.
- **Public:** participant addresses, the timing of deposits, withdrawals and claims, the pool size, and amounts wrapped into or unwrapped from cUSDC.
- **Splitting across wallets gets around `maxAcc`.**
- **Participant slots can be squatted:** a zero deposit takes one of them.
- **Principal is locked from the season end until the reveal.** The reveal must be submitted within 7 days of the end. After that it is closed and `emergencyWithdraw` returns principal only.
- **The operator gets the pool back only when it can never be paid:** after a missed reveal, when the reveal disabled rewards, or when the funding was never confirmed by the end. A late settlement therefore costs participants their rewards. Any wallet can settle.
- **Unaudited, mock tokens.**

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

Run the web app with `npm run app` (http://localhost:5173), or build it with `npm run build:app`. It has no default season: add `?season=0x...` to the URL or set `VITE_SEASON` (in the shell or `app/.env`; `VITE_REVEAL_TX` optionally sets the reveal transaction link). It works only with a v2.1 season.

The scripts send real transactions on chain 97. Copy `.env.example` to `.env` and fill in testnet-only keys that hold tBNB.

```bash
forge build
npx tsx scripts/deploy.ts --yes              # 1-hour test season
npx tsx scripts/deploy.ts --yes --public     # 4-day public season
npx tsx scripts/keeper.ts 0xSeason --yes     # settle an ended season
npx tsx scripts/e2e.ts --yes                 # end-to-end run
```

Run before the end on a funded but unconfirmed season, the keeper confirms the funding instead.

## Documentation

- [Spec](docs/SPEC.md)
- [Confidentiality](docs/CONFIDENTIALITY.md)
- [HCU costs](docs/HCU.md)
- [Design record for v2](docs/DESIGN_V2.md)
- [Testnet deployments](docs/DEPLOYMENTS.md), including earlier versions
- [Path to mainnet](docs/MAINNET.md)

## License

[BSD-3-Clause-Clear](LICENSE).
