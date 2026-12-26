import { useCallback, useEffect, useState, type ReactNode } from "react";
import { BaseError, ContractFunctionRevertedError, ContractFunctionZeroDataError, formatUnits, parseUnits, zeroHash, type Address, type ContractFunctionName, type Hex } from "viem";
import { CUSDC, EXPLORER, SEASON, USDC, publicClient, seasonAbi, tokenAbi, usdcAbi, type Session } from "./chain.ts";

export const short = (a: string) => `${a.slice(0, 6)}…${a.slice(-4)}`;
export const addrLink = (a: Address) => (
  <a className="mono" href={`${EXPLORER}/address/${a}`} target="_blank" rel="noreferrer">{short(a)}</a>
);
export const fmt = (v: bigint) => formatUnits(v, 6);
/** 6-decimal token amount from user input, or undefined unless it is a positive number (or zero, if allowed) that fits uint64. */
export function parseAmount(s: string, allowZero = false): bigint | undefined {
  if (!/^\d+(\.\d{0,6})?$/.test(s.trim())) return undefined;
  const v = parseUnits(s.trim(), 6);
  return (v > 0n || allowZero) && v < 2n ** 64n ? v : undefined;
}
export const date = (t: bigint) => new Date(Number(t) * 1000).toLocaleString();
export function duration(sec: bigint) {
  const s = sec > 0n ? Number(sec) : 0;
  const d = Math.floor(s / 86400), h = Math.floor(s / 3600) % 24, m = Math.floor(s / 60) % 60;
  return `${d ? `${d}d ` : ""}${d || h ? `${h}h ` : ""}${m}m ${s % 60}s`;
}

/** `wait` is a hint shown beside the button while it is busy (for slow steps such as relayer decryption). */
export function Btn(p: { onClick: () => void; busy?: boolean; disabled?: boolean; kind?: "primary" | "danger"; wait?: string; children: ReactNode }) {
  return (
    <>
      <button type="button" className={`btn ${p.kind ?? ""}`} onClick={p.onClick} disabled={p.disabled || p.busy} aria-busy={p.busy}>
        {p.busy && <span className="spin" aria-hidden />}
        {p.children}
      </button>
      {p.busy && p.wait && <span className="wait" role="status">{p.wait}</span>}
    </>
  );
}

export function PageHeader({ title, who, children }: { title: string; who: string; children: ReactNode }) {
  return (
    <header className="page-head">
      <h1>{title}</h1>
      <p className="lede">{children}</p>
      <p className="who"><span className="who-label">Who uses this page</span> {who}</p>
    </header>
  );
}

export function Field(p: { label: string; value: string; onChange: (v: string) => void }) {
  return (
    <label className="field">
      {p.label}
      <input inputMode="decimal" value={p.value} onChange={(e) => p.onChange(e.target.value)} />
    </label>
  );
}

function errText(e: unknown) {
  if (e instanceof BaseError) {
    const r = e.walk((x) => x instanceof ContractFunctionRevertedError);
    if (r instanceof ContractFunctionRevertedError && r.data?.errorName) return `contract refused: ${r.data.errorName}`;
    return e.shortMessage.split("\n")[0]!;
  }
  return (e as Error).message.split("\n")[0]!;
}

/** One busy flag per action name, plus a shared activity feed (tx hashes become explorer links). */
export function useActions() {
  const [busy, setBusy] = useState<Record<string, boolean>>({});
  const [feed, setFeed] = useState<{ text: string; err?: boolean; tx?: string }[]>([]);
  const note = useCallback((text: string, tx?: string, err?: boolean) => setFeed((f) => [{ text, tx, err }, ...f].slice(0, 8)), []);
  const run = useCallback(
    (name: string, f: () => Promise<unknown>) => async () => {
      setBusy((b) => ({ ...b, [name]: true }));
      try { await f(); } catch (e) { note(`${name} failed: ${errText(e)}`, undefined, true); }
      setBusy((b) => ({ ...b, [name]: false }));
    },
    [note],
  );
  const onRetry = useCallback((n: number) => note(`The relayer rejected the permit time. Retrying in 5 s (attempt ${n} of 4).`), [note]);
  return { busy, feed, note, run, onRetry };
}

export function Activity({ feed }: { feed: { text: string; err?: boolean; tx?: string }[] }) {
  return (
    <div aria-live="polite">
      {feed.length > 0 && (
        <section className="tape">
          <h2>Activity log</h2>
          <ul className="tape-list">
            {feed.map((f, i) => (
              <li key={i} className={f.err ? "err" : ""} role={f.err ? "alert" : undefined}>
                {f.text} {f.tx && <a href={`${EXPLORER}/tx/${f.tx}`} target="_blank" rel="noreferrer">view tx</a>}
              </li>
            ))}
          </ul>
        </section>
      )}
    </div>
  );
}

/** Reads `load` now and every 30 s. `reload` re-reads after a transaction. */
function usePoll<T>(load: () => Promise<T>) {
  const [data, setData] = useState<T>();
  const [error, setError] = useState<string>();
  const reload = useCallback(
    () => load().then((d) => { setData(d); setError(undefined); }, (e) => setError(errText(e))),
    [load],
  );
  useEffect(() => {
    void reload();
    const t = setInterval(reload, 30_000);
    return () => clearInterval(t);
  }, [reload]);
  return { data, error, reload };
}

