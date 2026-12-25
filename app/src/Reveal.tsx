import { useState } from "react";
import { zeroHash, type Address } from "viem";
import { SEASON, decrypt, isRefusal, publicClient, revealLink, seasonAbi, strangerSession, type Session } from "./chain.ts";
import { Btn, ConnectSheet, PageHeader, ReadError, addrLink, fmt, myHandle } from "./ui.tsx";
import type { PageProps } from "./Join.tsx";

const min = (a: bigint, b: bigint) => (a < b ? a : b);

type Attempt = { who: Address; what: string; kind: "refused" | "inconclusive" | "leak"; text: string };
type Check = { acc: bigint; checkins: bigint; held: boolean; reward: bigint; points: bigint; expected: bigint };

export function Reveal({ w, season, me, actions }: PageProps) {
  const { s } = w;
  const { busy, run, onRetry } = actions;
  const [check, setCheck] = useState<Check>();
  const [stranger, setStranger] = useState<Attempt>();
  const [own, setOwn] = useState<Attempt>();
  const r = season.result;
  const d = me.data;

  const ranges = season.base.map((b, i) => [b, b + (1n << season.k[i]!)] as const);

  const attempt = async (who: Session, user: Address, fn: "pointsHandle" | "balanceHandle", what: string): Promise<Attempt> => {
    const handle = await publicClient.readContract({ address: SEASON!, abi: seasonAbi, functionName: fn, args: [user] });
    if (handle === zeroHash) throw new Error("nothing to try: that value does not exist yet");
    try {
      const v = await decrypt(who, handle, SEASON!, onRetry);
      return { who: who.account, what, kind: "leak", text: `decrypted ${v}` };
    } catch (e) {
      return { who: who.account, what, kind: isRefusal(e) ? "refused" : "inconclusive", text: (e as Error).message.split("\n")[0]! };
    }
  };

  const verify = async () => {
    if (!r) return;
    setCheck(undefined);
    const c = { address: SEASON!, abi: seasonAbi, args: [s!.account] } as const;
    const rewardHandle = await myHandle("rewardHandle", s!.account, "nothing to verify: this address used the emergency withdraw, so it has no reward");
    const reward = await decrypt(s!, rewardHandle, SEASON!, onRetry);
    const acc = await decrypt(s!, await myHandle("accHandle", s!.account, "no deposit yet"), SEASON!, onRetry);
    const [checkins, held] = await Promise.all([
      publicClient.readContract({ ...c, functionName: "checkins" }),
      publicClient.readContract({ ...c, functionName: "held" }),
    ]);
    const [w1, w2, w3] = r.weights as [bigint, bigint, bigint];
    const [c1, c2] = r.caps as [bigint, bigint];
    const points = w1 * min(acc, c1) + (acc >= season.minAcc ? w2 * min(c2, checkins) + (held ? w3 : 0n) : 0n);
    const expected = season.rewardsEnabled ? (points * season.pool) / r.total : 0n;
    setCheck({ acc, checkins, held, reward, points, expected });
  };

  return (
    <section className="page">
      <PageHeader title="Reveal and audit" who="Anyone. No wallet is needed to read the public numbers.">
        The weights, caps and thresholds are stored encrypted during the season. The operator set the caps and thresholds, so knows them from the start, but was never given access to the weights.
      </PageHeader>

      {!r ? (
        <div className="sheet">
          <h2>Before the reveal</h2>
          <p className="hint">Each weight was drawn on chain inside a public range.</p>
          <div className="scroll">
            <table className="ledger">
              <thead><tr><th scope="col">Weight</th><th scope="col">Public range</th></tr></thead>
              <tbody>{ranges.map(([lo, hi], i) => (
                <tr key={i}><th scope="row" data-label="Weight">w{i + 1}</th><td data-label="Range">{lo.toString()} up to, not including, {hi.toString()}</td></tr>
              ))}</tbody>
            </table>
          </div>
          <div className="stat">
            <div><span>Finalized</span><b>{String(season.finalizedCount)} of {String(season.participantCount)} participants</b></div>
            <div><span>Reveal requested</span><b>{season.revealRequested ? "yes" : "no"}</b></div>
          </div>
        </div>
      ) : (
        <div className="sheet">
          <h2>Revealed</h2>
          <p className="hint">The contract accepted these values with a proof from Zama's key management service. See <a href={revealLink.href} target="_blank" rel="noreferrer">{revealLink.label}</a>.</p>
          <div className="scroll">
            <table className="ledger">
              <thead><tr><th scope="col">Weight</th><th scope="col">Value</th><th scope="col">Public range</th><th scope="col">Check</th></tr></thead>
              <tbody>{ranges.map(([lo, hi], i) => {
                const v = r.weights[i]!;
                const ok = v >= lo && v < hi;
                return (
                  <tr key={i}>
                    <th scope="row" data-label="Weight">w{i + 1}</th><td data-label="Value">{v.toString()}</td>
                    <td data-label="Range">[{lo.toString()}, {hi.toString()})</td>
                    <td data-label="Check"><span className={`stamp ${ok ? "" : "refused"}`}>{ok ? "pass" : "fail"}</span></td>
                  </tr>
                );
              })}</tbody>
            </table>
          </div>
          <div className="stat">
            <div><span>Cap c1 (balance x seconds)</span><b>{String(r.caps[0])}</b></div>
            <div><span>Cap c2 (check-ins)</span><b>{String(r.caps[1])}</b></div>
            <div><span>Tier thresholds</span><b>{r.thresholds.map(String).join(" / ")}</b></div>
            <div><span>Total points</span><b>{String(r.total)}</b></div>
            <div><span>Pool</span><b>{fmt(season.pool)} cUSDC</b></div>
            <div><span>Funded</span><b>{fmt(r.funded)} cUSDC</b></div>
            <div><span>Funded equals pool</span><b><span className={`stamp ${r.funded === season.pool ? "" : "refused"}`}>{r.funded === season.pool ? "pass" : "fail"}</span></b></div>
            <div><span>Rewards enabled</span><b>{season.rewardsEnabled ? "yes" : "no"}</b></div>
            <div><span>Participants</span><b>{String(season.participantCount)}</b></div>
          </div>
        </div>
      )}

      <ConnectSheet w={w}><ReadError error={me.error} /></ConnectSheet>

      <div className="sheet">
        <h2>Verify my reward</h2>
        <p className="hint">For a participant who has claimed. Decrypts your own balance-time and reward, then recomputes the reward in your browser from the revealed values.</p>
        <Btn kind="primary" disabled={!s || !r || !d?.claimed} busy={busy.verify} wait="Decrypting two values." onClick={run("verify", verify)}>Verify my reward</Btn>
        {!r ? <p className="hint">Available after the reveal.</p> : s && d && !d.claimed && <p className="hint">{d.isParticipant ? "Claim on the My Season page first." : "This wallet is not a participant."}</p>}
        {check && r && (
          <div role="status">
            <p className="mono">
              acc = {String(check.acc)}, check-ins = {String(check.checkins)}, held = {check.held ? "yes" : "no"}, minAcc = {String(season.minAcc)}<br />
              P = w1*min(acc,c1) + (acc &gt;= minAcc ? w2*min(c2,check-ins) + (held ? w3 : 0) : 0)<br />
              P = {String(r.weights[0])}*{String(min(check.acc, r.caps[0]!))}
              {check.acc >= season.minAcc ? ` + ${r.weights[1]}*${min(r.caps[1]!, check.checkins)} + ${check.held ? r.weights[2] : 0n}` : " + 0"} = {String(check.points)}<br />
              {season.rewardsEnabled ? `floor(P * ${season.pool} / ${r.total}) = ${check.expected}` : "rewards are disabled, so the expected reward is 0"} (base units)<br />
              decrypted reward = {String(check.reward)} ({fmt(check.reward)} cUSDC)
            </p>
            <div className={`banner ${check.reward === check.expected ? "ok" : "bad"}`}>{check.reward === check.expected ? "Match: your reward equals the recomputed value." : "Mismatch: your reward differs from the recomputed value."}</div>
          </div>
        )}
      </div>

      <div className="sheet">
        <h2>Refused decrypts</h2>
        <p className="hint">The contract gives nobody decrypt access to exact points. Try it. That does not keep them unknown: after the reveal a participant can compute their own points, and the total minus those is what all the others hold together. With 2 participants that is the other's exact points. Privacy after the reveal depends on having enough independent participants.</p>
        <div className="row">
          <Btn disabled={season.participantCount === 0n} busy={busy.stranger} wait="Checking access." onClick={run("stranger", async () => {
            setStranger(undefined);
            const first = await publicClient.readContract({ address: SEASON!, abi: seasonAbi, functionName: "participants", args: [0n] });
            const computed = (await publicClient.readContract({ address: SEASON!, abi: seasonAbi, functionName: "pointsHandle", args: [first] })) !== zeroHash;
            setStranger(await attempt(strangerSession(), first, computed ? "pointsHandle" : "balanceHandle",
              computed ? "the first participant's exact points" : "the first participant's balance (points are not computed yet)"));
          })}>Try as a stranger</Btn>
          <Btn disabled={!s || !d?.isParticipant} busy={busy.own} wait="Checking access." onClick={run("own", async () => {
            setOwn(undefined);
            await myHandle("pointsHandle", s!.account, "your points are not computed yet (that happens at finalize, after the season ends)");
            setOwn(await attempt(s!, s!.account, "pointsHandle", "your own exact points"));
          })}>Try my own points</Btn>
        </div>
        {season.participantCount === 0n && <p className="hint">No participants yet.</p>}
        {[stranger, own].map((a, i) => a && (
          <div key={i} role="status" className={`banner ${a.kind === "refused" ? "ok" : a.kind === "leak" ? "bad" : "warn"}`}>
            <b>{a.kind === "refused" ? "Refused, as designed." : a.kind === "leak" ? "Unexpected leak!" : "Inconclusive: this is not a refusal."}</b>{" "}
            {addrLink(a.who)} tried {a.what}: {a.text}
          </div>
        ))}
      </div>
    </section>
  );
}
