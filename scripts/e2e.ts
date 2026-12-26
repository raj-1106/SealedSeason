// Dec 28 kill-switch loop for SealedSeason on BSC testnet (chain 97). SENDS REAL TRANSACTIONS.
// Usage: npx tsx scripts/e2e.ts --yes
// Env (names only): BSC_TESTNET_RPC_URL, OPERATOR_PRIVATE_KEY, USER_A_PRIVATE_KEY, USER_B_PRIVATE_KEY,
//                   CUSDC_MOCK, USDC_MOCK
// Writes logs/e2e-<timestamp>.json. Exit code is non-zero if any check FAILs.
//
// Season parameters and why:
//   epochLen 150s x 6 epochs, pool 50 cUSDC, maxParticipants 100. Weights are drawn on chain: wF in [256, 768),
//   wL in [384, 1408). Points are wF * (min(accF, maxAcc) >> 10) + wL * (min(accL, maxAcc) >> 10), with acc in cUSDC
//   base units x seconds.
//   A deposits 300 at epoch 0 asking to lock 50 (mostly flexible). B deposits 200 at epoch 2 asking to lock 180, then
//   20 asking to lock 50, so only the 20 received is locked (mostly locked: 20 flexible, 200 locked). B then tries to
//   deposit 1 base unit more than its wallet holds: the token moves 0, so nothing may be locked either.
//   After the tier refresh A withdraws 100 and B asks for 1000, which may only take B's 20 flexible.
//   maxAcc = 1.3e11: A's final flexible acc is above it (at least 150 cUSDC for 900s, plus 100 more until the withdraw), so the min()
//   is exercised. Every other part stays below it (B's locked is at most 200 cUSDC x 600s = 1.2e11).
//   t = [2e10, 5e10, 8e10], refresh at epoch 3 (about 450s in). A has accF ~ 1.1e11 and accL ~ 2.3e10, so P is
//   about 3.7e10 to 1.1e11 and the tier is 1, 2 or 3 depending on the weights. B has accL ~ 3e10 to 4e10 (150 to 200s), so P is
//   about 1.2e10 to 5.8e10 and the tier is 0, 1 or (at a high wL) 2. Tiers depend on weights the operator cannot see, which is the point.
//   Contract bound: 100 * (767 + 1407) * (1.3e11 >> 10) ~ 2.8e13 << 2^64, so the constructor accepts it.
import { generatePrivateKey } from "viem/accounts";
import {
  createPublicClient, decodeAbiParameters, getContractAddress, http, parseAbi,
  zeroHash, type Abi, type Address, type Hex,
} from "viem";
import { NotEntitledError } from "@zama-fhe/sdk";
import { readFileSync, mkdirSync, writeFileSync } from "node:fs";

// Guard 1 (before any env read or client creation): explicit consent.
if (!process.argv.includes("--yes")) {
  console.error(
    "Refusing to run: this script sends ~20-30 real transactions on BSC testnet (chain 97) and takes about 25 minutes (estimate, not yet run).\n" +
      "Re-run with --yes to proceed.",
  );
  process.exit(2);
}
// ./lib/sdk.ts loads .env at import time, so it is imported only after the guard above.
const { makeSdk, need } = await import("./lib/sdk.ts");

const U = 1_000_000n; // 1 cUSDC (6 decimals)
const EPOCH_LEN = 150n;
const NUM_EPOCHS = 6n;
const START_LEAD = 360n; // seconds from "now" to season start: covers deploy, encrypt, setup, fundPool
const POOL = 50n * U;
const DEP_A = 300n * U;
const LOCK_A = 50n * U;
const DEP_B = 200n * U;
const LOCK_B = 180n * U;
const TOP_B = 20n * U;
const TOP_LOCK_B = 50n * U; // more than TOP_B, so only TOP_B is locked
const WITHDRAW_A = 100n * U; // below A's flexible part
const WITHDRAW_B = 1000n * U; // above everything B holds
const MAX_ACC = 130_000_000_000n;
const THRESH = [20_000_000_000n, 50_000_000_000n, 80_000_000_000n] as const;
const MAX_PARTICIPANTS = 100;
const NEED = { operator: POOL, A: DEP_A, B: DEP_B + TOP_B } as const; // minimum cUSDC per signer