export const NOT_V2 = "This address is not a Sealed Season v2 contract: it does not answer maxAcc(). It may be a season of the earlier version or another contract. Check the address.";

/** The chain answered, and the answer was a revert or nothing. A network or RPC failure is neither. */
const noSuchFunction = (e: unknown) =>
  e instanceof BaseError && !!e.walk((x) => x instanceof ContractFunctionZeroDataError || (x as { code?: unknown }).code === 3);

async function loadSeason() {
  const c = { address: SEASON!, abi: seasonAbi } as const;
  type Fn = ContractFunctionName<typeof seasonAbi, "view">;
  const get = (functionName: Fn, args?: unknown[]) => publicClient.readContract({ ...c, functionName, args } as never) as Promise<unknown>;
  const num = async (f: Fn, i?: number) => BigInt((await get(f, i === undefined ? undefined : [BigInt(i)])) as bigint | number);
  const bool = async (f: Fn) => (await get(f)) as boolean;
  const list = (f: Fn, n: number) => Promise.all(Array.from({ length: n }, (_, i) => num(f, i)));
  // Asked first and alone: only a v2 season has it.
  const maxAcc = await num("maxAcc").catch((e) => { throw noSuchFunction(e) ? new Error(NOT_V2) : e; });
  const [token, operator, start, end, epochLen, numEpochs, pool, maxParticipants] = await Promise.all([
    get("token") as Promise<Address>, get("operator") as Promise<Address>, num("start"), num("end"), num("epochLen"), num("numEpochs"),
    num("pool"), num("maxParticipants"),
  ]);
  if (token.toLowerCase() !== CUSDC.toLowerCase()) throw new Error("This season uses another token. The app supports only the cUSDC mock.");
  const [setupDone, poolFunded, revealRequested, revealed, rewardsEnabled, participantCount, finalizedCount, block] = await Promise.all([
    bool("setupDone"), bool("poolFunded"), bool("revealRequested"), bool("revealed"), bool("rewardsEnabled"),
    num("participantCount"), num("finalizedCount"), publicClient.getBlock(),
  ]);
  const result = revealed
    ? await Promise.all([list("revealedWeights", 2), list("revealedThresholds", 3), num("totalClear"), num("fundedClear")])
      .then(([weights, thresholds, total, funded]) => ({ weights, thresholds, total, funded }))
    : undefined;
  return {
    operator, start, end, epochLen, numEpochs, pool, maxAcc, maxParticipants,
    setupDone, poolFunded, revealRequested, revealed, rewardsEnabled, participantCount, finalizedCount, result,
    /** chain time minus this computer's clock, in seconds */
    skew: block.timestamp - BigInt(Math.floor(Date.now() / 1000)),
  };
}
export type Season = Awaited<ReturnType<typeof loadSeason>>;
export const useSeason = () => usePoll(loadSeason);

/** Chain time in seconds, ticking. */
export function useNow(skew: bigint) {
  const [t, setT] = useState(Date.now);
  useEffect(() => {
    const i = setInterval(() => setT(Date.now()), 1000);
    return () => clearInterval(i);
  }, []);
  return BigInt(Math.floor(t / 1000)) + skew;
}

/** Public facts about the connected account. */
export function useMe(s: Session | undefined) {
  const load = useCallback(async () => {
    if (!s) return undefined;
    const c = { address: SEASON!, abi: seasonAbi, args: [s.account] } as const;
    const [isParticipant, claimed, lastRefreshEpoch, isOperator, usdc] = await Promise.all([
      publicClient.readContract({ ...c, functionName: "isParticipant" }),
      publicClient.readContract({ ...c, functionName: "claimed" }),
      publicClient.readContract({ ...c, functionName: "lastRefreshEpoch" }),
      publicClient.readContract({ address: CUSDC, abi: tokenAbi, functionName: "isOperator", args: [s.account, SEASON!] }),
      publicClient.readContract({ address: USDC, abi: usdcAbi, functionName: "balanceOf", args: [s.account] }),
    ]);
    return { isParticipant, claimed, lastRefreshEpoch, isOperator, usdc };
  }, [s]);
  return usePoll(load);
}

/** A per-account handle from the season, or a message saying what is missing. */
export async function myHandle(fn: "flexHandle" | "lockedHandle" | "accFHandle" | "accLHandle" | "tierHandle" | "pointsHandle" | "rewardHandle", user: Address, missing: string): Promise<Hex> {
  const h = await publicClient.readContract({ address: SEASON!, abi: seasonAbi, functionName: fn, args: [user] });
  if (h === zeroHash) throw new Error(missing);
  return h;
}

export function ReadError({ error }: { error?: string }) {
  return error ? <div className="banner bad" role="alert">Could not read the chain: {error}</div> : null;
}

/** The shared wallet step. The session itself lives in App. */
export type Wallet = { s?: Session; connecting: boolean; connectError?: string; onConnect: () => void };
export function ConnectSheet({ w, children }: { w: Wallet; children?: ReactNode }) {
  return (
    <div className="sheet">
      <h2>Wallet</h2>
      <p className="hint">BSC testnet (chain 97). Transactions need a little tBNB for gas.</p>
      <div className="row">
        {w.s
          ? <span>Connected as {addrLink(w.s.account)}</span>
          : <Btn kind="primary" busy={w.connecting} onClick={w.onConnect}>Connect wallet</Btn>}
      </div>
      {w.connectError && <div className="banner bad" role="alert">{w.connectError}</div>}
      {children}
    </div>
  );
}
