import { useState } from "react";
import { zeroHash, type Address } from "viem";
import { SEASON, decrypt, isRefusal, publicClient, revealLink, seasonAbi, seasonFromLink, send, strangerSession, type Session } from "./chain.ts";
import { Btn, ConnectSheet, PageHeader, ReadError, addrLink, date, fmt, myHandle } from "./ui.tsx";
import type { PageProps } from "./Join.tsx";
import { WEIGHT_RANGES, points, units } from "./score.ts";
import { RESCUE_DELAY, settle, txLeft } from "./settle.ts";

const WEIGHTS = ["wF (flexible)", "wL (locked)"];

type Attempt = { who: Address; what: string; kind: "refused" | "inconclusive" | "leak"; text: string };
type Check = { accF: bigint; accL: bigint; reward: bigint; points: bigint; expected: bigint };

export function Reveal({ w, season, now, reloadSeason, me, actions }: PageProps) {
  const { s } = w;
  const { busy, note, run, onRetry } = actions;
  const [check, setCheck] = useState<Check>();
  const [stranger, setStranger] = useState<Attempt>();
  const [own, setOwn] = useState<Attempt>();
  const r = season.result;
  const d = me.data;
  const closesAt = season.end + RESCUE_DELAY;
  const closed = now >= closesAt;
  const left = txLeft(Number(season.participantCount - season.finalizedCount), season.revealRequested);

  const settleSeason = () => settle({
    read: (functionName, args) => publicClient.readContract({ address: SEASON!, abi: seasonAbi, functionName, args } as never),
    send: (functionName, args) => send(s!, { address: SEASON!, abi: seasonAbi, functionName, args }),
    chainTime: async () => (await publicClient.getBlock()).timestamp,
    publicDecrypt: (handles) => s!.sdk.decryption.decryptPublicValues(handles),
    note: (text, tx) => { note(text, tx); void reloadSeason(); },
  });

  const attempt = async (who: Session, user: Address, fn: "pointsHandle" | "flexHandle", what: string): Promise<Attempt> => {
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
    const rewardHandle = await myHandle("rewardHandle", s!.account, "nothing to verify: this address used the emergency withdraw, so it has no reward");
    const reward = await decrypt(s!, rewardHandle, SEASON!, onRetry);
    const accF = await decrypt(s!, await myHandle("accFHandle", s!.account, "no deposit yet"), SEASON!, onRetry);
    const accL = await decrypt(s!, await myHandle("accLHandle", s!.account, "no deposit yet"), SEASON!, onRetry);
    const [wF, wL] = r.weights as [bigint, bigint];
    const p = points(accF, accL, wF, wL, season.maxAcc);
    const expected = season.rewardsEnabled ? (p * season.pool) / r.total : 0n;
    setCheck({ accF, accL, reward, points: p, expected });
  };

  return (
    <section className="page">
      <PageHeader title="Reveal and audit">
        Reward weights stay sealed until the reveal, even from the operator.
      </PageHeader>

      {!r ? (
        <div className="sheet">
          <h2>Before the reveal</h2>
          <p className="mono">P = wF*(min(accF,maxAcc) &gt;&gt; 10) + wL*(min(accL,maxAcc) &gt;&gt; 10); reward = floor(P * pool / total)</p>
          <div className="scroll">
            <table className="ledger">
              <thead><tr><th scope="col">Weight</th><th scope="col">Public range</th></tr></thead>
              <tbody>{WEIGHT_RANGES.map(([lo, hi], i) => (
                <tr key={i}><th scope="row" data-label="Weight">{WEIGHTS[i]}</th><td data-label="Range">{lo.toString()} up to, not including, {hi.toString()}</td></tr>
              ))}</tbody>
            </table>
          </div>
          <div className="stat">
            <div><span>Finalized</span><b>{String(season.finalizedCount)} of {String(season.participantCount)} participants</b></div>
            <div><span>Reveal requested</span><b>{season.revealRequested ? "yes" : "no"}</b></div>
            <div><span>Pool funding</span><b>{season.fundingConfirmed ? (seasonFromLink ? "reported by contract" : "verified on chain") : "not verified"}</b></div>
            <div><span>maxAcc (balance x seconds, per part)</span><b>{String(season.maxAcc)}</b></div>
          </div>
        </div>
      ) : (
        <div className="sheet">
          <h2>Revealed</h2>
          <p className="hint">Verified with Zama KMS signatures. See <a href={revealLink.href} target="_blank" rel="noreferrer">{revealLink.label}</a>.</p>
          <div className="scroll">
            <table className="ledger">
              <thead><tr><th scope="col">Weight</th><th scope="col">Value</th><th scope="col">Public range</th><th scope="col">Check</th></tr></thead>
              <tbody>{WEIGHT_RANGES.map(([lo, hi], i) => {
                const v = r.weights[i]!;
                const ok = v >= lo && v < hi;
                return (
                  <tr key={i}>
                    <th scope="row" data-label="Weight">{WEIGHTS[i]}</th><td data-label="Value">{v.toString()}</td>
                    <td data-label="Range">[{lo.toString()}, {hi.toString()})</td>
                    <td data-label="Check"><span className={`stamp ${ok ? "" : "refused"}`}>{ok ? "pass" : "fail"}</span></td>
                  </tr>
                );
              })}</tbody>
            </table>
          </div>
          <div className="stat">
            <div><span>maxAcc (balance x seconds, per part)</span><b>{String(season.maxAcc)}</b></div>
            <div><span>Total points</span><b>{String(r.total)}</b></div>
            <div><span>Pool</span><b>{fmt(season.pool)} cUSDC</b></div>
            <div><span>Pool funding</span><b>{seasonFromLink ? "reported by contract" : "verified on chain"}</b></div>
            <div><span>Rewards enabled</span><b>{season.rewardsEnabled ? "yes" : "no"}</b></div>
            <div><span>Participants</span><b>{String(season.participantCount)}</b></div>
          </div>
        </div>
      )}

      <ConnectSheet w={w}><ReadError error={me.error} /></ConnectSheet>

      {!r && now >= season.end && (
        <div className="sheet">
          <h2>Settle this season</h2>
          {!season.fundingConfirmed ? <div className="banner info">Funding was never confirmed: nothing to settle.</div> : (
            <>
              {closed
                ? <div className="banner warn">Reveal closed {date(closesAt)}. Participants use the emergency withdraw (principal only). The operator gets the pool back.</div>
                : <p className="hint">Any wallet, by {date(closesAt)}. Transactions left: {left}; your wallet asks for each. If it stops, press again.</p>}
              <Btn kind="primary" disabled={!s || closed} busy={busy.settle} wait="Follow the activity log." onClick={run("settle", settleSeason)}>Settle this season</Btn>
            </>
          )}
        </div>
      )}

      <div className="sheet">
        <h2>Verify my reward</h2>
        <p className="hint">After claiming, recompute your reward in this browser.</p>
        <Btn kind="primary" disabled={!s || !r || !d?.claimed} busy={busy.verify} wait="Decrypting three values." onClick={run("verify", verify)}>Verify my reward</Btn>
        {!r ? <p className="hint">{now >= season.end && !season.fundingConfirmed ? "No deposits were taken: there is no reward to verify."
          : closed ? "The reveal window closed: there is no reward to verify." : "Available after the reveal."}</p> : s && d && !d.claimed && <p className="hint">{d.isParticipant ? "Claim on the My Season page first." : "This wallet is not a participant."}</p>}
        {check && r && (
          <div role="status">
            <p className="mono">
              accF = {String(check.accF)}, accL = {String(check.accL)}, maxAcc = {String(season.maxAcc)}<br />
              P = wF*(min(accF,maxAcc) &gt;&gt; 10) + wL*(min(accL,maxAcc) &gt;&gt; 10)<br />
              P = {String(r.weights[0])}*{String(units(check.accF, season.maxAcc))} + {String(r.weights[1])}*{String(units(check.accL, season.maxAcc))} = {String(check.points)}<br />
              {season.rewardsEnabled ? `floor(P * ${season.pool} / ${r.total}) = ${check.expected}` : "rewards are disabled, so the expected reward is 0"} (base units)<br />
              decrypted reward = {String(check.reward)} ({fmt(check.reward)} cUSDC)
            </p>
            <div className={`banner ${check.reward === check.expected ? "ok" : "bad"}`}>{check.reward === check.expected ? "Match: your reward equals the recomputed value." : "Mismatch: your reward differs from the recomputed value."}</div>
          </div>
        )}
      </div>

      <div className="sheet">
        <h2>Refused decrypts</h2>
        <p className="hint">Nobody can decrypt exact points. But with 2 participants, total minus yours is the other's.</p>
        <div className="row">
          <Btn disabled={season.participantCount === 0n} busy={busy.stranger} wait="Checking access." onClick={run("stranger", async () => {
            setStranger(undefined);
            const first = await publicClient.readContract({ address: SEASON!, abi: seasonAbi, functionName: "participants", args: [0n] });
            const computed = (await publicClient.readContract({ address: SEASON!, abi: seasonAbi, functionName: "pointsHandle", args: [first] })) !== zeroHash;
            setStranger(await attempt(strangerSession(), first, computed ? "pointsHandle" : "flexHandle",
              computed ? "the first participant's exact points" : "the first participant's flexible balance (points are not computed yet)"));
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
