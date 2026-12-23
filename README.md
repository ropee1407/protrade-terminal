# ProTrade | 6-in-1 Self-Evolving Quant Terminal (GitHub Edition v4.82.0)

[![Tests](https://github.com/ropee1407/protrade-terminal/actions/workflows/tests.yml/badge.svg)](https://github.com/ropee1407/protrade-terminal/actions/workflows/tests.yml)

ระบบวิเคราะห์หุ้นอเมริกาและพอร์ตจำลองแบบอัตโนมัติ 100% บน **GitHub Actions + GitHub Pages** (โหมด Macro 1 + Micro 4 พร้อม Auto-Fallback)

> Simulated portfolio only — not investment advice.

## How it works

1. **`.github/workflows/protrade_daily.yml`** is scheduled every hour (at :23), or runs on demand from the Actions tab. GitHub started this repo's scheduled runs 8–16 hours late in December 2026, so one fixed time could not be relied on. The first step, `scripts/schedule_gate.py` (standard library only), decides whether a new trading day is due. If it is, the run installs dependencies and runs `scripts/run_protrade.py`, so the data should land within a few hours of the US close instead of the next afternoon. Otherwise the run stops in seconds and writes nothing, which also means it makes no commit. A day that ends `failed` or `partial` is retried at most 3 times (`attempts` in `data/heartbeat.json`); after that the run waits for the next trading day or a manual `force_run`.
2. The script pulls 1 year of prices with `yfinance`, computes multi-timeframe indicators and a rules baseline (`scripts/quant_features.py`), scores past calls, then asks Gemini for a macro review + 4 micro batches and writes JSON into `data/`.
3. The workflow commits the updated `data/` back to `main`.
4. **`index.html`** (served by GitHub Pages) reads those JSON files and renders the terminal. `protrade_terminal.html` only redirects to `index.html`. Its styles are a prebuilt file, `assets/app.css` (v4.15); it can be added to a phone's home screen and shows a preview card when the link is shared. Since v4.16 its code is in `js/`, one file per area, loaded in order (`main.js` starts the app). Since v4.17 it loads nothing from other sites at startup: fonts and icons are served from `assets/` (TradingView loads when its tab opens).

## How the analysis keeps itself honest (v4.3–v4.8)

- **Indicators beyond one day:** 1/5/20/60-day returns, relative strength vs SPY, distance from SMA20/50/200 in ATR, Bollinger %B, MACD histogram, 20-day volatility, distance from the 1-year high/low.
- **Rules baseline:** a fixed SMA20/50 trend + RSI rule (`quant_signal`). Its call is stored next to every AI call (`quant_bias`), and the AI must explain itself when it disagrees.
- **Forward test (v4.19):** a search of 15 rule plans (design 2006-2017, a single holdout look at 2018-2026, 10 bps costs) found none that beat SPY out of sample; the design-period winner (low-volatility sectors + trend filter, 11.7% a year vs 8.8%) made 6.3% vs SPY's 13.7% in the holdout, and S&P 100 stock rules only looked good because today's members are survivors. More backtest searching would only find luck, so `scripts/forward_test.py` now judges 7 fixed plans (SPY, equal-weight sectors, low-vol sectors, low-vol sectors + trend, sector momentum + trend, dual momentum, large-cap momentum + trend with names above 45% volatility left out) on the future only:
  - at the first daily run of each month a plan's holdings are set from month-end prices up to the previous month (no look-ahead) and written to `data/forward_test.json`; 10 bps per side on turnover;
  - every later run values them with real dividend-adjusted closes; past rebalances and curve points are never rewritten, and a plan added later starts its own record that day;
  - the Track Record tab shows the curves, current holdings, each plan vs SPY since the start and its backtest before it was frozen, and warns until there is a year of data. The record started on 2026-12-17.
- **Monthly-savings plans in baht (v4.20):** `scripts/dca_plans.py` runs 6 savings plans on top of the forward-test plans (all 100% SPY; 60/40; SPY 85% + low-vol sectors, sector momentum or large-cap momentum 15%; SPY 85% + 5 satellites 3% each). Each starts with 10,000 baht and adds 1,000 baht at the first run of every month at that day's USD/THB, rebalances to target every January (10 bps), and reports money paid in, value, gain, money-weighted return (IRR) and the gap to saving into SPY. The amounts are a generic example; scaling all of them changes no ranking. Same forward-only rules: a plan starts the day it is added and its record is never rewritten.
- **Per-state base rates (v4.21):** each ticker carries `state_base`, the long-run 3-day up-rate and excess vs SPY of large US stocks in the same state (above/below the 200-day average x RSI14 <=30 / mid / >=70), for 2012-2020 and 2021-2026 separately (`quant_features.STATE_BASE_RATES`, from `scripts/base_rate_study.py --states`). The AI starts each name from it, and the ticker card shows it as the 'ฐาน 15 ปี' chip. Following the last day's move was right 49.9% in both halves, so the prompt forbids it as a main reason. A pre-registered test of 8 short rules found none that beat SPY in both halves; this improves calibration, it is not an edge. Since v4.78 the rates come from 165 stocks instead of 44: on 121 stocks never used before, the oversold rate had been too high (62% became 57%), and the only state where a 3-day bear call may stand (below the average, RSI >= 70) held up at 46% / 45%.
- **Outside view (v4.18):** `scripts/base_rate_study.py` (run by hand) tests a small fixed set of 3-day signals on ~15 years of the watchlist and the 49-name universe, split 2012-2020 / 2021-2026 so a result must hold twice. Stocks rose over 3 days ~54% of the time (ETFs ~58%). Downtrend bear calls were right only 43-46% and lost money in both periods, even below the 200-day average. So:
  - the rules baseline is now long/flat: an uptrend (not stretched) or an oversold no-trend day is bull, everything else is neutral, never bear. In the study the long/flat rules beat SPY by about +0.05% per call in both periods, against +0.01-0.03% for the old rules;
  - AI bear calls are capped at confidence 55 (`BEAR_CONF_CAP`), because the long-run bear base rate is below 50%;
  - `meta.track_record.base_rates` (long-run figures plus the 2-year universe up-rate) goes to the AI with prompt rule 9, "outside view first". It also warns that a high bear hit rate in a short falling window is the market, not skill;
  - the Track Record tab shows those base rates next to the AI's recent bull/bear hit rates.
- **Track record feedback:** before each run the pipeline scores past calls. It compares AI directional accuracy with always-bull and with the rules baseline, checks hit rate by confidence bucket, and measures how often the AI just followed the last daily candle. All of that goes into the prompts.
- **Confidence cap:** after 20 or more resolved directional calls, AI confidence is capped at its real directional hit rate + 15pp (between 55 and 90). The uncapped value is kept in `confidence_raw`.
- **Calibrated confidence (v4.9):** for each confidence level (<60, 60–69, 70–79, 80+), `meta.track_record.calibration` shows how often past bull/bear calls at that level got the direction right. Calls made on the same day move together, so each level's rate is pulled toward the overall rate in proportion to how few separate days back it. Each new bull/bear call stores `confidence_calibrated`, the dashboard shows it next to the AI's confidence, and the prompt tells the AI not to give high confidence when high levels have not been more accurate. In December 2026, calls at 70–79% were right 44% of the time, against 64% at 60–69%.
- **Evidence bar for learned rules (v4.9):** rules in `data/lessons.json` reach the prompts only with `n_eff` ≥ `params.min_n_eff` (30). A rule drawn from one day is an anecdote. Rules below the bar stay on file until they expire.
- **Small per-ticker records (v4.9):** `ticker_track_record` in the prompt carries a 95% interval and `too_small` when n < 20, and the AI may not cite those as evidence (6 of 7 right is consistent with a coin flip).
- **Fair score vs SPY (v4.4):** a call is also scored by how much it actually made, not only whether the direction was right. Each resolved call gets `ret_pct`, `spy_ret_pct` and `excess_pct` (return minus SPY over the same days). A bear call earns the opposite sign. AI, always-bull and the rules baseline are compared on average excess return and on how often they beat holding SPY (`meta.track_record.fair_vs_spy`).
- **Structured AI output (v4.4):** Gemini is asked for JSON that matches a schema (`MACRO_SCHEMA`, `micro_schema`), so replies can't come back half-formed. If a model rejects the schema (HTTP 400), the same model is retried in free-text mode, and that text is parsed as before. Search grounding can't be combined with schema mode, so `USE_SEARCH=true` uses free text.
- **Known events instead of AI web search (v4.5):** `scripts/events.py` gives the AI fixed inputs from Yahoo Finance:
  - each stock's next earnings date;
  - up to 5 headlines per ticker from the last 4 days;
  - SPY/QQQ headlines for the macro desk.

  If an earnings report falls inside a call's horizon, confidence is capped at 60 and the risk is listed. The call is then tagged `earnings_in_window` in history, so its accuracy can be measured separately. Everything the AI was shown is saved in `analysis.json` and shown on the dashboard. Set `FETCH_EVENTS=false` to turn this off.
- **One month out (v4.76):** `month_range` gives the range that should hold the close 20 trading days ahead 8 times in 10, from today's ATR, its 1-year average and the usual report move when a report falls inside. It is stored with every call so it can be scored later. A report that came out before today's open no longer counts as ahead.
- **A chance for every ticker (v4.74):** the AI also answers `prob_up`, the chance in % that the close is higher 3 trading days out, for every ticker every day, neutral or not. It is stored next to the base rate known that day (`prob_up_ai`, `prob_up_base`) and scored with the Brier score on the Score tab. The verdict waits for 40 signal days and |t| >= 2; the number changes no call and no portfolio.
- **Rules backtest (v4.6):** `scripts/backtest.py` rebuilds the rules signal for every past day of the 2-year price history, using the same math as the live pipeline. It scores each signal over 3 trading days against SPY and against always-bull on the same days. A robustness check drops the two best tickers. The summary goes to the AI as `rules_backtest_3d` (macro and per ticker).
- **Paper portfolio (v4.6, fixed in v4.10):** `scripts/portfolio.py` turns calls into a simulated $100k portfolio:
  - position size is 1% of equity per 1 ATR, capped at 15% per ticker, 40% per sector and 100% gross;
  - calls are held 3 trading days, so each day's calls get a third of the book (3 tranches). When a sector or gross cap binds, that day's calls are scaled down evenly;
  - bull calls go long and bear calls go short;
  - 5 bps is charged on the traded value at entry and at exit (`cost_bps_per_side` in `data/config.json`); there are no stops and no short borrow fee.

  Before v4.10 nearly every position hit the 15% cap, so the first day filled the 100% gross limit and the next two days' calls were never traded. The book also filled in alphabetical order. Only about 1 in 4 AI calls was traded, and the alphabet picked which. On the same calls (25 Nov – 11 Dec 2026), the AI's paper return goes from +4.14% to +0.85%; SPY was −1.59% over the same period.

  Each portfolio also carries a risk table: Sharpe, Sortino, annual volatility, beta/correlation/alpha vs SPY, average net exposure (long minus short), payoff ratio, profit factor and costs paid. Ratios from fewer than 60 trading days are flagged as too short to judge.

  `data/portfolio.json` holds two sections. *Live* runs the recorded AI calls against always-bull and SPY. *Backtest* runs the rules against always-bull and SPY.
- **Why the rules don't replace the AI:** in the backtest (2025-03 → 2026-12) the rules beat always-bull on average, but nearly all of that edge came from WDC and OKLO. Without them, the rules made +0.03% per call vs SPY while always-bull made −0.01%, and the rules won on only 6 of 12 tickers. So the signal source is not switched automatically. The numbers are shown to the AI and on the dashboard instead.
- **Backtest on names nobody hand-picked (v4.7):** the watchlist was chosen with hindsight (OKLO, WDC), which flatters any trend rule. `backtest_universe` in `watchlist.json` is a fixed list of 40 large S&P 500 companies across sectors. They are only backtested, never analysed by the AI, and they still carry some survivor bias. Over the same 2025-03 → 2026-12 period:

  | Portfolio | Rules | Always-bull | SPY |
  |---|---|---|---|
  | Watchlist | +58% | +26% | +27% |
  | 40 large caps | +9% | +18% | +27% |

  Sent to the AI as `rules_backtest_universe_3d`. Set `BACKTEST_UNIVERSE=false` to skip the extra download.
- **Is it skill or luck? (v4.7):** every headline number now comes with a 95% interval:
  - hit rates use Wilson intervals;
  - "AI minus always-bull" and "excess vs SPY" average calls per day, because tickers on the same day move together;
  - the number of days is divided by the horizon, because 3-day calls overlap.

  If the interval spans 0, the verdict is "can't tell skill from luck yet". The critic prompt must say so too. These intervals are indicative, not a formal test.
- **Earnings-window calls scored separately (v4.7):** `track_record.by_earnings` compares calls with an earnings report inside the horizon (`in_window`) against the rest (`outside`), so you can see whether the 60% cap helps.
- **12-month track record and archive (v4.7):** the track record and the confidence cap look back 12 months; before v4.7 they only saw the previous and current month. Month files older than 24 months move to `data/archive/` and are never deleted. `data/data_index.json` lists the month files, so the dashboard loads exactly those.
- **Long-history research (v4.8):** `scripts/long_research.py` tests 18 well-known patterns, fixed in advance, on long free data:
  - S&P 500 (^GSPC) daily since 1928;
  - Ken French daily factors (Mkt-RF, SMB, HML, MOM) since 1926;
  - the 9 original SPDR sector ETFs since 1998.

  Data up to 2005-12-31 is the discovery sample and everything after is the holdout. A discovery result only counts if it beats a Bonferroni threshold for 18 tests. Intervals are discounted for overlapping holds, and each pattern is also broken down by decade and for the last 10 years. Verdicts: *survived*, *weakened*, *failed*, *none*. Patterns that show up only after 2005 are flagged, not counted.

  The first run (2026-12-07): only the market premium survived; turn-of-month and momentum weakened; value (HML) failed; 14 never stood out. The result is market-level context, not a per-stock signal. It goes to the critic as `long_history_research`, which may cite only *survived* patterns as evidence. It runs monthly in `.github/workflows/protrade_research.yml` (also Run workflow by hand) and uses no Gemini quota.
- **Failure alert (v4.6):** the last workflow step (`scripts/alert.py`) opens a GitHub Issue labelled `bot-alert` when a run fails or is partial. It adds a comment if that issue is already open, and closes it on the next good run. Watch the repo (Issues) to get an email.
  - To check that alerts work without spending Gemini quota, go to Actions → Run workflow → `alert_test = true`.
  - The pipeline is skipped, and a `[self-test]` issue labelled `bot-alert-test` is opened and closed straight away.
- **Dashboard:** *Overview* (all tickers, sortable, heat-mapped, plus the *Desk View*) and *Track Record & Risk*:
  - filters by period and model;
  - P&L attribution: the AI's return per call split into the market's move in the called direction and stock selection (return over SPY);
  - 95% intervals and a skill-or-luck box;
  - the earnings-window split;
  - paper portfolio and backtest equity curves (watchlist or the 40 large caps);
  - AI vs baselines, calibration, per-ticker accuracy and recent results.

  *Desk View* (v4.10, `desk.js`) treats today's calls as one book, sized like the paper portfolio. It shows long/short counts, gross, net and beta-adjusted net exposure, a 1-day 95% VaR, and how many independent bets the positions are after their 60-day correlation. On 11 Dec 2026 the 10 positions were 1 long and 9 short, with beta-adjusted net about −150% and about 1.8 independent bets: one bet that the market falls.

  Since v4.11 the AI gets the same numbers before it decides (`scripts/desk.py`, the Python twin of `desk.js`, checked against it in the tests):
  - the macro call gets `book_risk`: the paper book still open from earlier calls, which names move together, and how much of its past return per call came from market direction vs stock selection. The Portfolio Risk Manager (`risk_md`) must quote those numbers and say whether the book is a market bet;
  - each ticker in the micro batches gets `beta_60d` and `moves_with` (names with 60-day correlation ≥ 0.8). Rule 8 says that when the open book is already beyond ±50% beta-adjusted, another same-direction call on a high-beta name needs stock-specific evidence or lower confidence, and that a group that moves together is one bet;
  - `meta.book_risk` in `analysis.json` keeps the open book, today's book, concentration and attribution.

  *Value (VI)* (v4.12, `scripts/valuation.py`) asks the value investor's question: what is the business worth from its own cash, and is the price far enough below that? It is computed from Yahoo's annual statements, not by the AI, and the AI does not see it. Per stock:
  - **owner earnings** = free cash flow − stock-based compensation (paying staff in new shares is a real cost to owners);
  - **DCF**: years 1–5 grow at the 3-year revenue growth (clamped to −5%…20%), years 6–10 fade to 2.5%, then 2.5% forever; bear / bull = ∓5 points. Discount rate = 9% for every stock (v4.14; until v4.13 it was the 10-year Treasury + beta × 5%, see the backtest below). All debt is subtracted and cash added;
  - **margin of safety** = (base value − price) ÷ base value; ≥ 30% is the classic bar, and the tab shows the *buy-below* price for it;
  - **reverse DCF**: the 5-year growth the price implies, next to the growth the company actually had;
  - **EPV** (no growth at all), **Graham number** √(22.5 × EPS × book value per share), P/E, P/owner earnings, P/B;
  - **quality**: ROE ≥ 15%, net debt ≤ 3 years of owner earnings, owner earnings positive every year (otherwise flagged cyclical: the latest year may be a peak), no more than 2% dilution in 3 years;
  - a sensitivity grid (discount ±1 point × the three growth cases).

  The tab explains all five techniques in Thai (*วิธีคำนวณ*), with their sources and limits, and each stock's card has a 10-step calculation with its own numbers (*ดูการคำนวณทีละขั้น*), from the `breakdown` in `data/valuation.json`.

  **Is it accurate?** `scripts/value_backtest.py` (v4.13) runs the same `value_stock()` every 1 April 2010–2025 on today's S&P 500 without financials and real estate (393 companies, each only after it joined the index), using only SEC XBRL filings filed before that day, then checks returns vs SPY over the next 1, 3 and 5 years. Since v4.14 it also values every stock-year with the old rate (that day's 10-year yield + beta × 5%), a fixed 10%, and a fixed 4.5% yield + beta × 5%, and tests plain cash-flow yield in bands. Results (`data/value_backtest.json`, shown on the Value tab):

  | Discount rate | Rank IC 5y (years right) | MoS ≥ 30%: beat SPY over 5y | Cheapest − dearest fifth | Share "undervalued" by year | Correlation with the 10-year yield |
  |---|---|---|---|---|---|
  | 10-year yield + beta × 5% (until v4.13) | 0.059 (8/12) | 50%, +0.4%/yr | +2.1%/yr | 10–74% | −0.71 |
  | **9% for every stock (v4.14)** | **0.085 (10/12)** | **58%, +1.6%/yr** | **+2.8%/yr** | **11–30%** | **−0.07** |
  | 10% for every stock | 0.088 (10/12) | 58%, +1.8%/yr | +2.9%/yr | 7–25% | −0.23 |
  | 4.5% + beta × 5% | 0.074 (8/12) | 58%, +1.6%/yr | +2.8%/yr | 8–26% | −0.07 |

  - Tying the rate to that day's bond yield made the label follow rates rather than the stocks: 74% of stocks looked "undervalued" in 2020 (yield 0.6%) and 10% in 2025 (4.2%). All three rates that don't do this did about equally well, so the gain comes from dropping the link, not from 9% exactly; 9% is close to the long-run US stock return, while 10% makes most of the market look expensive (median MoS −57% vs −34%).
  - Even with 9%, the edge is small and not statistically proven (t = 0.9; it needs about 2): "undervalued" beat SPY 58% of the time, not reliably.
  - Plain cash-flow yield (owner earnings ÷ market cap, the new Yield column) ranked stocks about as well (IC 0.079). Its clearest signal is negative yield: companies still burning cash beat SPY over 5 years only 33% of the time (−1.9%/yr); yield ≥ 8% beat it 54%.
  - Prices rarely fell to the value: only 8% of stocks with MoS below −50% did within 5 years, though as a group they lagged SPY (−0.9%/yr, beat it 44%). So the "overvalued" label now reads "price expects high growth".
  - Reverse DCF: when the growth needed for a 9% return was below the company's past growth, the stock beat SPY 54% of the time (+0.9%/yr); when it was more than 5 points above, 44% (−1.1%/yr).
  - P/E predicted nothing in this period, and the 4/4 quality score did not beat the market (0–2/4 lagged it).

  Limits: machine-readable SEC filings start in 2009 (statements from fiscal 2007, 16 yearly valuations); companies that left the index are missing, which flatters cheap stocks; four discount rates were tried on the same data, so the best one may be partly luck; 2010–2025 was one of value investing's worst stretches. Run it with `python scripts/value_backtest.py --cache <dir>` (about 10 minutes; Wikipedia, data.sec.gov and Yahoo; no Gemini).

  Companies still burning cash (e.g. OKLO) are not valued; the tab shows their cash runway instead. ETFs get earnings yield (1 ÷ P/E) vs the 10-year Treasury. Statements in another currency (SK hynix in KRW, Cameco in CAD) are converted at the latest FX rate, and per-share values use market cap ÷ price, so ADRs come out per ADR. `.github/workflows/protrade_value.yml` refreshes the statements every Saturday (or Run workflow by hand, no Gemini quota) into `data/fundamentals.json`; the daily run re-prices `data/valuation.json` with each day's close. The Overview table has a MoS column. On 11 Dec 2026 only BSX cleared the 30% bar (+35% at 9%); LLY's price needs about 55% growth a year for 5 years for a 9% return, against 32% in the past 3. The switch to 9% mostly moved high-beta stocks: NVDA went from −38% to +19% and WDC from −42% to +17%.

  *Long-term Research* shows the pattern tests: discovery vs holdout vs last 10 years with 95% intervals, decades, and whether each signal is on today.

  Wide tables scroll sideways on phones.

## Setup (fork / new repo)

1. **Add the API key:** Settings → Secrets and variables → Actions → New repository secret → name `GEMINI_API_KEY`.
2. **Allow the workflow to push:** Settings → Actions → General → Workflow permissions → *Read and write permissions*.
3. **Enable Pages:** Settings → Pages → Deploy from a branch → `main` / `/ (root)`.
4. **First run:** Actions → *ProTrade Daily Autonomous Quant Run* → Run workflow → `force_run = true`.

### Optional: an outside hourly trigger (recommended)

GitHub's own scheduler is the weak link: in December 2026 it ran this repo's jobs 8–16 hours late, and after the switch to hourly it did not start a single run for over 12 hours. A free outside scheduler can start the same workflow every hour. Extra starts cost nothing: the gate stops in seconds when the day is already done, and the `protrade-daily` concurrency group stops two runs overlapping.

1. **Create a token** (only you can do this): GitHub → Settings → Developer settings → Personal access tokens → *Fine-grained tokens* → Generate new token. Repository access: *Only select repositories* → `protrade-terminal`. Permissions → Repository → **Actions: Read and write** (nothing else). Pick an expiry, e.g. 1 year, and note the date.
2. **Create the job** at a scheduler such as cron-job.org: every hour at minute **41** (away from GitHub's :23), and under *Advanced*:
   - URL: `https://api.github.com/repos/ropee1407/protrade-terminal/actions/workflows/protrade_daily.yml/dispatches`
   - Method: `POST`
   - Headers: `Accept: application/vnd.github+json`, `Authorization: Bearer <your token>`, `X-GitHub-Api-Version: 2022-11-28`
   - Body: `{"ref":"main"}`
3. **Test it** with the scheduler's *Test run*: GitHub answers `204`, and a run with event `workflow_dispatch` appears under Actions, normally ending in seconds with "no new trading day".

The token can only start and read workflow runs of this one repository. Keep it in the scheduler only, never in the repo. If it leaks, delete it on the same GitHub page.

### Workflow settings (env in `protrade_daily.yml`)

| Variable | Default | Meaning |
|---|---|---|
| `GEMINI_API_KEY` | — (secret, required) | Gemini API key |
| `GEMINI_MODEL` | `gemini-3.8-flash` | Primary model |
| `GEMINI_FALLBACK_MODELS` | `gemini-4-hydrogen,gemini-3.5-flash-lite` | Tried in order if the primary fails |
| `FORCE_RUN` | `false` | Re-run even if today's trading day is already done |
| `USE_SEARCH` | `false` | Enable Gemini search grounding (turns off JSON schema mode; prefer the built-in events) |
| `FETCH_EVENTS` | `true` | Fetch earnings dates and headlines from Yahoo Finance |
| `BACKTEST_UNIVERSE` | `true` | Also backtest the rules on `backtest_universe` (40 large caps, one extra batch download) |
| `OVERLOAD_RETRY_WAITS` | `30,60` | When a model answers 503 (overloaded), wait these many seconds and retry the same model before trying the next one. The model used is recorded per ticker (`model`). |
| `GEMINI_TIMEOUT_SECONDS` | `180` | Per-request limit for Gemini; a request that takes longer fails and the next model in the chain is tried |
| `EVENTS_BUDGET_SECONDS` | `240` | Overall limit for fetching earnings dates and headlines; tickers not done in time just have no events |
| `UNIVERSE_BUDGET_SECONDS` | `300` | Overall limit for the 40-stock universe download; skipped if it runs over |

## Run locally

```powershell
python -m venv .venv
.venv\Scripts\Activate.ps1
pip install -r requirements.txt
$env:GEMINI_API_KEY = "<your key>"
$env:FORCE_RUN = "true"
python scripts/run_protrade.py
```

To view the dashboard locally, serve the folder over HTTP (opening the file directly blocks the JSON fetches):

```powershell
python -m http.server 8000
```

Then open http://localhost:8000.

### Dashboard styles and browser check (v4.15)

The page no longer compiles Tailwind in each visitor's browser. `assets/app.css` is built from the classes used in `index.html` (`tailwind.config.js`, `assets/tailwind.in.css`), so after adding or changing classes rebuild it and commit it:

```powershell
npm ci
npm run build:css
```

On each release, set the new version in `data/changelog.json` and in every local `?v=` in `index.html` (`js/*.js`, `desk.js`, `assets/app.css`); `tests/check_web.js` fails if they differ. Without it a visitor could get new markup with old cached code for up to 10 minutes.

Icons and fonts (v4.17) are served from this site: `python scripts/vendor_assets.py` (needs the network and `pip install -r requirements-dev.txt`) rebuilds `assets/icons.css`, `assets/fonts.css` and `assets/fonts/`, keeping only the Phosphor icons the page uses. Run it after adding an icon; the browser check fails on an icon class without CSS.

A class put together at runtime (for example `text-${align}`) is invisible to the build: add it to `safelist` in `tailwind.config.js`. The browser check below fails on any class without CSS, so a miss can't reach the site unnoticed.

## Tests

`.github/workflows/tests.yml` runs on every push and pull request. Run the same checks locally:

```powershell
pip install -r requirements.txt -r requirements-dev.txt
python -m pytest -q
node tests/check_web.js
node tests/check_desk.js
npm ci; npm run test:browser   # needs Playwright's Chromium (npx playwright install chromium), or set $env:PW_CHANNEL = "msedge"
```

- `tests/test_events.py` covers earnings-date and headline parsing (old and new Yahoo formats), the horizon cap, and best-effort fetching.
- `tests/test_backtest_portfolio_alert.py` checks three things. The backtest signal must match the live rules signal day by day. Portfolio P&L and caps are checked against hand-computed numbers. The alert open/comment/close flow runs against a fake `gh`.
- `tests/test_honesty.py` covers:
  - the Wilson and day-clustered intervals;
  - the earnings-window split;
  - the 12-month track-record window, the archive and the data index;
  - the alert self-test.
- `tests/test_research.py` runs the long-history research on synthetic data (no network): French CSV parsing, a planted effect is found and noise is not, wider intervals for overlapping holds, verdict rules, no look-ahead in the signals, and the report structure.
- `tests/test_v49.py` covers the schedule gate: waiting for the close, weekends and holidays, a skipped day staying done, and retries stopping after 3 attempts. It also checks that the workflow does work only when the gate says so, and covers calibration with day-based shrinking, the small-sample flag, the rules evidence bar, and that ETFs skip the earnings lookup.
- `tests/test_v410.py` covers the paper portfolio fix: caps shared evenly instead of alphabetically, 3 tranches so every day's calls trade, costs on both sides, and the risk metrics against hand-computed numbers.
- `tests/test_desk.py` checks `scripts/desk.py` by hand (beta, one bet from three copies of the market, hedges, caps, repeated tickers as one holding, open calls, attribution) and against `desk.js` through node.
- `tests/check_desk.js` checks the Desk View math on synthetic prices with known answers: beta of a 2x copy, three copies of the market being one bet, a perfect hedge having no risk, and pro-rata sector caps.
- `tests/test_valuation.py` checks the value view by hand: a DCF at terminal growth equals the growing perpetuity, the reverse DCF recovers the growth it was given, debt lowers value one for one, statements in KRW give the same value as in USD, cash burners and ETFs, the cyclical and dilution flags, and statement parsing with a fake yfinance.
- `tests/test_valuation.py` also checks that v4.14 uses 9% whatever the bond yield or beta, and that `r_fixed=None` still gives the old formula.
- `tests/test_value_backtest.py` checks the backtest on synthetic SEC facts: only figures filed before the date count, restatements replace originals only once filed, share classes are summed (and Alphabet-style per-class reporting falls back to net income ÷ diluted EPS), missing data is skipped rather than guessed, and the rank statistics on a perfect signal.
- `tests/test_market_calendar.py` checks the holiday rules against NYSE's published calendars for 2022 and 2024–2027.
- `tests/test_quant_features.py` covers the indicators, the rules baseline, fair scoring, the track record and the confidence cap.
- `tests/test_pipeline.py` runs the whole daily pipeline offline in a temp copy of `data/`, with fake prices and a fake Gemini. It covers:
  - a normal run;
  - a schema rejected with a 400;
  - an overloaded primary model;
  - malformed AI output;
  - a failed batch download;
  - a missing API key;
  - a skipped day;
  - the value view re-priced with the day's close.

  It never touches the network or the real `data/`.
- `tests/check_web.js` checks that:
  - every `data/**/*.json` file is strict JSON;
  - every inline dashboard script is valid JavaScript;
  - the element ids and functions listed in `data/changelog.json` still exist in `index.html` or `js/`;
  - `index.html` loads every `js/*.js` file, and every local script and stylesheet URL carries `?v=<changelog version>` (v4.16).
- `tests/browser_smoke.mjs` (v4.15) opens the real page with the committed `data/` in Chromium, at desktop and phone size, and clicks every tab. It fails on a JavaScript error, a local file that fails to load, a missing or empty tab, a page that scrolls sideways, a Value row whose detail card doesn't open, or a class with no CSS. Outside sites (TradingView, fonts, icons) are blocked, so it doesn't depend on them. CI also rebuilds `assets/app.css` and fails if the committed file is out of date. Since v4.17 it also fails if the page loads any file from another site before a tab is opened.

## Files

| Path | Purpose |
|---|---|
| `scripts/run_protrade.py` | Daily pipeline (Phase 0–6) |
| `scripts/schedule_gate.py` | Is a new trading day due? Shared by the hourly workflow and Phase 0 (standard library only) |
| `scripts/quant_features.py` | Indicators, rules baseline, fair scoring vs SPY, track record, confidence cap and calibration (pure functions, no network/AI) |
| `scripts/events.py` | Next earnings date, recent headlines, earnings-in-horizon confidence cap |
| `scripts/backtest.py` | Historical test of the rules baseline (3-day horizon, vs SPY and always-bull, robustness) |
| `scripts/forward_test.py` | Forward (live) paper test of fixed monthly rule plans vs SPY, `data/forward_test.json` (v4.19) |
| `scripts/dca_plans.py` | Monthly-savings (DCA) plans in baht built on the forward-test plans (v4.20) |
| `scripts/range_study.py`, `scripts/touch_study.py`, `scripts/season_study.py`, `scripts/event_study.py` | Run by hand: the 3-day price range (v4.68, reports v4.69), the chance a shown level is reached (v4.70, support since v4.77 after it passed on 2000-2011), and calendar effects such as the Santa rally (none passed, v4.71), and Fed meetings and the Christmas week (only a narrower Christmas range for single stocks passed, v4.73) |
| `scripts/month_range_study.py` | Run by hand: the 1-month price range (v4.76). Missed its bar on 2021-2026 (76.8% against 77%), then passed on 2000-2011 (81.8%) with nothing refitted |
| `scripts/fund_vix_study.py` | Run by hand: whether the VIX sharpens the 3-day range of funds (no, 2026-12-23) |
| `scripts/month_up_study.py` | Run by hand: how often prices are higher a month later (v4.82: stocks 55-61%, funds 59-67%) |
| `scripts/fund_range_study.py` | Run by hand: the ranges and level chances on 30 funds (v4.81, funds got their own support curve) |
| `scripts/volume_study.py` | Run by hand: whether unusual trading volume calls the next 3 days (no, 2026-12-23) |
| `scripts/report_day_study.py` | Run by hand: the 3-day range by when a report reaches the price (v4.80, loss 4.4% lower on 121 unseen stocks), and why no resistance chance is shown around reports |
| `scripts/oversold_study.py` | Run by hand: oversold stocks against the others on the same day (a real but small bounce, 0.1-0.2% in 3 days, right half the time, v4.79) |
| `scripts/new_names_study.py` | Run by hand: the ranges, level chances and state rates checked on 121 screener stocks no study had used (all ranges and chances held; the state rates were redone, v4.78) |
| `scripts/analyst_study.py` | Run by hand: whether analyst upgrades, downgrades and target changes say where a stock goes in 3 days (no, 2026-12-23) |
| `scripts/model_study.py` | Run by hand: 18 price signals weighed together against the base rate for the 3-day direction (no gain, 2026-12-23) |
| `scripts/shock_study.py` | Run by hand: whether the 3-day range needs changing after an unusually big day or a report (no, 2026-12-23) |
| `scripts/report_time_study.py` | Run by hand: whether a report dated today came out before the open (v4.76) |
| `scripts/base_rate_study.py` | Run by hand: 15-year outside-view study behind `LONG_RUN`, the long/flat rules (v4.18) and `STATE_BASE_RATES` (`--states`, v4.21) |
| `scripts/portfolio.py` → `data/portfolio.json` | Paper portfolio simulation (ATR sizing, 3 daily tranches, ticker/sector/gross caps, costs) and its risk table |
| `scripts/desk.py` | The same desk math for the pipeline's prompts and `meta.book_risk` |
| `index.html`, `js/*.js` | Dashboard. Markup in `index.html`; code in `js/` (v4.16): `core.js` data loading, dates, banners · `shell.js` watchlist, tabs, TradingView · `stats.js` track-record maths · `overview.js`, `value.js`, `research.js`, `score.js` one per tab · `brief.js` the plain-language summaries at the top of Overview and Track Record (v4.22) the per-stock page (v4.23) and the Value tab (v4.24) · `main.js` settings and start-up. Plain scripts sharing one global scope, run in the order `index.html` lists them |
| `desk.js` | Desk View math for the dashboard: returns, correlation, beta, today's book, VaR, independent bets (no DOM; tested with node) |
| `scripts/valuation.py` → `data/fundamentals.json`, `data/valuation.json` | Value-investor view: DCF on owner earnings, reverse DCF, EPV, Graham, quality, margin of safety (weekly workflow `protrade_value.yml`; re-priced daily) |
| `scripts/value_backtest.py` → `data/value_backtest.json` | Point-in-time test of the value method on SEC filings, 2010–2025 (run by hand) |
| `scripts/long_research.py` → `data/research.json` | Long-history pattern tests with a 2005 holdout (monthly workflow `protrade_research.yml`) |
| `scripts/alert.py` | Opens / comments on / closes the `bot-alert` GitHub Issue after each run, also when an ok run reports failed parts (v4.17) |
| `tests/` | Offline tests and dashboard checks (see *Tests*) |
| `assets/app.css` ← `assets/tailwind.in.css`, `tailwind.config.js` | Prebuilt dashboard styles (`npm run build:css`; CI fails if stale) |
| `scripts/vendor_assets.py` → `assets/icons.css`, `assets/fonts.css`, `assets/fonts/` | Phosphor icons cut down to the ones the page uses, and the Inter / JetBrains Mono fonts, served by the site (v4.17; run by hand) |
| `assets/icon*.{svg,png}`, `assets/og.png`, `manifest.webmanifest` | Home-screen icon, app manifest, link-preview card |
| `package.json`, `package-lock.json` | Node tools for the build and browser check only (Tailwind CLI, Playwright); the pipeline doesn't use node |
| `data/watchlist.json` | Tickers, benchmarks, sectors, `tv_exchange` (TradingView exchange per ticker: add one when you add a ticker, or the dashboard's Technical Analysis gauge can't load it), and any one-off market closures. **Must be strict JSON — no trailing commas**, or the daily run crashes. |
| `scripts/market_calendar.py` → `data/market_calendar.json` | NYSE holidays and 1 pm early closes, computed from the exchange's rules for last, this and next year on every run. Nothing to update each December. A closure that isn't a regular holiday (e.g. a national day of mourning) goes in `holidays` in `watchlist.json` and is merged in. |
| `data/config.json` | Strategy parameters and their allowed bounds |
| `data/analysis.json` | Latest per-ticker analysis + market review |
| `data/history/`, `data/prices/` | Monthly history and price snapshots (last 24 months; older months in `data/archive/`) |
| `data/data_index.json` | Which month files exist (read by the dashboard) |
| `data/heartbeat.json` | Last run status (ok / skipped / failed) and `warnings`: parts of the run that failed while the rest went on (v4.17). They also go into `analysis.json` meta, open a `bot-alert` issue, and show as a notice on the dashboard, which also flags any data file older than the analysis |
| `data/lessons.json` | Learned rules and failed-run log |
| `data/changelog.json` | Version history and backlog |

## Dependencies

`requirements.txt` pins exact versions so a new upstream release can't silently break the daily run. To upgrade, change a version, then trigger the workflow manually with `force_run = true` and check it passes.
