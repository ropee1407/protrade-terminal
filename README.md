# ProTrade | 6-in-1 Self-Evolving Quant Terminal (GitHub Edition v4.2.1)

ระบบวิเคราะห์หุ้นอเมริกาและพอร์ตจำลองแบบอัตโนมัติ 100% บน **GitHub Actions + GitHub Pages** (โหมด Macro 1 + Micro 4 พร้อม Auto-Fallback)

> Simulated portfolio only — not investment advice.

## How it works

1. **`.github/workflows/protrade_daily.yml`** runs `scripts/run_protrade.py` at 22:00 UTC, Monday–Friday (after the US close), or on demand from the Actions tab.
2. The script pulls prices with `yfinance`, computes indicators, asks Gemini for a macro review + 4 micro batches, and writes JSON into `data/`.
3. The workflow commits the updated `data/` back to `main`.
4. **`index.html`** (served by GitHub Pages) reads those JSON files and renders the terminal. `protrade_terminal.html` only redirects to `index.html`.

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
| `GEMINI_FALLBACK_MODELS` | `gemini-3-flash,gemini-4-hydrogen,gemini-3.5-flash-lite` | Tried in order if the primary fails |
| `FORCE_RUN` | `false` | Re-run even if today's trading day is already done |
| `USE_SEARCH` | `false` | Enable Gemini search grounding |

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

## Files

| Path | Purpose |
|---|---|
| `scripts/run_protrade.py` | Daily pipeline (Phase 0–6) |
| `data/watchlist.json` | Tickers, benchmarks, sectors, NYSE holidays and half days. **Must be strict JSON — no trailing commas**, or the daily run crashes. Add the next year's holidays each December. |
| `data/config.json` | Strategy parameters and their allowed bounds |
| `data/analysis.json` | Latest per-ticker analysis + market review |
| `data/history/`, `data/prices/` | Monthly history and price snapshots |
| `data/heartbeat.json` | Last run status (ok / skipped / failed) |
| `data/lessons.json` | Learned rules and failed-run log |
| `data/changelog.json` | Version history and backlog |

## Dependencies

`requirements.txt` pins exact versions so a new upstream release can't silently break the daily run. To upgrade, change a version, then trigger the workflow manually with `force_run = true` and check it passes.
