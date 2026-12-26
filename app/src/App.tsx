import { useEffect, useState } from "react";
import { SEASON, connect, seasonFromLink, seasonInput, wallet, type Session } from "./chain.ts";
import { Activity, UNSUPPORTED, ReadError, addrLink, date, fmt, short, useActions, useMe, useNow, useSeason, type Season, type Wallet } from "./ui.tsx";
import { Join } from "./Join.tsx";
import { MySeason } from "./MySeason.tsx";
import { Reveal } from "./Reveal.tsx";

const pages = { join: Join, season: MySeason, reveal: Reveal } as const;
type Page = keyof typeof pages;
const labels: Record<Page, string> = { join: "Join", season: "My Season", reveal: "Reveal and audit" };
const pageFromHash = (): Page => {
  const h = location.hash.slice(1);
  return Object.hasOwn(pages, h) ? (h as Page) : "join";
};

function Content({ page, w, season, reload }: { page: Page; w: Wallet; season: Season; reload: () => Promise<void> }) {
  // Keyed by account: decrypted values never outlive the account they belong to.
  return <Account key={w.s?.account ?? "none"} page={page} w={w} season={season} reload={reload} />;
}

/** Outlives tab switches, so a pending action stays busy and still reports its result. */
function Account({ page, w, season, reload }: { page: Page; w: Wallet; season: Season; reload: () => Promise<void> }) {
  const now = useNow(season.skew);
  const me = useMe(w.s);
  const actions = useActions();
  const Active = pages[page];
  return (
    <>
      <Active w={w} season={season} now={now} reloadSeason={reload} me={me} actions={actions} />
      <Activity feed={actions.feed} />
    </>
  );
}

function SeasonView({ page, w }: { page: Page; w: Wallet }) {
  const { data, error, reload } = useSeason();
  const now = useNow(data?.skew ?? 0n);
  return (
    <>
      <p className="who season-line">
        <span className="who-label">Season contract</span> <a className="mono" href={`https://testnet.bscscan.com/address/${SEASON}`} target="_blank" rel="noreferrer">{SEASON}</a>
        {data && <> · operator {addrLink(data.operator)} · pool {fmt(data.pool)} cUSDC · {date(data.start)} to {date(data.end)} · up to {String(data.maxParticipants)} participants · {data.fundingConfirmed ? (seasonFromLink ? "This contract reports its pool funding as verified" : "Pool funding verified on chain") : now >= data.end ? "Pool funding was never verified" : "Pool funding not verified yet"}</>}
      </p>
      {seasonFromLink && data && <div className="banner warn">This address came from the link. As operator, it can take ALL your cUSDC, now or later, until {date(data.end)}. Continue only if you trust it.</div>}
      {error === UNSUPPORTED ? <div className="banner bad" role="alert">{error}</div> : <ReadError error={error} />}
      {data ? <Content page={page} w={w} season={data} reload={reload} /> : !error && <p className="empty" role="status">Reading the season…</p>}
    </>
  );
}

function NoSeason() {
  return (
    <section>
      <h1>No season configured</h1>
      <p className="lede">No season address was given.</p>
      <div className="banner info">Add <span className="mono">?season=0x...</span> to the link, or set <span className="mono">VITE_SEASON</span>.</div>
    </section>
  );
}

export function App() {
  const [page, setPage] = useState<Page>(pageFromHash);
  const [s, setS] = useState<Session>();
  const [connecting, setConnecting] = useState(false);
  const [connectError, setConnectError] = useState<string>();

  useEffect(() => {
    const onHash = () => setPage(pageFromHash());
    addEventListener("hashchange", onHash);
    return () => removeEventListener("hashchange", onHash);
  }, []);
  useEffect(() => { window.scrollTo(0, 0); }, [page]);
  useEffect(() => {
    const eth = wallet();
    if (!s || !eth?.on) return;
    const accounts = (a: string[]) => { if (a[0]?.toLowerCase() !== s.account.toLowerCase()) setS(undefined); };
    const chain = (id: string) => { if (Number(id) !== 97) setS(undefined); };
    eth.on("accountsChanged", accounts);
    eth.on("chainChanged", chain);
    return () => { eth.removeListener("accountsChanged", accounts); eth.removeListener("chainChanged", chain); };
  }, [s]);

  const w: Wallet = {
    s, connecting, connectError,
    onConnect: async () => {
      setConnecting(true);
      setConnectError(undefined);
      try { setS(await connect()); } catch (e) { setConnectError((e as Error).message.split("\n")[0]); }
      setConnecting(false);
    },
  };

  return (
    <div className="shell">
      <a className="skip" href="#main" onClick={(e) => { e.preventDefault(); document.getElementById("main")?.focus(); }}>Skip to content</a>
      <header className="top">
        <a className="brand" href="#join">Sealed Season<small>BSC testnet · Zama FHEVM · unaudited · mock tokens</small></a>
        <div aria-live="polite">
          {s ? <span className="wallet on" title={s.account}>Wallet {short(s.account)}</span> : <span className="wallet">Wallet not connected</span>}
        </div>
      </header>
      <nav className="tabs" aria-label="Sections">
        {(Object.keys(pages) as Page[]).map((p) => (
          <button type="button" key={p} onClick={() => { location.hash = p; }} aria-current={p === page ? "page" : undefined}>{labels[p]}</button>
        ))}
      </nav>
      <main id="main" tabIndex={-1}>
        {SEASON
          ? <SeasonView page={page} w={w} />
          : seasonInput === undefined ? <NoSeason />
          : <div className="banner bad" role="alert">"{seasonInput}" is not a valid contract address. Fix the ?season= parameter or the VITE_SEASON setting.</div>}
      </main>
    </div>
  );
}