const min = (a: bigint, b: bigint) => (a < b ? a : b);
// Same order as the contract: cap, then shift, then multiply.
const points = ([wF, wL]: readonly [bigint, bigint], accF: bigint, accL: bigint, maxAcc: bigint) =>
  wF * (min(accF, maxAcc) >> 10n) + wL * (min(accL, maxAcc) >> 10n);

const tokenAbi = parseAbi([
  "function setOperator(address operator, uint48 until)",
  "function confidentialBalanceOf(address) view returns (bytes32)",
]);
const usdcAbi = parseAbi(["function mint(address to, uint256 amount)"]);

type CheckResult = { name: string; ok: boolean; detail?: string };
const log: {
  startedAt: string; season?: Address; txs: Record<string, string>; values: Record<string, unknown>;
  checks: CheckResult[]; fatal?: string;
} = { startedAt: new Date().toISOString(), txs: {}, values: {}, checks: [] };

const check = (name: string, ok: boolean, detail?: string) => {
  console.log(`${ok ? "PASS" : "FAIL"}  ${name}${detail ? "  (" + detail + ")" : ""}`);
  log.checks.push({ name, ok, detail });
  if (!ok) process.exitCode = 1;
};
const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));
const errLine = (e: unknown) => (e instanceof Error ? e.message : String(e)).split("\n")[0];
/** Run one step; a thrown error is recorded as FAIL and the script continues. */
async function step(name: string, fn: () => Promise<void>) {
  console.log(`\n== ${name}`);
  try { await fn(); } catch (e) { check(`${name} (threw)`, false, errLine(e)); }
}

