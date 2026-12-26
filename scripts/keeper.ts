// Settle an ended season on BSC testnet: finalize everyone, request the reveal, submit it. SENDS REAL TRANSACTIONS.
// Before end it only confirms a pending pool funding, if there is one.
// Usage: npx tsx scripts/keeper.ts 0xSeason --yes    (safe to re-run: finished steps are skipped)
// Env (names only): BSC_TESTNET_RPC_URL, OPERATOR_PRIVATE_KEY (any funded key works; these calls are permissionless)
import { isAddress, parseAbi, type Address, type Hex } from "viem";

const season = process.argv[2] as Address;
if (!isAddress(season ?? "") || !process.argv.includes("--yes")) {
  console.error("Usage: npx tsx scripts/keeper.ts 0xSeason --yes (sends real transactions on chain 97)");
  process.exit(2);
}
const { makeSdk, need, publicDecrypt } = await import("./lib/sdk.ts");

const BATCH = 6; // 7 users in one finalize exceed the 20M HCU limit (measured, see docs/HCU.md)
const abi = parseAbi([
  "function end() view returns (uint64)",
  "function poolFunded() view returns (bool)",
  "function fundingConfirmed() view returns (bool)",
  "function fundedHandle() view returns (bytes32)",
  "function confirmFunding(bytes cleartexts, bytes proof)",
  "function participantCount() view returns (uint256)",
  "function participants(uint256) view returns (address)",
  "function finalized(address) view returns (bool)",
  "function revealRequested() view returns (bool)",
  "function revealed() view returns (bool)",
  "function revealHandles() view returns (bytes32[])",
  "function finalize(address[] users)",
  "function requestReveal()",
  "function submitReveal(bytes cleartexts, bytes proof)",
]);

const op = makeSdk(need("OPERATOR_PRIVATE_KEY") as Hex);
const pc = op.publicClient;
if ((await pc.getChainId()) !== 97) throw new Error("RPC is not chain 97");

const read = <T>(functionName: string, args: unknown[] = []) =>
  pc.readContract({ address: season, abi, functionName, args } as never) as Promise<T>;
const write = async (functionName: string, args: unknown[] = []) => {
  const hash = await op.walletClient.writeContract({ address: season, abi, functionName, args } as never);
  console.log(`${functionName} tx: ${hash}`);
  if ((await pc.waitForTransactionReceipt({ hash })).status !== "success") throw new Error(`${functionName} reverted`);
};

const [end, block] = await Promise.all([read<bigint>("end"), pc.getBlock()]);
if (block.timestamp < end) {
  if (!(await read<boolean>("poolFunded")) || (await read<boolean>("fundingConfirmed"))) {
    throw new Error(`season has not ended, ${end - block.timestamp}s left`);
  }
  const { pub } = await publicDecrypt(op.sdk, async () => [await read<Hex>("fundedHandle")]);
  await write("confirmFunding", [pub.abiEncodedClearValues, pub.decryptionProof]);
  console.log((await read<boolean>("fundingConfirmed"))
    ? "funding confirmed: deposits are open during the season"
    : "funding rejected: the operator was short, fundPool can be called again before start");
  process.exit(0);
}
if (!(await read<boolean>("fundingConfirmed"))) {
  throw new Error("funding was never confirmed, so there is nothing to settle. If fundPool ran, the operator can call recoverPool");
}

if (!(await read<boolean>("revealRequested"))) {
  const count = await read<bigint>("participantCount");
  const pending: Address[] = [];
  for (let i = 0n; i < count; i++) {
    const user = await read<Address>("participants", [i]);
    if (!(await read<boolean>("finalized", [user]))) pending.push(user);
  }
  console.log(`${count} participants, ${pending.length} to finalize`);
  for (let i = 0; i < pending.length; i += BATCH) await write("finalize", [pending.slice(i, i + BATCH)]);
  await write("requestReveal");
}

if (!(await read<boolean>("revealed"))) {
  const { pub } = await publicDecrypt(op.sdk, () => read<Hex[]>("revealHandles"));
  // Submit the bytes exactly as the KMS signed them.
  await write("submitReveal", [pub.abiEncodedClearValues, pub.decryptionProof]);
}
console.log("revealed: participants can now claim");
process.exit(0); // the SDK keeps handles open
