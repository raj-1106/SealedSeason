import { useState } from "react";
import { zeroHash } from "viem";
import { CUSDC, SEASON, USDC, decrypt, publicClient, seasonAbi, send, tokenAbi, usdcAbi, type Session } from "./chain.ts";
import { Btn, ConnectSheet, Field, PageHeader, ReadError, date, fmt, parseAmount, type useActions, type useMe, type Season, type Wallet } from "./ui.tsx";

export type PageProps = { w: Wallet; season: Season; now: bigint; reloadSeason: () => Promise<void>; me: ReturnType<typeof useMe>; actions: ReturnType<typeof useActions> };

/** Encrypt amounts for this season and account, in the form the contract takes: one handle each, then one proof. */
export async function encryptAmounts(s: Session, ...amounts: bigint[]) {
  const enc = await s.sdk.encrypt({ values: amounts.map((value) => ({ type: "euint64" as const, value })), contractAddress: SEASON!, userAddress: s.account });
  return [...enc.encryptedValues, enc.inputProof];
}

export function Join({ w, season, now, me, actions }: PageProps) {
  const { s } = w;
  const { busy, note, run, onRetry } = actions;
  const [mint, setMint] = useState("100");
  const [shield, setShield] = useState("100");
  const [amount, setAmount] = useState("100");
  const [lock, setLock] = useState("0");
  const [cBal, setCBal] = useState<bigint>();

  const why = now >= season.end ? `This season ended on ${date(season.end)}.`
    : !season.setupDone || !season.poolFunded ? "The operator has not finished setup and funding."
    : now < season.start ? `The season starts on ${date(season.start)}.`
    : undefined;
  const full = !!me.data && !me.data.isParticipant && season.participantCount >= season.maxParticipants;
  const dep = parseAmount(amount);
  const locked = parseAmount(lock, true);
  const overLocked = dep !== undefined && locked !== undefined && locked > dep;
  const tooSmall = cBal !== undefined && dep !== undefined && dep > cBal;
  const mintV = parseAmount(mint);
  const shieldV = parseAmount(shield);
  const tooFar = season.end - now > 90n * 86400n;

  return (
    <section className="page">
      <PageHeader title="Join the season" who="A depositor with a browser wallet, during the season window.">
        Deposit cUSDC. Your amount, and how much of it you lock, are encrypted; your address and the time of each deposit and withdrawal are public. The reward weights are drawn in encrypted form and published after the season ends, with the total points. With few participants that total can give away another participant's points and roughly their deposit, so privacy after the reveal depends on having enough independent participants.
      </PageHeader>

      <ConnectSheet w={w}><ReadError error={me.error} /></ConnectSheet>

      <div className="sheet">
        <h2><span className="step">1</span> Mint mock USDC</h2>
        <p className="hint">A free test token.{me.data && <> Your public USDC balance: <b>{fmt(me.data.usdc)}</b>.</>}</p>
        <div className="row">
          <Field label="Amount (USDC)" value={mint} onChange={setMint} />
          <Btn kind="primary" disabled={!s || !mintV} busy={busy.mint} onClick={run("mint", async () => {
            note("USDC minted", await send(s!, { address: USDC, abi: usdcAbi, functionName: "mint", args: [s!.account, mintV!] }));
            await me.reload();
          })}>Mint</Btn>
        </div>
      </div>

      <div className="sheet">
        <h2><span className="step">2</span> Shield into cUSDC</h2>
        <p className="hint">Wraps USDC into confidential cUSDC. The shielded amount is public. Your wallet may ask twice: approve, then wrap.</p>
        <div className="row">
          <Field label="Amount (USDC)" value={shield} onChange={setShield} />
          <Btn kind="primary" disabled={!s || !shieldV} busy={busy.shield} onClick={run("shield", async () => {
            const r = await s!.sdk.createWrappedToken(CUSDC).shield(shieldV!);
            // The SDK's receipt type omits the hash; the viem receipt it passes through has it.
            const mined = (r.receipt as { transactionHash?: string }).transactionHash;
            if (mined === r.txHash) note("Shielded", r.txHash);
            else note("Your wallet replaced the shield transaction. Check your cUSDC balance.", mined, true);
            setCBal(undefined);
            await me.reload();
          })}>Shield</Btn>
          <Btn disabled={!s} busy={busy["cUSDC balance"]} wait="Decrypting in your browser." onClick={run("cUSDC balance", async () => {
            const h = await publicClient.readContract({ address: CUSDC, abi: tokenAbi, functionName: "confidentialBalanceOf", args: [s!.account] });
            setCBal(h === zeroHash ? 0n : await decrypt(s!, h, CUSDC, onRetry));
          })}>Decrypt cUSDC balance</Btn>
        </div>
        {cBal !== undefined && <div className="stat" role="status"><div><span>Your cUSDC</span><b className="reveal">{fmt(cBal)}</b></div></div>}
      </div>

      <div className="sheet">
        <h2><span className="step">3</span> Let the season move your cUSDC</h2>
        <p className="hint">Sets the season contract as operator on cUSDC until the season ends, {date(season.end)}. Until then it can move your cUSDC.</p>
        {why && <div className="banner info">{why}</div>}
        {tooFar && <div className="banner warn">Set operator is disabled: this season ends on {date(season.end)}, more than 90 days from now, and the contract could move your cUSDC until then.</div>}
        <div className="row">
          <Btn kind="primary" disabled={!s || !!why || tooFar} busy={busy.operator} onClick={run("operator", async () => {
            note("Operator set", await send(s!, { address: CUSDC, abi: tokenAbi, functionName: "setOperator", args: [SEASON!, Number(season.end)] }));
            await me.reload();
          })}>Set operator</Btn>
          {me.data && <span className="stamp">{me.data.isOperator ? "operator set" : "not set"}</span>}
        </div>
      </div>

      <div className="sheet">
        <h2><span className="step">4</span> Deposit</h2>
        <p className="hint">If you deposit more than your cUSDC balance, the transaction still succeeds but moves 0. Decrypt your balance first to check. A deposit of any size takes one of the {String(season.maxParticipants)} participant places. Shielded amounts are public: if you deposit exactly the amount you just shielded, observers can guess your deposit.</p>
        <p className="hint">Your deposit is split in two. The flexible part can be withdrawn while the season is open. The locked part stays until you claim after the reveal (or use the emergency withdraw). The split is encrypted; the deposit transaction itself is public.</p>
        <p className="hint">Each part earns points for balance x time with its own sealed weight. Public ranges: flexible [256, 768), locked [384, 1408). Locked usually earns more per unit of balance-time, but not always, because both weights are sealed.</p>
        <p className="hint">From the season end until the reveal nothing can be withdrawn. Without a reveal you can take both parts back, principal only, 7 days after the end.</p>
        {why && <div className="banner info">{why}</div>}
        {!why && full && <div className="banner warn">The season is full.</div>}
        {!why && me.data && !me.data.isOperator && <div className="banner info">Set the operator first (step 3).</div>}
        {tooSmall && <div className="banner warn">Your cUSDC balance is {fmt(cBal!)}. This deposit would move 0.</div>}
        {overLocked && <div className="banner warn" role="alert">The locked part cannot be more than the total.</div>}
        <div className="row">
          <Field label="Total (cUSDC)" value={amount} onChange={setAmount} />
          <Field label="Of which locked (cUSDC)" value={lock} onChange={setLock} />
          <Btn kind="primary" disabled={!s || !!why || full || !me.data?.isOperator || !dep || locked === undefined || overLocked || tooSmall} busy={busy.deposit} wait="Encrypting, then waiting for your wallet and the chain." onClick={run("deposit", async () => {
            const args = await encryptAmounts(s!, dep!, locked!);
            note("Deposit confirmed", await send(s!, { address: SEASON!, abi: seasonAbi,functionName: "deposit", args }));
            setCBal(undefined);
            await me.reload();
          })}>Deposit</Btn>
        </div>
      </div>
    </section>
  );
}
