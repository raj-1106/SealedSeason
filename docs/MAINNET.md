# Path to BNB Smart Chain mainnet

Sealed Season runs on testnet only and is unaudited. It should not hold real funds yet. This page lists what is ready,
what blocks a launch and what has not been checked. The current contract is v2.1, which has had one testnet run.

## Zama on BSC mainnet

- Zama announced that the protocol is live on BSC testnet and that
  [mainnet is planned for Q1 2027](https://www.zama.org/post/zama-is-now-multichain-bringing-confidentiality-to-the-bnb-chain-ecosystem).
- `@fhevm/solidity` 0.14.9 already has chain 56 addresses in `ZamaBscConfig`, which the contract inherits. No contract
  change should be needed for network settings. This has not been tested on mainnet.
- `@zama-fhe/sdk` 3.9.2 ships a `bscTestnet` chain preset only. The app and scripts need a mainnet preset.

## Gas measured on testnet

From the 2026-12-26 run of the earlier v2 build ([DEPLOYMENTS.md](DEPLOYMENTS.md)), not from v2.1. v2.1 adds a
`confirmFunding` transaction and changes `setup`, `fundPool` and the reveal, none of which is measured. Gas units only;
mainnet prices and any Zama protocol fees are not included.

| Action (v2) | Gas used | Who pays |
|---|---|---|
| Deploy | 3,187,473 | operator |
| `setup` + `fundPool` | 1,170,398 | operator |
| `deposit` | about 1.0 to 1.1 million | user |
| `withdraw` | about 900,000 | user |
| `claim` | 689,509 | user |
| `finalize`, 2 users | 959,965 | anyone |
| `requestReveal` + `submitReveal` | 751,674 | anyone |

`finalize` takes at most 6 users per transaction (FHE compute limit, [HCU.md](HCU.md)), so a full season of 500 needs
at least 84 transactions.

## Blockers before real funds

1. **Audit.** None has been done.
2. **Slot squatting.** A zero deposit takes one of the capped participant places. Amounts are encrypted, so a public
   entry bond or an operator allowlist is the likely fix.
3. **Settlement automation.** `keeper.ts` is run by hand, and a reveal more than 7 days late forfeits all rewards. An
   unconfirmed pool funding keeps deposits closed. It needs a scheduler, retries (an RPC timeout stopped one testnet run
   before it sent anything) and monitoring. The calls are permissionless, so anyone can also settle.
4. **Real token.** The vault needs an ERC-7984 wrapper for a mainnet stablecoin. Whether one exists on BSC has not
   been checked. The deposit limits assume 6 decimals, so the wrapper's decimals must be confirmed.

## Not checked

- Zama protocol fees for encrypted inputs and decryption on BSC mainnet.
- Relayer limits and uptime under a full season.
- Legal treatment of a confidential reward programme in any country.

## Rollout order

1. Fix blocker 2 and rerun the tests and the testnet run.
2. Audit.
3. When Zama mainnet is live on BSC: add the SDK preset, confirm the token wrapper and run one small capped season with
   our own funds.
4. Open a public season with a low participant limit and `maxAcc`, then raise both.
