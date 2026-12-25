/// <reference types="vite/client" />
import { createPublicClient, createWalletClient, custom, http, isAddress, parseAbi, zeroHash, type Account, type Address, type Hex } from "viem";
import { generatePrivateKey, privateKeyToAccount } from "viem/accounts";
import { bscTestnet as viemBsc } from "viem/chains";
import { MemoryStorage, NotEntitledError, ZamaSDK, bscTestnet } from "@zama-fhe/sdk";
import { web } from "@zama-fhe/sdk/web";
import { createConfig } from "@zama-fhe/sdk/viem";

export const CUSDC = "0xbD875FBC6048461f703691793049Da082CeF9e78" as Address;
export const USDC = "0xf468c93b4f9c5fc72698d0674b7c5c61ced124dc" as Address;
export const EXPLORER = "https://testnet.bscscan.com";
const RPC = "https://bsc-testnet.bnbchain.org";

// Season: ?season=0x.. , else VITE_SEASON, else a finished test season.
const DEFAULT_SEASON = "0x6f475f519f5b88e73845275362ca7b0101507f5a";
const DEFAULT_REVEAL_TX = "0xf532c88f72b00687d467d4ed5171812a8f0710be4352cc3accd4ed54c3b28e5a";
const envSeason: string | undefined = import.meta.env.VITE_SEASON || undefined;
const fromUrl = new URLSearchParams(location.search).get("season");
export const seasonInput = fromUrl ?? envSeason ?? DEFAULT_SEASON;
export const SEASON: Address | undefined = isAddress(seasonInput) ? seasonInput : undefined;
/** True when the address came from the link, not from this app's own setting. */
export const seasonFromLink = !!SEASON && fromUrl !== null && fromUrl.toLowerCase() !== (envSeason ?? DEFAULT_SEASON).toLowerCase();

const isSeason = (a?: string) => !!a && !!SEASON && a.toLowerCase() === SEASON.toLowerCase();
const revealTx: string | undefined = isSeason(DEFAULT_SEASON) ? DEFAULT_REVEAL_TX : isSeason(envSeason) ? import.meta.env.VITE_REVEAL_TX || undefined : undefined;
export const revealLink = revealTx
  ? { href: `${EXPLORER}/tx/${revealTx}`, label: "submitReveal transaction" }
  : { href: `${EXPLORER}/address/${SEASON}#events`, label: "the contract's events" };

/** euint64 / euint8 / externalEuint64 are bytes32 in the ABI. */
export const seasonAbi = parseAbi([
  "function token() view returns (address)",
  "function operator() view returns (address)",
  "function start() view returns (uint64)",
  "function end() view returns (uint64)",
  "function epochLen() view returns (uint64)",
  "function numEpochs() view returns (uint64)",
  "function pool() view returns (uint64)",
  "function minAcc() view returns (uint64)",
  "function maxParticipants() view returns (uint32)",
  "function base(uint256) view returns (uint64)",
  "function k(uint256) view returns (uint8)",
  "function setupDone() view returns (bool)",
  "function poolFunded() view returns (bool)",
  "function revealRequested() view returns (bool)",
  "function revealed() view returns (bool)",
  "function rewardsEnabled() view returns (bool)",
  "function participants(uint256) view returns (address)",
  "function participantCount() view returns (uint256)",
  "function finalizedCount() view returns (uint256)",
  "function isParticipant(address) view returns (bool)",
  "function held(address) view returns (bool)",
  "function claimed(address) view returns (bool)",
  "function checkins(address) view returns (uint64)",
  "function lastRefreshEpoch(address) view returns (uint64)",
  "function balanceHandle(address) view returns (bytes32)",
  "function accHandle(address) view returns (bytes32)",
  "function tierHandle(address) view returns (bytes32)",
  "function pointsHandle(address) view returns (bytes32)",
  "function rewardHandle(address) view returns (bytes32)",
  "function revealedWeights(uint256) view returns (uint64)",
  "function revealedCaps(uint256) view returns (uint64)",
  "function revealedThresholds(uint256) view returns (uint64)",
  "function totalClear() view returns (uint64)",
  "function fundedClear() view returns (uint64)",
  "function deposit(bytes32 amount, bytes proof)",
  "function withdraw(bytes32 amount, bytes proof)",
  "function refreshTier()",
  "function claim()",
  "function emergencyWithdraw()",
  "error BadConfig()",
  "error NotOperator()",
  "error AlreadySetup()",
  "error NotSetup()",
  "error AlreadyFunded()",
  "error NotReady()",
  "error OutsideWindow()",
  "error NotEnded()",
  "error NotParticipant()",
  "error AlreadyRefreshed()",
  "error NotAllFinalized()",
  "error AlreadyRequested()",
  "error NotRequested()",
  "error AlreadyRevealed()",
  "error NotRevealed()",
  "error AlreadyClaimed()",
  "error ParticipantCapReached()",
  "error RescueNotOpen()",
]);

