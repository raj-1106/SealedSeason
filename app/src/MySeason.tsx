import { useState } from "react";
import { SEASON, decrypt, seasonAbi, send } from "./chain.ts";
import { Btn, ConnectSheet, Field, PageHeader, ReadError, date, duration, fmt, myHandle, parseAmount } from "./ui.tsx";
import { encryptAmounts, type PageProps } from "./Join.tsx";

const RESCUE_DELAY = 7n * 86400n;

export function MySeason({ w, season, now, reloadSeason, me, actions }: PageProps) {
  const { s } = w;
  const { busy, note, run, onRetry } = actions;
  const [bal, setBal] = useState<{ flex: bigint; locked: bigint }>();
  const [tier, setTier] = useState<bigint>();
  const [reward, setReward] = useState<bigint>();
  const [out, setOut] = useState("");

  const { start, end, epochLen, revealed, setupDone, poolFunded } = season;
  const inWindow = now >= start && now < end;
  const epoch = inWindow ? (now - start) / epochLen : 0n;
  const rescueAt = end + RESCUE_DELAY;
  const status = revealed ? "Revealed: claim is open"
    : now >= end ? "Ended: waiting for the reveal"
    : !setupDone || !poolFunded ? "Not set up and funded"
    : now < start ? "Not started"
    : "Open";
  const d = me.data;
  const refreshed = !!d && inWindow && d.lastRefreshEpoch === epoch + 1n;
  const amount = parseAmount(out);

  const call = async (label: string, functionName: "refreshTier" | "claim" | "emergencyWithdraw") => {
    note(label, await send(s!, { address: SEASON!, abi: seasonAbi, functionName }));
    await Promise.all([me.reload(), reloadSeason()]);
  };

  return (
    <section className="page">
      <PageHeader title="My season" who="A participant: check your tier, withdraw, claim.">
        Only your own wallet can decrypt your balances, tier and reward.
      </PageHeader>

      <div className="sheet">
        <h2>Status</h2>
        <div className="stat">
          <div><span>Season</span><b>{status}</b></div>
          {now < start && <div><span>Starts in</span><b>{duration(start - now)}</b></div>}
          {now < end && <div><span>Ends in</span><b>{duration(end - now)}</b></div>}
          {inWindow && <div><span>Epoch</span><b>{String(epoch + 1n)} of {String(season.numEpochs)}</b></div>}
          {inWindow && epoch + 1n < season.numEpochs && <div><span>Next epoch in</span><b>{duration(start + (epoch + 1n) * epochLen - now)}</b></div>}
        </div>
        {now >= end && !revealed && !d?.claimed && (
          <div className="banner warn">Principal is locked until the reveal. If there is no reveal by {date(rescueAt)}, participants can take back principal only.</div>
        )}
      </div>

      <ConnectSheet w={w}>
        <ReadError error={me.error} />
        {d && !d.isParticipant && <div className="banner info" role="status">This wallet is not a participant in this season. A first deposit on the Join page adds it.</div>}
      </ConnectSheet>

      {s && d?.isParticipant && (
        <>
          <div className="sheet">
            <h2>Balances and tier</h2>
            <p className="hint">Your tier updates when you refresh it, once per epoch. The refresh transaction is public; the tier is encrypted.</p>
            <div className="row">
              <Btn busy={busy.balance} wait="Decrypting two values." onClick={run("balance", async () => {
                const flex = await decrypt(s, await myHandle("flexHandle", s.account, "no deposit yet"), SEASON!, onRetry);
                const locked = await decrypt(s, await myHandle("lockedHandle", s.account, "no deposit yet"), SEASON!, onRetry);
                setBal({ flex, locked });
              })}>Decrypt balances</Btn>
              <Btn kind="primary" disabled={!inWindow || refreshed} busy={busy.refresh} onClick={run("refresh", async () => {
                await call("Tier refreshed", "refreshTier");
                setTier(undefined);
              })}>Refresh tier</Btn>
              <Btn busy={busy.tier} wait="Decrypting." onClick={run("tier", async () => {
                setTier(await decrypt(s, await myHandle("tierHandle", s.account, "tier not refreshed yet"), SEASON!, onRetry));
              })}>Decrypt tier</Btn>
            </div>
            {!inWindow && <p className="hint">Refreshing is possible only while the season is open.</p>}
            {refreshed && <p className="hint">Already refreshed this epoch.</p>}
            <div className="stat" role="status">
              {bal && <div><span>Flexible</span><b className="reveal">{fmt(bal.flex)} cUSDC</b></div>}
              {bal && <div><span>Locked</span><b className="reveal">{fmt(bal.locked)} cUSDC</b></div>}
              {tier !== undefined && <div><span>Tier</span><b className="reveal">Tier {String(tier)} of 3</b></div>}
            </div>
          </div>

          <div className="sheet">
            <h2>Withdraw flexible</h2>
            <p className="hint">Only the flexible part can be withdrawn; the locked part stays until claim. The amount is encrypted; the withdrawal itself is public. Asking for more than your flexible balance withdraws the whole flexible part.</p>
            {!inWindow && <div className="banner info">Withdrawals are possible only while the season is open. After the end, both parts come back with your claim.</div>}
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
            <p className="hint">Once, after the reveal. Pays back your flexible and locked parts{season.revealed && !season.rewardsEnabled ? ". Rewards are disabled for this season" : " plus your reward"}.</p>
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
              <div className="banner warn">No reveal arrived in 7 days. This returns your flexible and locked parts, principal only. Your reward is forfeited and you cannot claim later.</div>
              <Btn kind="danger" busy={busy.rescue} onClick={run("rescue", () => call("Emergency withdraw confirmed", "emergencyWithdraw"))}>Emergency withdraw, forfeit reward</Btn>
            </div>
          )}
        </>
      )}
    </section>
  );
}
