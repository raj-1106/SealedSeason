import { createPublicClient, createWalletClient, http, type Hex } from "viem";
import { privateKeyToAccount } from "viem/accounts";
import { bscTestnet as viemBsc0 } from "viem/chains";
import { ZamaSDK, bscTestnet } from "@zama-fhe/sdk";
import { node } from "@zama-fhe/sdk/node";
import { createConfig } from "@zama-fhe/sdk/viem";

// Default fee estimate (~0.05 gwei) left a tx unmined on chain 97; pin 1 gwei.
const viemBsc = {
  ...viemBsc0,
  fees: { estimateFeesPerGas: async () => ({ maxFeePerGas: 1_000_000_000n, maxPriorityFeePerGas: 1_000_000_000n }) },
};

try { process.loadEnvFile(); } catch {} // .env is optional

export function need(name: string): string {
  const v = process.env[name];
  if (!v) throw new Error(`missing env ${name}`);
  return v;
}

/** Build a ZamaSDK on BSC testnet (97) for one local account. */
export function makeSdk(privateKey: Hex, rpcUrl = need("BSC_TESTNET_RPC_URL")) {
  const account = privateKeyToAccount(privateKey);
  const publicClient = createPublicClient({ chain: viemBsc, transport: http(rpcUrl) });
  const walletClient = createWalletClient({ account, chain: viemBsc, transport: http(rpcUrl) });
  const chain = { ...bscTestnet, network: rpcUrl };
  const config = createConfig({
    chains: [chain],
    publicClient,
    walletClient,
    relayers: { [chain.id]: node() },
  });
  return { sdk: new ZamaSDK(config), account, publicClient, walletClient };
}