async function main() {
  const rpc = need("BSC_TESTNET_RPC_URL");
  const CUSDC = need("CUSDC_MOCK") as Address;
  const USDC = need("USDC_MOCK") as Address;

  // Guard 2: the RPC must be chain 97. Read-only call.
  const chainId = await createPublicClient({ transport: http(rpc) }).getChainId();
  if (chainId !== 97) {
    console.error(`Refusing to run: RPC chainId is ${chainId}, expected 97.`);
    process.exitCode = 2;
    return;
  }

  const op = makeSdk(need("OPERATOR_PRIVATE_KEY") as Hex, rpc);
  const A = makeSdk(need("USER_A_PRIVATE_KEY") as Hex, rpc);
  const B = makeSdk(need("USER_B_PRIVATE_KEY") as Hex, rpc);
  const stranger = makeSdk(generatePrivateKey(), rpc); // no funds needed: decrypt is signature-only
  const pc = op.publicClient;
  const addr = { operator: op.account.address, A: A.account.address, B: B.account.address };
  log.values.addresses = { ...addr, stranger: stranger.account.address, token: CUSDC };

  console.log("Plan (chain 97):");
  console.log(` operator ${addr.operator}\n user A  ${addr.A}\n user B  ${addr.B}\n token    ${CUSDC}`);
  console.log(` season: ${NUM_EPOCHS} epochs x ${EPOCH_LEN}s, pool ${POOL / U} cUSDC`);
  console.log(` A deposits ${DEP_A / U} (lock ${LOCK_A / U}), B deposits ${DEP_B / U} (lock ${LOCK_B / U}) + ${TOP_B / U} (lock ${TOP_LOCK_B / U})`);
  console.log(" txs: top up cUSDC if needed, setOperator x3, deploy, setup, fundPool, deposit x4, refreshTier x2,");
  console.log("      withdraw x2, finalize, requestReveal, submitReveal, claim x2. Takes about 25 minutes (estimate, not yet run).");

  const artifact = JSON.parse(readFileSync("out/SealedSeason.sol/SealedSeason.json", "utf8")) as {
    abi: Abi; bytecode: { object: Hex };
  };
  const abi = artifact.abi;

  const send = async (label: string, who: typeof op, p: Promise<Hex>) => {
    const hash = await p;
    log.txs[label] = hash;
    console.log(`${label} tx:`, hash);
    const rc = await who.publicClient.waitForTransactionReceipt({ hash });
    check(`${label} succeeded`, rc.status === "success");
    return rc;
  };
  const read = <T>(functionName: string, args: unknown[] = [], address = season) =>
    pc.readContract({ address: address!, abi, functionName, args }) as Promise<T>;
  const write = (who: typeof op, label: string, functionName: string, args: unknown[] = []) =>
    send(label, who, who.walletClient.writeContract({ address: season!, abi, functionName, args }));
  const dec = async (who: typeof op, handle: Hex, contract: Address) => {
    // A new permit starts at the current second; the relayer can reject it as requestValidity, so retry shortly after.
    for (let attempt = 1; ; attempt++) {
      try {
        const r = await who.sdk.decryption.decryptValues([{ encryptedValue: handle, contractAddress: contract }]);
        return BigInt(r[handle] as bigint);
      } catch (e) {
        if (attempt === 4 || !/requestValidity/.test(errLine(e))) throw e;
        console.log(`decrypt rejected (requestValidity), retry ${attempt}`);
        await sleep(5000);
      }
    }
  };
  const refused = async (name: string, who: typeof op, handle: Hex) => {
    if (handle === zeroHash) { check(`${name} is refused`, false, "handle is uninitialized, test is vacuous"); return; }
    try {
      const v = await dec(who, handle, season!);
      check(`${name} is refused`, false, `decrypt SUCCEEDED with ${v}`);
    } catch (e) {
      const msg = errLine(e);
      const acl = e instanceof NotEntitledError || /entitled|ACL/i.test(msg);
      check(`${name} is refused`, acl, acl ? msg : `threw, but not an ACL refusal: ${msg}`);
    }
  };
  const waitUntil = async (ts: bigint) => {
    for (;;) {
      const t = (await pc.getBlock()).timestamp;
      if (t >= ts) return;
      await sleep(Number(ts - t > 20n ? 5000n : 2000n));
    }
  };
  const cBal = async (who: typeof op) => {
    const h = (await pc.readContract({ address: CUSDC, abi: tokenAbi, functionName: "confidentialBalanceOf", args: [who.account.address] })) as Hex;
    return h === zeroHash ? 0n : dec(who, h, CUSDC);
  };

  let season: Address | undefined;
  let start = 0n;
  const end0 = () => start + EPOCH_LEN * NUM_EPOCHS;

  // ---- 0. preconditions
  await step("0 preconditions: cUSDC balances", async () => {
    for (const [name, who] of [["operator", op], ["A", A], ["B", B]] as const) {
      const have = await cBal(who);
      const want = NEED[name];
      log.values[`cUSDC_before_topup_${name}`] = have;
      if (have >= want) { console.log(`${name} has ${have} >= ${want}`); continue; }
      const delta = want - have;
      await send(`0 mint USDC ${name}`, who, who.walletClient.writeContract({
        address: USDC, abi: usdcAbi, functionName: "mint", args: [who.account.address, delta],
      }));
      const res = await who.sdk.createWrappedToken(CUSDC).shield(delta);
      log.txs[`0 shield ${name}`] = res.txHash;
      console.log(`0 shield ${name} tx:`, res.txHash);
      check(`0 shield ${name} succeeded`, res.receipt.status === "success");
      check(`0 ${name} cUSDC >= ${want}`, (await cBal(who)) >= want);
    }
  });

  // Without cUSDC a deposit silently moves 0, so do not spend gas on a season that cannot pass.
  if (log.checks.some((c) => !c.ok)) throw new Error("preconditions failed");

  await step("0 probe setOperator on cUSDC", async () => {
    const until = Number((await pc.getBlock()).timestamp) + 86400;
    try {
      await pc.simulateContract({
        address: CUSDC, abi: tokenAbi, functionName: "setOperator", args: [addr.A, until], account: addr.operator,
      });
      check("0 CUSDC_MOCK.setOperator(address,uint48) exists", true);
    } catch (e) {
      check("0 CUSDC_MOCK.setOperator(address,uint48) exists", false, errLine(e));
      throw new Error("token has no usable setOperator; cannot continue");
    }
  });

  // ---- 1. deploy + setup (season address is predicted from the operator nonce so setOperator can go first)
  await step("1 setOperator, deploy, setup", async () => {
    const n = BigInt(await pc.getTransactionCount({ address: addr.operator, blockTag: "pending" }));
    const predicted = getContractAddress({ from: addr.operator, nonce: n + 1n });
    const until = Number((await pc.getBlock()).timestamp) + 7 * 86400;
    const opTx = op.walletClient.writeContract({
      address: CUSDC, abi: tokenAbi, functionName: "setOperator", args: [predicted, until], nonce: Number(n),
    });
    await send("0 setOperator operator", op, opTx);
    for (const [n2, who] of [["A", A], ["B", B]] as const) {
      await send(`0 setOperator ${n2}`, who, who.walletClient.writeContract({
        address: CUSDC, abi: tokenAbi, functionName: "setOperator", args: [predicted, until],
      }));
    }

    const now = (await pc.getBlock()).timestamp;
    start = now + START_LEAD;
    const deployTx = await op.walletClient.deployContract({
      abi, bytecode: artifact.bytecode.object, nonce: Number(n) + 1,
      args: [CUSDC, start, end0(), EPOCH_LEN, POOL, MAX_ACC, MAX_PARTICIPANTS],
    });
    log.txs["1 deploy"] = deployTx;
    console.log("1 deploy tx:", deployTx);
    const rc = await pc.waitForTransactionReceipt({ hash: deployTx });
    check("1 deploy succeeded", rc.status === "success");
    check("1 deployed address == predicted", rc.contractAddress?.toLowerCase() === predicted.toLowerCase());
    season = rc.contractAddress as Address;
    log.season = season;
    log.values.start = start;
    log.values.end = end0();
    console.log("season:", season, "start:", start, "end:", end0());

    const enc = await op.sdk.encrypt({
      values: THRESH.map((value) => ({ type: "euint64" as const, value })),
      contractAddress: season, userAddress: addr.operator,
    });
    const ev = enc.encryptedValues;
    await write(op, "1 setup", "setup", [[ev[0], ev[1], ev[2]], enc.inputProof]);
    check("1 setupDone", (await read<boolean>("setupDone")) === true);
  });

  // ---- 2. fund pool
  await step("2 fundPool", async () => {
    const t = (await pc.getBlock()).timestamp;
    const early = t < start;
    check("2 block time < season start before fundPool", early, `now=${t} start=${start}`);
    if (!early) throw new Error("season already started; raise START_LEAD and rerun");
    await write(op, "2 fundPool", "fundPool");
    check("2 poolFunded", (await read<boolean>("poolFunded")) === true);
  });

  // ---- 3. deposits at different times, with different flexible / locked splits
  /** Decrypt the caller's own value; an uninitialized handle counts as 0. */
  const own = async (who: typeof op, getter: string) => {
    const h = await read<Hex>(getter, [who.account.address]);
    return h === zeroHash ? 0n : dec(who, h, season!);
  };
  const parts = async (who: typeof op) => ({ flex: await own(who, "flexHandle"), locked: await own(who, "lockedHandle") });
  const deposit = async (label: string, who: typeof op, amount: bigint, lockRequest: bigint) => {
    const walletBefore = await cBal(who);
    const before = await parts(who);
    const enc = await who.sdk.encrypt({
      values: [{ type: "euint64", value: amount }, { type: "euint64", value: lockRequest }],
      contractAddress: season!, userAddress: who.account.address,
    });
    await write(who, label, "deposit", [enc.encryptedValues[0], enc.encryptedValues[1], enc.inputProof]);
    const received = walletBefore - (await cBal(who));
    const after = await parts(who);
    log.values[label] = { amount, lockRequest, received, ...after };
    const lockedAdd = min(lockRequest, received);
    check(`${label}: token moved ${amount <= walletBefore ? "the amount" : "nothing"}`,
      received === (amount <= walletBefore ? amount : 0n), `received=${received}`);
    check(`${label}: locked rose by min(request, received)`, after.locked - before.locked === lockedAdd,
      `delta=${after.locked - before.locked} expected=${lockedAdd}`);
    check(`${label}: flexible rose by the rest`, after.flex - before.flex === received - lockedAdd,
      `delta=${after.flex - before.flex} expected=${received - lockedAdd}`);
  };
  await step("3 deposit A (epoch 0)", async () => {
    if (!season) throw new Error("no season");
    await waitUntil(start + 3n);
    await deposit("3 deposit A", A, DEP_A, LOCK_A);
    check("3 A is participant", (await read<boolean>("isParticipant", [addr.A])) === true);
  });
  await step("3 deposits B (epoch 2)", async () => {
    if (!season) throw new Error("no season");
    await waitUntil(start + 2n * EPOCH_LEN + 3n);
    await deposit("3 deposit B", B, DEP_B, LOCK_B);
    check("3 B is participant", (await read<boolean>("isParticipant", [addr.B])) === true);
    await deposit("3 top-up B (lock request above amount)", B, TOP_B, TOP_LOCK_B);
    await deposit("3 deposit B above wallet balance", B, (await cBal(B)) + 1n, TOP_LOCK_B);
  });

  // ---- 4. refreshTier, decrypt tier and both accs (before any later touch changes them)
  const atRefresh: Partial<Record<"A" | "B", { tier: bigint; accF: bigint; accL: bigint }>> = {};
  await step("4 refreshTier A and B (epoch 3)", async () => {
    if (!season) throw new Error("no season");
    await waitUntil(start + 3n * EPOCH_LEN + 3n);
    for (const [name, who] of [["A", A], ["B", B]] as const) {
      await write(who, `4 refreshTier ${name}`, "refreshTier");
      const tier = await own(who, "tierHandle");
      const accF = await own(who, "accFHandle");
      const accL = await own(who, "accLHandle");
      atRefresh[name] = { tier, accF, accL };
      console.log(`${name} tier:`, tier, "accF:", accF, "accL:", accL);
      check(`4 ${name} tier in 0..3`, tier >= 0n && tier <= 3n, `tier=${tier}`);
    }
    log.values.atRefresh = atRefresh;
  });

  // ---- 5. withdraws take from the flexible part only
  const withdraw = async (name: "A" | "B", who: typeof op, request: bigint) => {
    const walletBefore = await cBal(who);
    const before = await parts(who);
    const enc = await who.sdk.encrypt({
      values: [{ type: "euint64", value: request }], contractAddress: season!, userAddress: who.account.address,
    });
    await write(who, `5 withdraw ${name}`, "withdraw", [enc.encryptedValues[0], enc.inputProof]);
    const got = (await cBal(who)) - walletBefore;
    const after = await parts(who);
    log.values[`withdraw${name}`] = { request, got, ...after };
    const expect = min(request, before.flex);
    check(`5 ${name} received min(request, flexible)`, got === expect, `got=${got} expected=${expect}`);
    check(`5 ${name} flexible reduced by the same`, after.flex === before.flex - expect, `flex=${after.flex}`);
    check(`5 ${name} locked part untouched`, after.locked === before.locked, `locked=${after.locked} was ${before.locked}`);
  };
  await step("5 withdraw A (partial) and B (over-request)", async () => {
    if (!season) throw new Error("no season");
    await withdraw("A", A, WITHDRAW_A);
    await withdraw("B", B, WITHDRAW_B);
  });

  // refused decrypts (before reveal, so weights are still private)
  await step("5 refused decrypts", async () => {
    if (!season) throw new Error("no season");
    const tierH = await read<Hex>("tierHandle", [addr.A]);
    await refused("5 stranger decrypting A's tier", stranger, tierH);
    await refused("5 stranger decrypting A's locked part", stranger, await read<Hex>("lockedHandle", [addr.A]));
    await refused("5 operator decrypting weightHandle(0)", op, await read<Hex>("weightHandle", [0n]));
    await refused("5 operator decrypting weightHandle(1)", op, await read<Hex>("weightHandle", [1n]));
  });

  // ---- 6. finalize
  const accFinal = { A: { accF: 0n, accL: 0n }, B: { accF: 0n, accL: 0n } };
  await step("6 finalize", async () => {
    if (!season) throw new Error("no season");
    await waitUntil(end0() + 3n);
    await write(op, "6 finalize", "finalize", [[addr.A, addr.B]]);
    check("6 finalizedCount == 2", BigInt(await read<bigint>("finalizedCount")) === 2n);
    for (const [name, who] of [["A", A], ["B", B]] as const) {
      accFinal[name] = { accF: await own(who, "accFHandle"), accL: await own(who, "accLHandle") };
    }
    log.values.accFinal = accFinal;
    // P is allowThis only; the handle is initialized only after finalize, so test refusal here.
    const pA = await read<Hex>("pointsHandle", [addr.A]);
    await refused("5 stranger decrypting A's points", stranger, pA);
    await refused("5 A decrypting own pointsHandle", A, pA);
  });

  // ---- 7. requestReveal
  await step("7 requestReveal", async () => {
    if (!season) throw new Error("no season");
    await write(op, "7 requestReveal", "requestReveal");
    check("7 revealRequested", (await read<boolean>("revealRequested")) === true);
  });

  // ---- 8. public decrypt, 9. submitReveal
  let clear: bigint[] = [];
  await step("8 decryptPublicValues, 9 submitReveal", async () => {
    if (!season) throw new Error("no season");
    const handles = await read<Hex[]>("revealHandles");
    check("8 revealHandles has 7 entries", handles.length === 7);
    const pub = await op.sdk.decryption.decryptPublicValues([...handles]);
    clear = handles.map((h) => BigInt(pub.clearValues[h] as bigint));
    check("8 got 7 cleartexts and a proof", clear.length === 7 && pub.decryptionProof.length > 2);
    const cleartexts = pub.abiEncodedClearValues;
    const decoded = decodeAbiParameters(Array.from({ length: 7 }, () => ({ type: "uint256" as const })), cleartexts);
    const sameOrder = decoded.length === 7 && decoded.every((v, i) => v === clear[i]);
    // Never re-encode: the KMS signed these exact bytes, so checkSignatures would revert on any other encoding.
    check("8 abiEncodedClearValues order matches revealHandles order", sameOrder, sameOrder ? undefined : "SDK order differs from handle order");
    log.values.revealClear = clear;
    await write(op, "9 submitReveal", "submitReveal", [cleartexts, pub.decryptionProof]);
    check("9 revealed", (await read<boolean>("revealed")) === true);
  });

  // ---- 10. claims
  const held = { A: { flex: 0n, locked: 0n }, B: { flex: 0n, locked: 0n } };
  const balBefore = { A: 0n, B: 0n };
  const reward = { A: 0n, B: 0n };
  const balAfter = { A: 0n, B: 0n };
  await step("10 claim A and B", async () => {
    if (!season) throw new Error("no season");
    held.A = await parts(A);
    held.B = await parts(B);
    balBefore.A = await cBal(A);
    balBefore.B = await cBal(B);
    await write(A, "10 claim A", "claim");
    await write(B, "10 claim B", "claim");
    reward.A = await own(A, "rewardHandle");
    reward.B = await own(B, "rewardHandle");
    balAfter.A = await cBal(A);
    balAfter.B = await cBal(B);
    Object.assign(log.values, { held, balBefore, balAfter, reward });
  });

  // ---- assertions
  await step("assertions", async () => {
    if (clear.length !== 7) throw new Error("no reveal data");
    const [wF, wL, t1, t2, t3, total, funded] = clear as [bigint, bigint, bigint, bigint, bigint, bigint, bigint];
    const w = [wF, wL] as const;
    const t = [t1, t2, t3];

    check("wF in [256, 768), wL in [384, 1408)", wF >= 256n && wF < 768n && wL >= 384n && wL < 1408n, `w=${w}`);
    check("revealed thresholds match setup", t.every((x, i) => x === THRESH[i]));
    check("revealed funded == pool", funded === POOL);
    check("rewardsEnabled == true", (await read<boolean>("rewardsEnabled")) === true);
    const onchainW = await Promise.all([0n, 1n].map((i) => read<bigint>("revealedWeights", [i])));
    check("revealedWeights() getters match decrypted weights", onchainW.every((x, i) => BigInt(x) === w[i]));
    const onchainT = await Promise.all([0n, 1n, 2n].map((i) => read<bigint>("revealedThresholds", [i])));
    check("revealedThresholds() getters match decrypted thresholds", onchainT.every((x, i) => BigInt(x) === t[i]));

    for (const name of ["A", "B"] as const) {
      const r = atRefresh[name];
      if (!r) { check(`${name}'s tier == local recompute`, false, "tier or acc was not decrypted"); continue; }
      const P = points(w, r.accF, r.accL, MAX_ACC);
      const expect = BigInt(t.filter((tj) => P >= tj).length);
      check(`${name}'s tier == local recompute`, r.tier === expect, `P=${P} tier=${r.tier} expected=${expect}`);
    }

    check("A's flexible acc is above maxAcc (cap exercised)", accFinal.A.accF > MAX_ACC, `accF=${accFinal.A.accF}`);
    const pA = points(w, accFinal.A.accF, accFinal.A.accL, MAX_ACC);
    const pB = points(w, accFinal.B.accF, accFinal.B.accL, MAX_ACC);
    check("total == P_A + P_B", total === pA + pB, `total=${total} sum=${pA + pB}`);
    const expA = (pA * POOL) / total;
    const expB = (pB * POOL) / total;
    Object.assign(log.values, { pA, pB, expA, expB });
    check("reward A == floor(P_A*pool/total)", reward.A === expA, `${reward.A} vs ${expA}`);
    check("reward B == floor(P_B*pool/total)", reward.B === expB, `${reward.B} vs ${expB}`);
    check("rewardA + rewardB <= pool", reward.A + reward.B <= POOL, `${reward.A + reward.B} <= ${POOL}`);
    check("A still held both parts at claim", held.A.flex === DEP_A - LOCK_A - WITHDRAW_A && held.A.locked === LOCK_A,
      `flex=${held.A.flex} locked=${held.A.locked}`);
    check("B still held its locked part only", held.B.flex === 0n && held.B.locked === LOCK_B + TOP_B,
      `flex=${held.B.flex} locked=${held.B.locked}`);
    for (const name of ["A", "B"] as const) {
      const delta = balAfter[name] - balBefore[name];
      const expect = reward[name] + held[name].flex + held[name].locked;
      check(`${name} balance rose by reward + flexible + locked`, delta === expect, `delta=${delta} expected=${expect}`);
    }
  });
}

try {
  await main();
} catch (e) {
  log.fatal = errLine(e);
  console.error("FATAL:", log.fatal);
  process.exitCode = 1;
} finally {
  mkdirSync("logs", { recursive: true });
  const file = `logs/e2e-${log.startedAt.replace(/[:.]/g, "-")}.json`;
  writeFileSync(file, JSON.stringify(log, (_k, v) => (typeof v === "bigint" ? v.toString() : v), 2));
  const failed = log.checks.filter((c) => !c.ok).length;
  console.log(`\n${log.checks.length - failed} PASS, ${failed} FAIL. Log: ${file}`);
  process.exit(process.exitCode ?? 0); // the SDK keeps handles open, so Node would not exit on its own
}
