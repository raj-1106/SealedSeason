// Deploy, set up and fund one season on BSC testnet (chain 97). SENDS REAL TRANSACTIONS.
// Usage: npx tsx scripts/deploy.ts --yes             1-hour test season (6 epochs x 10 minutes)
//        npx tsx scripts/deploy.ts --yes --public    4-day public season (4 daily epochs)
// Env (names only): BSC_TESTNET_RPC_URL, OPERATOR_PRIVATE_KEY, CUSDC_MOCK, USDC_MOCK
import { getContractAddress, parseAbi, zeroHash, type Abi, type Address, type Hex } from "viem";
import { readFileSync } from "node:fs";
import { randomInt } from "node:crypto";

if (!process.argv.includes("--yes")) {
  console.error("Refusing to run: this script sends real transactions on BSC testnet (chain 97). Re-run with --yes.");
  process.exit(2);
}
const { makeSdk, need } = await import("./lib/sdk.ts");

const U = 1_000_000n; // 1 cUSDC (6 decimals)
const PUBLIC = process.argv.includes("--public");
// Covers deploy, encrypt, setup, setOperator and fundPool, which take the same time for either season length.
const START_LEAD = 420n;
const EPOCH_LEN = PUBLIC ? 86_400n : 600n;
const NUM_EPOCHS = PUBLIC ? 4n : 6n;
const POOL = (PUBLIC ? 500n : 50n) * U;
// acc is base units x seconds, capped per part. 1.6e16 is about 46,296 cUSDC held for 4 days, and satisfies the
// contract's overflow bound: 500 * (767 + 1407) * (1.6e16 >> 10) = 1.698e19 < 2^64.
const MAX_ACC = 16_000_000_000_000_000n;
const MAX_PARTICIPANTS = PUBLIC ? 500 : 100;
// Points are weight * (acc >> 10), mean weight 512 flexible and 896 locked.
// The test values are public to anyone who reads this file. For the public season each one is scaled by a random
// 70% to 140%, which keeps their order; the result is never printed and only goes on chain encrypted.
const blur = (t: bigint) => (t * BigInt(randomInt(70, 141))) / 100n;
const THRESH = PUBLIC
  // about 100 cUSDC x 1 day, 500 x 2 days, 1000 x 4 days (all flexible 4.3e12, 4.3e13, 1.7e14; locked 1.75x that)
  ? ([blur(5_000_000_000_000n), blur(60_000_000_000_000n), blur(240_000_000_000_000n)] as const)
  // 100 cUSDC for the hour is 1.8e11 flexible and 3.1e11 locked
  : ([40_000_000_000n, 160_000_000_000n, 1_000_000_000_000n] as const);

const tokenAbi = parseAbi([
  "function setOperator(address operator, uint48 until)",
  "function confidentialBalanceOf(address) view returns (bytes32)",
]);
const usdcAbi = parseAbi(["function mint(address to, uint256 amount)"]);

const CUSDC = need("CUSDC_MOCK") as Address;
const USDC = need("USDC_MOCK") as Address;
const op = makeSdk(need("OPERATOR_PRIVATE_KEY") as Hex);
const pc = op.publicClient;
const me = op.account.address;
if ((await pc.getChainId()) !== 97) throw new Error("RPC is not chain 97");

const artifact = JSON.parse(readFileSync("out/SealedSeason.sol/SealedSeason.json", "utf8")) as {
  abi: Abi; bytecode: { object: Hex };
};

const mined = async (label: string, hash: Hex) => {
  console.log(`${label} tx: ${hash}`);
  const rc = await pc.waitForTransactionReceipt({ hash });
  if (rc.status !== "success") throw new Error(`${label} reverted`);
  return rc;
};

// The relayer can reject a freshly signed permit as requestValidity, so retry shortly after.
const cBal = async (): Promise<bigint> => {
  const h = (await pc.readContract({ address: CUSDC, abi: tokenAbi, functionName: "confidentialBalanceOf", args: [me] })) as Hex;
  if (h === zeroHash) return 0n;
  for (let attempt = 1; ; attempt++) {
    try {
      const r = await op.sdk.decryption.decryptValues([{ encryptedValue: h, contractAddress: CUSDC }]);
      return BigInt(r[h] as bigint);
    } catch (e) {
      if (attempt === 4 || !String(e).includes("requestValidity")) throw e;
      await new Promise((r) => setTimeout(r, 5000));
    }
  }
};

// Top up first: a short fundPool moves 0 and silently disables rewards.
const have = await cBal();
if (have < POOL) {
  const delta = POOL - have;
  await mined("mint USDC", await op.walletClient.writeContract({ address: USDC, abi: usdcAbi, functionName: "mint", args: [me, delta] }));
  const res = await op.sdk.createWrappedToken(CUSDC).shield(delta);
  console.log(`shield tx: ${res.txHash}`);
  if ((await cBal()) < POOL) throw new Error("operator cUSDC still below the pool");
}

const nonce = await pc.getTransactionCount({ address: me, blockTag: "pending" });
const season = getContractAddress({ from: me, nonce: BigInt(nonce) });
const start = (await pc.getBlock()).timestamp + START_LEAD;
const end = start + EPOCH_LEN * NUM_EPOCHS;

const rc = await mined("deploy", await op.walletClient.deployContract({
  abi: artifact.abi, bytecode: artifact.bytecode.object, nonce,
  args: [CUSDC, start, end, EPOCH_LEN, POOL, MAX_ACC, MAX_PARTICIPANTS],
}));
if (rc.contractAddress?.toLowerCase() !== season.toLowerCase()) throw new Error("unexpected season address");
console.log(`season: ${season} (${PUBLIC ? "public" : "test"} preset)`);
console.log(`start: ${new Date(Number(start) * 1000).toISOString()}  end: ${new Date(Number(end) * 1000).toISOString()}`);

const enc = await op.sdk.encrypt({
  values: THRESH.map((value) => ({ type: "euint64" as const, value })),
  contractAddress: season, userAddress: me,
});
const ev = enc.encryptedValues;
const write = async (functionName: string, args: unknown[] = []) =>
  mined(functionName, await op.walletClient.writeContract({ address: season, abi: artifact.abi, functionName, args }));

await write("setup", [[ev[0], ev[1], ev[2]], enc.inputProof]);
const until = Number(end) + 86400;
await mined("setOperator", await op.walletClient.writeContract({ address: CUSDC, abi: tokenAbi, functionName: "setOperator", args: [season, until] }));
await write("fundPool");
if ((await pc.readContract({ address: season, abi: artifact.abi, functionName: "poolFunded" })) !== true) {
  throw new Error("pool not funded");
}
console.log(`\nOK. App: http://localhost:5173/?season=${season}`);
process.exit(0); // the SDK keeps handles open
