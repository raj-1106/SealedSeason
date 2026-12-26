// Settle an ended season from any wallet: finalize everyone, request the reveal, submit it. Same steps as scripts/keeper.ts.
// No browser code here: the chain, wallet and relayer come in as arguments.
import { BaseError, ContractFunctionRevertedError, type Address, type Hex } from "viem";

/** Users per finalize transaction, set by the 20M HCU limit (docs/HCU.md). */
export const FINALIZE_BATCH = 6;
/** The reveal closes this long after the end. */
export const RESCUE_DELAY = 7n * 86400n;

export const txLeft = (pending: number, requested: boolean) => (requested ? 1 : Math.ceil(pending / FINALIZE_BATCH) + 2);

export type SettleIo = {
  read: (functionName: string, args?: unknown[]) => Promise<unknown>;
  /** Resolves once the transaction is mined and succeeded. */
  send: (functionName: "finalize" | "requestReveal" | "submitReveal", args?: unknown[]) => Promise<Hex>;
  chainTime: () => Promise<bigint>;
  publicDecrypt: (handles: Hex[]) => Promise<{ abiEncodedClearValues: Hex; decryptionProof: Hex }>;
  note: (text: string, tx?: string) => void;
  sleep?: (ms: number) => Promise<unknown>;
};

/** Up to 5 tries, 5 s apart, while `again` accepts the error. */
async function retry<T>(io: SettleIo, f: () => Promise<T>, waiting: string, again: (e: unknown) => boolean = () => true) {
  const sleep = io.sleep ?? ((ms: number) => new Promise((r) => setTimeout(r, ms)));
  for (let attempt = 1; ; attempt++) {
    try {
      return await f();
    } catch (e) {
      if (attempt === 5 || !again(e)) throw e;
      io.note(`${waiting} Retrying in 5 s (attempt ${attempt + 1} of 5).`);
      await sleep(5000);
    }
  }
}

function errorName(e: unknown) {
  const r = e instanceof BaseError ? e.walk((x) => x instanceof ContractFunctionRevertedError) : undefined;
  return r instanceof ContractFunctionRevertedError ? r.data?.errorName : undefined;
}

/** A one-time step. If another wallet got there first, carry on. */
async function once(io: SettleIo, fn: "requestReveal" | "submitReveal", flag: string, already: string, args?: unknown[]) {
  // The RPC can still answer from before our previous transaction.
  const behind = fn === "requestReveal" ? "NotAllFinalized" : "NotRequested";
  try {
    const tx = await retry(io, () => io.send(fn, args), "The RPC has not caught up yet.", (e) => errorName(e) === behind);
    io.note(fn === "requestReveal" ? "Reveal requested" : "Reveal submitted", tx);
  } catch (e) {
    if (errorName(e) !== already && !(await io.read(flag))) throw e;
    io.note(`${fn} was already done by another wallet. Continuing.`);
  }
}

/** The relayer and the RPC can lag right after requestReveal, so each try reads the handles again. */
const publicDecrypt = (io: SettleIo) =>
  retry(io, async () => io.publicDecrypt([...((await io.read("revealHandles")) as readonly Hex[])]), "The public decrypt is not ready.");

/** Safe to run again at any point: every step starts from what the chain says. */
export async function settle(io: SettleIo) {
  // Participants cannot change after the end: read them once. A user leaves `pending` when seen finalized
  // on chain (ours or another wallet's) or in a batch we saw mined, so a lagging RPC cannot bring one back.
  let pending: Address[] | undefined;
  let count = 0;
  let requested = false;
  let announced = false;
  for (;;) {
    const [revealed, onChainRequested, funded, end, now] = await Promise.all([
      io.read("revealed"), io.read("revealRequested"), io.read("fundingConfirmed"), io.read("end") as Promise<bigint>, io.chainTime(),
    ]);
    if (revealed) return io.note("Season revealed. Participants can claim.");
    if (now >= end + RESCUE_DELAY) throw new Error("the reveal closed 7 days after the end");
    if (!funded) throw new Error("pool funding was never confirmed, so there is nothing to settle");
    requested ||= onChainRequested as boolean;

    if (!requested) {
      if (!pending) {
        count = Number(await io.read("participantCount"));
        pending = (await Promise.all(Array.from({ length: count }, (_, i) => io.read("participants", [BigInt(i)])))) as Address[];
      }
      const finalized = await Promise.all(pending.map((u) => io.read("finalized", [u])));
      pending = pending.filter((_, i) => !finalized[i]);
    }
    if (!announced) {
      announced = true;
      io.note(`Transactions left: ${txLeft(pending?.length ?? 0, requested)}. Your wallet asks for each.`);
    }

    if (!requested) {
      if (pending!.length) {
        const batch = pending!.slice(0, FINALIZE_BATCH);
        const tx = await io.send("finalize", [batch]);
        pending = pending!.slice(batch.length);
        io.note(`Finalized ${count - pending.length} of ${count}`, tx);
      } else {
        await once(io, "requestReveal", "revealRequested", "AlreadyRequested");
        requested = true;
      }
      continue;
    }

    // The KMS signed these bytes: pass them through unchanged.
    const pub = await publicDecrypt(io);
    if (await io.read("revealed")) continue;
    await once(io, "submitReveal", "revealed", "AlreadyRevealed", [pub.abiEncodedClearValues, pub.decryptionProof]);
    return io.note("Season revealed. Participants can claim.");
  }
}
