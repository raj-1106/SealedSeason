import { useState } from "react";
import { SEASON, decrypt, seasonAbi, send } from "./chain.ts";
import { Btn, ConnectSheet, Field, PageHeader, ReadError, date, duration, fmt, myHandle, parseAmount } from "./ui.tsx";
import { encryptAmounts, type PageProps } from "./Join.tsx";
import { RESCUE_DELAY } from "./settle.ts";

export function MySeason({ w, season, now, reloadSeason, me, actions }: PageProps) {
  const { s } = w;
  const { busy, note, run, onRetry } = actions;
  const [bal, setBal] = useState<{ flex: bigint; locked: bigint }>();
  const [reward, setReward] = useState<bigint>();
  const [out, setOut] = useState("");

  const { start, end, revealed, fundingConfirmed } = season;
  const inWindow = now >= start && now < end;
  const rescueAt = end + RESCUE_DELAY;
  // Funding cannot be confirmed after the end, and no deposit is possible before it is.
  const neverFunded = now >= end && !fundingConfirmed;
  const status = revealed ? "Revealed: claim is open"
    : neverFunded ? "Ended without verified pool funding: no deposits were taken"
    : now >= rescueAt ? "Reveal window closed: emergency withdraw is open"
    : now >= end ? "Ended: waiting for the reveal"
    : !fundingConfirmed ? "Waiting for verified pool funding"
    : now < start ? "Not started"
    : "Open";
  const d = me.data;
  const amount = parseAmount(out);

  const call = async (label: string, functionName: "claim" | "emergencyWithdraw") => {
    note(label, await send(s!, { address: SEASON!, abi: seasonAbi, functionName }));
    await Promise.all([me.reload(), reloadSeason()]);
  };

  return (
    <section className="page">
      <PageHeader title="My season">
        Only your wallet can decrypt your balances and reward.
      </PageHeader>

      <div className="sheet">
        <h2>Status</h2>
        <div className="stat">
          <div><span>Season</span><b>{status}</b></div>
          {now < start && <div><span>Starts in</span><b>{duration(start - now)}</b></div>}
          {now < end && <div><span>Ends in</span><b>{duration(end - now)}</b></div>}
        </div>
        {now >= end && now < rescueAt && fundingConfirmed && !revealed && !d?.claimed && (
          <div className="banner warn">Nothing can be withdrawn until the reveal. No reveal by {date(rescueAt)}: principal only.</div>
        )}
      </div>

      <ConnectSheet w={w}>
        <ReadError error={me.error} />
        {d && !d.isParticipant && <div className="banner info" role="status">{now >= end ? 'This wallet did not join this season.' : 'Not a participant yet. Deposit on the Join page.'}</div>}
      </ConnectSheet>

      {s && d?.isParticipant && (
        <>
          <div className="sheet">
            <h2>Balances</h2>
            <div className="row mt-3">
              <Btn busy={busy.balance} wait="Decrypting two values." onClick={run("balance", async () => {
                const flex = await decrypt(s, await myHandle("flexHandle", s.account, "no deposit yet"), SEASON!, onRetry);
                const locked = await decrypt(s, await myHandle("lockedHandle", s.account, "no deposit yet"), SEASON!, onRetry);
                setBal({ flex, locked });
              })}>Decrypt balances</Btn>
            </div>
            <div className="stat" role="status">
              {bal && <div><span>Flexible</span><b className="reveal">{fmt(bal.flex)} cUSDC</b></div>}
              {bal && <div><span>Locked</span><b className="reveal">{fmt(bal.locked)} cUSDC</b></div>}
            </div>
          </div>

          <div className="sheet">
            <h2>Withdraw flexible</h2>
            <p className="hint">The locked part stays until claim. Asking for more withdraws all flexible funds.</p>
            {!inWindow && <div className="banner info">Only while the season is open.</div>}
            <div className="row">
              <Field label="Amount (cUSDC)" value={out} onChange={setOut} />
              <Btn kind="danger" disabled={!inWindow || !amount} busy={busy.withdraw} wait="Encrypting, then waiting for your wallet and the chain." onClick={run("withdraw", async () => {
                const args = await encryptAmounts(s, amount!);
                note("Withdraw confirmed", await send(s, { address: SEASON!, abi: seasonAbi, functionName: "withdraw", args }));
                setBal(undefined);
                await me.reload();
              })}>Withdraw</Btn>
            </div>
          </div>

          <div className="sheet">
            <h2>Claim</h2>
            <p className="hint">Once, after the reveal.{season.revealed && !season.rewardsEnabled && " Rewards are disabled for this season."}</p>
            <div className="row">
              <Btn kind="primary" disabled={!revealed || d.claimed} busy={busy.claim} onClick={run("claim", async () => {
                await call("Claim confirmed", "claim");
                setBal(undefined);
              })}>Claim</Btn>
              <Btn disabled={!d.claimed} busy={busy.reward} wait="Decrypting." onClick={run("reward", async () => {
                setReward(await decrypt(s, await myHandle("rewardHandle", s.account, "no reward: this address used the emergency withdraw"), SEASON!, onRetry));
              })}>Decrypt reward</Btn>
              {d.claimed && <span className="stamp">claimed</span>}
            </div>
            {reward !== undefined && <div className="stat" role="status"><div><span>Reward</span><b className="reveal">{fmt(reward)} cUSDC</b></div></div>}
          </div>

          {!revealed && !d.claimed && now >= rescueAt && (
            <div className="sheet">
              <h2>Emergency withdraw</h2>
              <div className="banner warn">No reveal in 7 days. Returns principal only: you forfeit the reward and cannot claim later.</div>
              <Btn kind="danger" busy={busy.rescue} onClick={run("rescue", () => call("Emergency withdraw confirmed", "emergencyWithdraw"))}>Emergency withdraw, forfeit reward</Btn>
            </div>
          )}
        </>
      )}
    </section>
  );
}