export const tokenAbi = parseAbi([
  "function setOperator(address operator, uint48 until)",
  "function isOperator(address holder, address spender) view returns (bool)",
  "function confidentialBalanceOf(address) view returns (bytes32)",
]);
export const usdcAbi = parseAbi([
  "function mint(address to, uint256 amount)",
  "function balanceOf(address) view returns (uint256)",
]);

export const publicClient = createPublicClient({ chain: viemBsc, transport: http(RPC), batch: { multicall: true } });

function build(account: Address, walletClient: ReturnType<typeof createWalletClient>) {
  const config = createConfig({
    chains: [{ ...bscTestnet, network: RPC }],
    publicClient,
    walletClient: walletClient as never,
    relayers: { [bscTestnet.id]: web() },
    // In memory, one per session: the default IndexedDB would keep decrypted values on disk.
    storage: new MemoryStorage(),
  });
  return { account, walletClient, sdk: new ZamaSDK(config) };
}

export const wallet = () => (window as unknown as { ethereum?: any }).ethereum;

export async function connect() {
  const eth = wallet();
  if (!eth) throw new Error("No browser wallet found");
  await eth.request({ method: "eth_requestAccounts" });
  try {
    await eth.request({ method: "wallet_switchEthereumChain", params: [{ chainId: "0x61" }] });
  } catch (e) {
    // 4902 = unknown chain (MetaMask mobile nests it). Anything else, such as a rejection, stops here.
    const err = e as { code?: number; data?: { originalError?: { code?: number } } };
    if (err.code !== 4902 && err.data?.originalError?.code !== 4902) throw e;
    await eth.request({
      method: "wallet_addEthereumChain",
      params: [{ chainId: "0x61", chainName: "BSC Testnet", rpcUrls: [RPC], blockExplorerUrls: [EXPLORER], nativeCurrency: { name: "tBNB", symbol: "tBNB", decimals: 18 } }],
    });
  }
  if (Number(await eth.request({ method: "eth_chainId" })) !== 97) throw new Error("Your wallet is not on BSC testnet (chain 97). Switch networks, then connect again.");
  // Read again: the account can change while the network prompt is open.
  const [account] = (await eth.request({ method: "eth_accounts" })) as Address[];
  if (!account) throw new Error("The wallet shared no account");
  return build(account, createWalletClient({ account, chain: viemBsc, transport: custom(eth) }));
}
export type Session = Awaited<ReturnType<typeof connect>>;

/** Throwaway in-browser key with no on-chain rights: the "stranger". */
export function strangerSession(): Session {
  const acct: Account = privateKeyToAccount(generatePrivateKey());
  return build(acct.address, createWalletClient({ account: acct, chain: viemBsc, transport: http(RPC) }));
}

/** Simulate first so a revert names the contract's error, then send and wait. Returns the tx hash. */
export async function send(s: Session, call: { address: Address; abi: readonly unknown[]; functionName: string; args?: readonly unknown[] }): Promise<Hex> {
  await publicClient.simulateContract({ ...call, account: s.account } as never);
  const hash = await s.walletClient.writeContract(call as never);
  // viem resolves with a replacement's receipt: only a repriced (sped up) one did what was asked.
  let replaced: string | undefined;
  const receipt = await publicClient.waitForTransactionReceipt({ hash, onReplaced: (r) => { if (r.reason !== "repriced") replaced = r.reason; } });
  if (replaced) throw new Error(`${call.functionName} did not happen: the transaction was ${replaced === "cancelled" ? "cancelled" : "replaced"} in your wallet (${receipt.transactionHash})`);
  if (receipt.status !== "success") throw new Error(`${call.functionName} reverted on chain (${receipt.transactionHash})`);
  return receipt.transactionHash;
}

/** `handle` must be set: a zero handle means there is nothing to decrypt and is never sent to the relayer. */
export async function decrypt(s: Session, handle: Hex, contract: Address, onRetry?: (next: number) => void): Promise<bigint> {
  if (handle === zeroHash) throw new Error("Nothing to decrypt yet");
  // A new permit starts at the current second; the relayer can reject it as requestValidity, so retry shortly after.
  for (let attempt = 1; ; attempt++) {
    try {
      const out = await s.sdk.decryption.decryptValues([{ encryptedValue: handle, contractAddress: contract }]);
      return BigInt(out[handle] as bigint);
    } catch (e) {
      if (attempt === 4 || !/requestValidity/.test((e as Error).message)) throw e;
      onRetry?.(attempt + 1);
      await new Promise((r) => setTimeout(r, 5000));
    }
  }
}

/** Only an access-rule rejection counts as "refused"; any other failure proves nothing. */
export const isRefusal = (e: unknown) => e instanceof NotEntitledError;
