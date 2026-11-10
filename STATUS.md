# Status

*Updated 2026-11-10 by the build agent. Resume with `claude --continue`.*

## Done

- **Workspace** (Jac 0.38.3, diffwalker layout): `web` (web-app) and `cli` apps over `core/`; `[scale.scheduler]` with APScheduler; model `anthropic/claude-haiku-5-5` set in `jac.toml`; `.env` loaded by `core/env.jac`; `.env.example` and `.gitignore` in place.
- **Graph:** Hub → Source → Document → Topic (shared, `root.shared`); User → Watch → Topic, plus Alert → Document (per user). Alerts are granted to their owner only.
- **Pipeline:** walker chain `FetchSources → ParseDocs → ClassifyDocs → DispatchAlerts`, every 6 h (`PipelineTick`, cron, system user) and on "Check sources now". Scheduled runs sweep all known signals, so missed deliveries catch up.
- **Adapters** (ADAPTERS.md): `mef-budget` (Consulta Amigable PIA plus budget-law PDFs), `elperuano` (Normas Legales and Extraordinaria), `congreso` (bill API). Failures go on the Source and the Sources page; nothing is invented. Docs without an official URL are dropped, and alerts without one are refused.
- **Backtest:** `jac run cli backtest`. Rules were fixed and committed in BACKTEST_RULES.md before any replay.
- **Eval harness:** `jac run cli eval`, verified rows only. `LABELING.md`, a template, and a collector script.
- **Web UI:** sign-in, alerts feed with official-source links, alert detail with budget lines, watches, sources (errors shown as-is), replay button.
- **README:** a fresh clone reached its first alert in about 1 minute on a machine with `jac`.
- **Tests:** `jac test -d tests` (52) and `jac test core/pipeline/diff.jac core/pipeline/classify.jac` (15) all pass. No real model calls. `jac check` passes (warnings only).

## Waiting on the project owner

1. **Verify the eval labels.** `eval/labels.csv` is drafted (`labeled_by=draft`, `verified` blank). No eval has been run, baseline or `--llm`. Follow eval/LABELING.md and set `verified=yes` on rows you've checked.
2. **Backtest mapping decision.** See BACKTEST_RULES.md, "Open issue". The fixed mapping (activity 5004963) probably isn't the scholarship's line. Its own line, finalidad 0303726 (ex Beca Presidente de la República), grew +4.1% in FY2026. With that mapping, the FY2026 cycle fails under the unchanged rules. The backtest currently passes and prints a warning.
3. **API key.** `.env` doesn't exist yet, so the one allowed smoke test (`jac run cli smoke-llm`) hasn't run.

## Next steps

- After the key is added: run `jac run cli smoke-llm` once (one call) and report usage.
- After labels are verified: `jac run cli eval` (baseline). Then ask the owner before `jac run cli eval --llm --yes`. Run it once and report accuracy plus calls and tokens. If it scores below 80%, report the misclassifications and propose prompt fixes, but don't re-run.
- Apply the mapping decision in its own commit and report the backtest before and after.

## Known gaps

- `jac browse` couldn't run here: no Chrome or Chromium in WSL. Downloading Chrome for Testing was blocked, and Windows Chrome wouldn't start. The UI was checked through the API, a production build (`jac build web`), and a fresh-clone run, but not by clicking through a browser. To check it: install Chromium (or set `JACBROWSER_CHROME`), then `jac browse open localhost:8000`.
- `jac run web` serves in dev mode (HMR) even with `--no-dev`, and ignores `--port` when the port is taken.
