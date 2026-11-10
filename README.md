# ClearHorizon

ClearHorizon watches official Peruvian sources and alerts you when something affecting a program you depend on changes. Every alert links to the official document it came from.

It was built for people planning around government programs, starting with PRONABEC's **Beca Generación del Bicentenario**, the government-funded scholarship for master's and doctoral studies at top-ranked universities abroad. In the FY2026 budget cycle, funding for a new 2026 call was not provided. No call opened in early 2026, and applicants learned about it from the press.

It reads three sources:

| Source | What ClearHorizon reads | How it signals |
|---|---|---|
| **MEF** (Ministerio de Economía y Finanzas) | Opening budget (PIA) per line item from Consulta Amigable; the annual Ley de Presupuesto | Deterministic year-over-year rules: cuts, omissions, missing budget-law authorizations |
| **El Peruano** (official gazette) | Daily Normas Legales and Edición Extraordinaria | Keyword or model classifier |
| **Congreso** (bill tracker) | Bills about scholarships, with their status | Keyword or model classifier |

The pipeline runs **every 6 hours** and whenever you press **Check sources now**. A web app, a CLI and the pipeline share one Jac codebase.

## Quick start: install to first alert (about 5 minutes)

On a machine that already had `jac`, a fresh clone reached its first alert in about one minute.

