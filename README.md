# ClearHorizon (V1)

An early-warning civic monitor: it watches official decrees, legislative motions and the
public budget, and alerts a person when a decision threatens their plans, with
actionable next steps. V1 replays **the Anthony case**, the 2025 omission of PRONABEC's
Beca Generación del Bicentenario funding.

Built in Jac on diffwalker's layout: three apps over one shared `core/`.

```
jac.toml            apps: web (server + browser UI), mobile (mobUI), cli
core/graph.jac      nodes + typed edges (User, Topic, GovernmentSource, SourceDocument,
                    Alert, ActionableNextStep, ScanRun) on the public commons (root.shared)
core/replay.jac     the historical replay set for the Anthony case
core/analysis.jac   budget_delta (deterministic) + assess_budget_impact / plan_next_steps (by llm)
core/monitor.jac    HorizonScan + SourceSweep walkers, seeding, @schedule AutonomousMonitor (6 h)
core/live.jac       in-process event bus: each node the walker enters is emitted
core/api.jac        def:pub endpoints, including the `live` SSE stream
core/site/          web UI: live walker graph, step feed, alerts, phone preview
core/native/        the mobUI phone app (also embedded at /mobile)
cli/main.jac        the same walker in a terminal
```

## Run

```bash
jac install
echo 'ANTHROPIC_API_KEY=sk-ant-...' > .env     # optional: without it the rules-only analysis runs
jac run web                                     # App: http://localhost:8000  (API on :8001)
```

`jac start` was removed from this Jac version (0.39.1); `jac run web` (or
`jac run --serve`) is its replacement.

Open the Monitor page, pick a replay date and press **Run the walker**:

| Replay as of | What the walker finds |
|---|---|
| Jun 2024 | No FY2025 budget yet: clear |
| Sep 2024 | 2025 budget bill has no new-award line: **CRITICAL**, 191 days before the call was due to open |
| Dec 2024 | Enacted law confirms it |

Command line: `jac run cli -- scan --as-of 2024-09-05` · `jac run cli -- alerts` · `jac run cli -- reset`.
Phone: `/mobile` in the web app, or `jac run --dev --platform web mobile`.

## Autonomy

`AutonomousMonitor` in `core/monitor.jac` is a `@schedule(trigger=ScheduleTrigger.STATIC, interval=21600)`
walker: the server runs a full scan every six hours (ticks on 00/06/12/18 UTC), and open screens
watch it live. Static schedules are discovered from the entry module's members, so it is imported in
`web/main.jac`. They run as the internal `__system__` user, which is why the commons archetypes declare
`__jac_access__` (WRITE): otherwise what the scheduler writes would be invisible to anonymous viewers.

## Caveats

- Replay soles figures and several document details are **illustrative** reconstructions
  (`provenance = "replay"`); the named instruments (Ley N° 31953, Ley N° 32185) and the portals
  linked are the real channels. Verify the figures against MEF Consulta Amigable before quoting them.
- `fetch_new_documents` in `core/monitor.jac` is the hook for live source adapters (El Peruano, MEF,
  Congreso); V1 ships none.
- Endpoints are `def:pub` on the shared graph (one demo persona). Per-user watches are a `def:protect` change.
