# ProTrade | 6-in-1 Self-Evolving Quant Terminal (GitHub Edition v4.8.2)

[![Tests](https://github.com/ropee1407/protrade-terminal/actions/workflows/tests.yml/badge.svg)](https://github.com/ropee1407/protrade-terminal/actions/workflows/tests.yml)

ระบบวิเคราะห์หุ้นอเมริกาและพอร์ตจำลองแบบอัตโนมัติ 100% บน **GitHub Actions + GitHub Pages** (โหมด Macro 1 + Micro 4 พร้อม Auto-Fallback)

> Simulated portfolio only — not investment advice.

## How it works

1. **`.github/workflows/protrade_daily.yml`** runs `scripts/run_protrade.py` at 22:23 UTC, Monday–Friday (after the US close), with a backup run at 02:07 UTC Tuesday–Saturday (09:07 Bangkok). GitHub often starts scheduled runs hours late; whichever runs first does the trading day and the other stops at Phase 0 without using Gemini, or on demand from the Actions tab.
2. The script pulls 1 year of prices with `yfinance`, computes multi-timeframe indicators and a rules baseline (`scripts/quant_features.py`), scores past calls, then asks Gemini for a macro review + 4 micro batches and writes JSON into `data/`.
3. The workflow commits the updated `data/` back to `main`.
4. **`index.html`** (served by GitHub Pages) reads those JSON files and renders the terminal. `protrade_terminal.html` only redirects to `index.html`.

## How the analysis keeps itself honest (v4.3–v4.8)

- **Indicators beyond one day:** 1/5/20/60-day returns, relative strength vs SPY, distance from SMA20/50/200 in ATR, Bollinger %B, MACD histogram, 20-day volatility, distance from the 1-year high/low.
- **Rules baseline:** a fixed SMA20/50 trend + RSI rule (`quant_signal`). Its call is stored next to every AI call (`quant_bias`), and the AI must explain itself when it disagrees.
- **Track record feedback:** before each run the pipeline scores past calls. It compares AI directional accuracy with always-bull and with the rules baseline, checks hit rate by confidence bucket, and measures how often the AI just followed the last daily candle. All of that goes into the prompts.
- **Confidence cap:** after 20 or more resolved directional calls, AI confidence is capped at its real directional hit rate + 15pp (between 55 and 90). The uncapped value is kept in `confidence_raw`.
- **Fair score vs SPY (v4.4):** a call is also scored by how much it actually made, not only whether the direction was right. Each resolved call gets `ret_pct`, `spy_ret_pct` and `excess_pct` (return minus SPY over the same days). A bear call earns the opposite sign. AI, always-bull and the rules baseline are compared on average excess return and on how often they beat holding SPY (`meta.track_record.fair_vs_spy`).
- **Structured AI output (v4.4):** Gemini is asked for JSON that matches a schema (`MACRO_SCHEMA`, `micro_schema`), so replies can't come back half-formed. If a model rejects the schema (HTTP 400), the same model is retried in free-text mode, and that text is parsed as before. Search grounding can't be combined with schema mode, so `USE_SEARCH=true` uses free text.
- **Known events instead of AI web search (v4.5):** `scripts/events.py` gives the AI fixed inputs from Yahoo Finance:
  - each stock's next earnings date;
  - up to 5 headlines per ticker from the last 4 days;
  - SPY/QQQ headlines for the macro desk.

  If an earnings report falls inside a call's horizon, confidence is capped at 60 and the risk is listed. The call is then tagged `earnings_in_window` in history, so its accuracy can be measured separately. Everything the AI was shown is saved in `analysis.json` and shown on the dashboard. Set `FETCH_EVENTS=false` to turn this off.
- **Rules backtest (v4.6):** `scripts/backtest.py` rebuilds the rules signal for every past day of the 2-year price history, using the same math as the live pipeline. It scores each signal over 3 trading days against SPY and against always-bull on the same days. A robustness check drops the two best tickers. The summary goes to the AI as `rules_backtest_3d` (macro and per ticker).
- **Paper portfolio (v4.6):** `scripts/portfolio.py` turns calls into a simulated $100k portfolio:
  - position size is 1% of equity per 1 ATR, capped at 15% per ticker, 40% per sector and 100% gross;
  - bull calls go long and bear calls go short;
  - there are no costs or stops.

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
- **Dashboard:** *Overview* (all tickers, sortable, heat-mapped) and *Track Record & Risk*:
  - filters by period and model;
  - 95% intervals and a skill-or-luck box;
  - the earnings-window split;
  - paper portfolio and backtest equity curves (watchlist or the 40 large caps);
  - AI vs baselines, calibration, per-ticker accuracy and recent results.

  *Long-term Research* shows the pattern tests: discovery vs holdout vs last 10 years with 95% intervals, decades, and whether each signal is on today.

  Wide tables scroll sideways on phones.

## Setup (fork / new repo)

1. **Add the API key:** Settings → Secrets and variables → Actions → New repository secret → name `GEMINI_API_KEY`.
2. **Allow the workflow to push:** Settings → Actions → General → Workflow permissions → *Read and write permissions*.
3. **Enable Pages:** Settings → Pages → Deploy from a branch → `main` / `/ (root)`.
4. **First run:** Actions → *ProTrade Daily Autonomous Quant Run* → Run workflow → `force_run = true`.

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

## Tests

`.github/workflows/tests.yml` runs on every push and pull request. Run the same checks locally:

```powershell
pip install -r requirements.txt -r requirements-dev.txt
python -m pytest -q
node tests/check_web.js
```

- `tests/test_events.py` covers earnings-date and headline parsing (old and new Yahoo formats), the horizon cap, and best-effort fetching.
- `tests/test_backtest_portfolio_alert.py` checks three things. The backtest signal must match the live rules signal day by day. Portfolio P&L and caps are checked against hand-computed numbers. The alert open/comment/close flow runs against a fake `gh`.
- `tests/test_honesty.py` covers:
  - the Wilson and day-clustered intervals;
  - the earnings-window split;
  - the 12-month track-record window, the archive and the data index;
  - the alert self-test.
- `tests/test_research.py` runs the long-history research on synthetic data (no network): French CSV parsing, a planted effect is found and noise is not, wider intervals for overlapping holds, verdict rules, no look-ahead in the signals, and the report structure.
- `tests/test_market_calendar.py` checks the holiday rules against NYSE's published calendars for 2022 and 2024–2027.
- `tests/test_quant_features.py` covers the indicators, the rules baseline, fair scoring, the track record and the confidence cap.
- `tests/test_pipeline.py` runs the whole daily pipeline offline in a temp copy of `data/`, with fake prices and a fake Gemini. It covers:
  - a normal run;
  - a schema rejected with a 400;
  - an overloaded primary model;
  - malformed AI output;
  - a failed batch download;
  - a missing API key;
  - a skipped day.

  It never touches the network or the real `data/`.
- `tests/check_web.js` checks that:
  - every `data/**/*.json` file is strict JSON;
  - every inline dashboard script is valid JavaScript;
  - the element ids and functions listed in `data/changelog.json` still exist.

## Files

| Path | Purpose |
|---|---|
| `scripts/run_protrade.py` | Daily pipeline (Phase 0–6) |
| `scripts/quant_features.py` | Indicators, rules baseline, fair scoring vs SPY, track record, confidence cap (pure functions, no network/AI) |
| `scripts/events.py` | Next earnings date, recent headlines, earnings-in-horizon confidence cap |
| `scripts/backtest.py` | Historical test of the rules baseline (3-day horizon, vs SPY and always-bull, robustness) |
| `scripts/portfolio.py` → `data/portfolio.json` | Paper portfolio simulation (ATR sizing, ticker/sector/gross caps) |
| `scripts/long_research.py` → `data/research.json` | Long-history pattern tests with a 2005 holdout (monthly workflow `protrade_research.yml`) |
| `scripts/alert.py` | Opens / comments on / closes the `bot-alert` GitHub Issue after each run |
| `tests/` | Offline tests and dashboard checks (see *Tests*) |
| `data/watchlist.json` | Tickers, benchmarks, sectors, `tv_exchange` (TradingView exchange per ticker: add one when you add a ticker, or the dashboard's Technical Analysis gauge can't load it), and any one-off market closures. **Must be strict JSON — no trailing commas**, or the daily run crashes. |
| `scripts/market_calendar.py` → `data/market_calendar.json` | NYSE holidays and 1 pm early closes, computed from the exchange's rules for last, this and next year on every run. Nothing to update each December. A closure that isn't a regular holiday (e.g. a national day of mourning) goes in `holidays` in `watchlist.json` and is merged in. |
| `data/config.json` | Strategy parameters and their allowed bounds |
| `data/analysis.json` | Latest per-ticker analysis + market review |
| `data/history/`, `data/prices/` | Monthly history and price snapshots (last 24 months; older months in `data/archive/`) |
| `data/data_index.json` | Which month files exist (read by the dashboard) |
| `data/heartbeat.json` | Last run status (ok / skipped / failed) |
| `data/lessons.json` | Learned rules and failed-run log |
| `data/changelog.json` | Version history and backlog |

## Dependencies

`requirements.txt` pins exact versions so a new upstream release can't silently break the daily run. To upgrade, change a version, then trigger the workflow manually with `force_run = true` and check it passes.