You need [Jac](https://jaclang.org) **0.38.3**, a native binary with no Python setup:

```bash
curl -fsSL https://raw.githubusercontent.com/jaseci-labs/jaseci/main/scripts/install.sh | bash -s -- --version 0.38.3
```

Then:

```bash
git clone <this repo> ClearHorizon && cd ClearHorizon
cp .env.example .env        # optional: add ANTHROPIC_API_KEY for the model classifier
jac install                 # Python + npm dependencies into .jac/ (about 1 minute)
jac run web                 # first start compiles the app (about 1 minute)
```

1. Open the **App** URL it prints, usually **http://localhost:8000**. The **API** URL is printed too, usually :8001. Both move to the next free port if those are taken.
2. **Create an account** with any email and an 8+ character password.
3. On **Watches**, press **Watch** next to *Beca Generación del Bicentenario (PRONABEC)*.
4. On **Alerts**, choose one of these:
   - **Replay the 2026 scholarship case.** This replays recorded official documents (fixtures) from the FY2026 budget cycle and gives you an alert right away, badged *historical replay (fixtures)*. Click it to see the budget lines and the **Official source ↗** link.
   - **Check sources now.** This reads MEF, El Peruano and Congress live (1–3 minutes on the first run) and gives you alerts for whatever is current.

Without an API key everything works, and gazette notices and bills are classified with keywords. With a key, they're classified by the model set in `jac.toml` (`anthropic/claude-haiku-5-5`), with each document's answer cached.

### From the terminal

```bash
jac run cli login --register --email you@example.com   # against the running server
jac run cli alerts                                     # your alerts, each with its official URL
jac run cli check                                      # fetch every source once, in-process; print new signals
jac run cli sources | topics
```

## Backtest

```bash
jac run cli backtest          # or --json, --cycle fy2026 | fy2025-control
```

The backtest replays recorded official documents (`fixtures/mef-budget/`) in publication order through the real pipeline, with a simulated clock. The rules were fixed in **[BACKTEST_RULES.md](BACKTEST_RULES.md)** before any replay.

- **fy2026:** a funding-risk alert must fire before the expected opening of the 2026 call (5 March 2026, the anniversary of the 2025 call's bases).
- **fy2025-control** (negative control): the 2025 call did open, so no funding-risk alert may fire.

For each alert it prints the signal, the date raised, the days before the expected opening, and the official URL.

**Current result, with an important caveat.** Both cycles pass. FY2026 raises a medium `budget_cut` (−5.6%) on 1 Jan 2026, 63 days before the expected opening, and the control is clean. However, after the rules were fixed, MEF's open data showed that the line the rules map to (special-modality scholarships) is probably **not** this scholarship's line. The scholarship's own line, *Beca Presidente de la República* (its former name), grew +4.1% in FY2026. With the correct mapping the FY2026 cycle would **fail**: the public opening budget doesn't show the missing money for a new call. The evidence is in BACKTEST_RULES.md, under "Open issue", and the backtest prints this warning. The mapping change is pending the project owner's decision.

## Eval

```bash
jac run cli eval              # keyword baseline, no API key
jac run cli eval --llm --yes  # model classifier (cached per document)
```

The eval set is `eval/labels.csv`: hand-labeled official documents (gazette norms and bills) recorded in `eval/docs/`. It reports label accuracy, per-class precision and recall, a confusion matrix, and misclassified documents. **Only rows marked `verified=yes` count.** See [eval/LABELING.md](eval/LABELING.md) for label definitions and how to verify, and [eval/README.md](eval/README.md) for the integrity rules (no tuning on the eval set).

## How it works

```
                 every 6 h (PipelineTick, system user)  ·  "Check sources now" (signed-in user)
                                         │
 root.shared ── Hub ──> Source ──Published──> Document ──About{signal}──> Topic <── Hub
                          ▲  fetch → parse         classify (rules / keywords / model)
                          │
              adapters: mef-budget · elperuano · congreso      (core/adapters/, ADAPTERS.md)

 each user's root ── User ──Follows──> Watch ──WatchesTopic──> Topic
                                         └──Raised──> Alert ──CausedBy──> Document (official URL)
```

- **Pipeline:** `core/pipeline/run.jac` chains four walkers, `FetchSources → ParseDocs → ClassifyDocs → DispatchAlerts`.
  - Documents are content-addressed, so nothing is stored twice.
  - A source failure is recorded on the Source and shown on the **Sources** page, never filled in.
  - A document without an official URL is dropped, and no alert is created without one.
- **Rules:** `core/pipeline/diff.jac` (budget lines year over year; budget-law authorizations).
- **Classifier:** `core/pipeline/classify.jac`. The keyword baseline always runs. The model (`by llm()`, Haiku) is called only when the keyword prefilter matches, and its answers are cached in `.cache/classify/` by document id.
- **Scheduling:** `@schedule` with `[scale.scheduler]` (APScheduler), cron `0 */6 * * *` UTC. Override it with `CLEARHORIZON_CRON` for testing.
- **Users:** each account's watches and alerts live on its own root. The scheduled run fans alerts out to every user and grants each alert to its owner only.

| Path | What |
|---|---|
| `core/adapters/` | source adapters, the `SourceAdapter` interface, the registry |
| `core/pipeline/` | walkers, rules, classifier |
| `core/topics.jac` | watchable topics (keywords, budget lines, law terms) |
| `core/api.jac` | HTTP endpoints and the scheduled walker |
| `core/backtest.jac`, `core/eval.jac` | backtest and eval |
| `core/site/`, `web/pages/` | web UI |
| `cli/` | command line |
| `fixtures/` | recorded official documents (FIXTURES: never live data) |
| `eval/` | eval set and labeling guide |

## Configuration

| Variable | Default | Meaning |
|---|---|---|
| `ANTHROPIC_API_KEY` | none | enables the model classifier |
| `CLEARHORIZON_LLM` | `on` | `off` forces keywords only (no API calls) |
| `BYLLM_DEFAULT_MODEL` | from `jac.toml` | override the model for one shell |
| `CLEARHORIZON_CRON` | `0 */6 * * *` | pipeline schedule (UTC) |
| `CLEARHORIZON_URL` | `http://localhost:8001` | server API for `cli login` and `cli alerts` |

Secrets go in `.env` (gitignored) or the environment, never in code.

## Tests

```bash
jac check          # whole workspace
jac test tests/    # adapters (on fixtures), rules, pipeline, classifier (MockLLM), backtest, eval metrics
jac test core/pipeline/diff.jac core/pipeline/classify.jac
```

No test calls a real model.

## Limitations

- **Budget granularity.** Consulta Amigable stops at activity level, and the scholarship has no activity of its own (see the backtest caveat). The finer META level is only in MEF's 9–10 GB open-data files (`scripts/mef_opendata.jac`), which are not polled.
- **Opening budget, not new-call money.** The opening budget (PIA) doesn't separate money for continuing scholars from money for a new call, which is where the FY2026 shortfall was.
- **Keyword noise.** The keyword classifier labels any bill that mentions a watched topic as `bill_progress`, including old ones on the first run.
- **Fragile sources.** El Peruano's and Congress's page formats are not documented APIs. When they change, the adapters fail loudly (the error shows on the Sources page) rather than guessing.
- **Not advice.** Alerts are pointers to official documents, not legal or financial advice.
