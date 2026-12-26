import { createPublicClient, createWalletClient, http, zeroHash, type Hex } from "viem";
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

/** Public decrypt with retries: right after a transaction the relayer can lag, and a lagging RPC can return a zero or
 *  old handle, so the handles are read again on every try. The KMS result is returned unchanged. */
export async function publicDecrypt(sdk: ZamaSDK, readHandles: () => Promise<readonly Hex[]>) {
  for (let attempt = 1; ; attempt++) {
    try {
      const handles = await readHandles();
      if (handles.includes(zeroHash)) throw new Error("zero handle read from the contract");
      return { handles, pub: await sdk.decryption.decryptPublicValues([...handles]) };
    } catch (e) {
      if (attempt === 6) throw e;
      console.log(`public decrypt failed, retry ${attempt}`);
      await new Promise((r) => setTimeout(r, 5000));
    }
  }
}
