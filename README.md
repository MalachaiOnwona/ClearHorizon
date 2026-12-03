# ClearHorizon (V1)

An early-warning civic monitor: it watches official decrees, legislative motions and the
public budget, and alerts a person when a decision threatens their plans, with
actionable next steps. It runs in two modes:

- **replay** walks **Anthony's real 2026 story**: the Beca Generación del Bicentenario 2026
  call that did not open in the spring and opened late with 20 places, as the official
  record stood on any date from December 2025 to today;
- **live** fetches today's publications from the real official channels (El Peruano,
  gob.pe for PRONABEC and MEF, Congreso) and reads those.

Built in Jac: three apps over one shared `core/`.

```
jac.toml            apps: web (server + browser UI), mobile (mobUI), cli
core/graph.jac      nodes + typed edges (User, Topic, GovernmentSource, SourceDocument,
                    Alert, ActionableNextStep, ScanRun) on the public commons (root.shared)
core/replay.jac     the replay set: Anthony's 2026 story (real bills, decree, PRONABEC call)
core/analysis.jac   budget_delta (deterministic) + assess_budget_impact / plan_next_steps (by llm)
core/monitor.jac    HorizonScan + SourceSweep walkers, seeding, fetch_new_documents (live hook),
                    @schedule AutonomousMonitor (6 h)
core/adapters.py    live source adapters: El Peruano, gob.pe (PRONABEC, MEF), Congreso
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

| Replay as of | What the walker finds (rules only) |
|---|---|
| Dec 2025 | Three Beca 18 bills: **WATCH**, 243 days before the Fall 2026 term |
| May 2026 | No call in the usual March–April window, and PL 14569/2025-CR asks for its "ejecución inmediata": **WARNING**, 108 days before the term |
| Sep 2026 | The call opens late with 20 places (150 in 2025): **WARNING**; next step: apply before 13 Nov |

Switch the Monitor page to **Live sources** and press **Run the walker** to fetch and read
today's publications instead. The Alerts page has the same Replay / Live switch.

Command line:

```bash
jac run cli -- scan --as-of 2026-05-15      # replay (default mode)
jac run cli -- scan --mode live             # fetch the official channels, then walk them
jac run cli -- fetch                        # live fetch only: attach new documents, print each one
jac run cli -- docs --live                  # what live documents the graph holds
jac run cli -- alerts                       # alerts, tagged [replay] or [live]
jac run cli -- reset [--live-docs]          # clear alerts and runs (and fetched documents)
python3 -I core/adapters.py                 # hit every channel directly, no graph
```

The CLI works on its own local graph; the web server keeps its own commons, so a live
fetch from the CLI does not show up in the browser (run a live scan there instead).
Phone: `/mobile` in the web app, or `jac run --dev mobile` (browser preview).

On a real phone with Expo Go (phone and laptop on the same Wi-Fi):

```bash
JAC_SERVE_HOST=0.0.0.0 jac run --dev --platform auto mobile   # scan the QR code with Expo Go
JAC_SERVE_HOST=0.0.0.0 jac run --dev --tunnel --platform auto mobile   # if the Wi-Fi blocks device-to-device traffic
```

`[apps.mobile] platform = "web"` in `jac.toml` works around a jac 0.39.1 bug: without it,
the API backend the mobile dev loop spawns starts a second Expo server instead of serving.

## Live sources

`fetch_new_documents` in `core/monitor.jac` calls `fetch_live` in `core/adapters.py` for each
`GovernmentSource` the topic is monitored by, with the topic's watch keywords:

| Source (kind) | Channels | What is kept |
|---|---|---|
| Public budget (`budget`) | Congreso bills API · gob.pe/mef norms · El Peruano | the annual budget bill and law, supplementary credits, and partida transfers that name PRONABEC or come from Education/Economy |
| State decrees (`decree`) | El Peruano gazette search · gob.pe/pronabec norms | norms whose summary names the programme or its agency (calls, results, regulations); routine appointments and travel are dropped |
| Legislative motions (`motion`) | Congreso bills API (2021–26 and 2026–31 periods) | bills whose title names the programme |

Each fetched publication becomes a `SourceDocument` with `provenance = "live"`, its legal
identifier (`ref`), title, publication date, fiscal year, summary (`excerpt`), the channel and a
link to the official page. Its `id` is a hash of the normalised identifier, and a document is
only attached when neither its id nor its URL is already on the graph, so the six-hourly scan
and repeated fetches never duplicate nodes; alerts are deduplicated by fingerprint per mode.

Every request has a timeout (`CLEARHORIZON_FETCH_TIMEOUT`, default 20 s), a browser
User-Agent and one retry. A channel that is down, slow or has changed its page layout is
reported in the walker's step feed and the scan record, and the rest of the scan goes on.

A scan never mixes the two sets: replay reads only replay documents, live only live ones
(the newest 8 per source, within `CLEARHORIZON_LOOKBACK_DAYS`, default 365), and each alert
records the mode it was raised in.

| Setting (env or `.env`) | Default | |
|---|---|---|
| `CLEARHORIZON_MONITOR_MODE` | `live` | what the 6-hour schedule runs: `live`, `replay` or `off` |
| `CLEARHORIZON_FETCH_TIMEOUT` | `20` | seconds per request |
| `CLEARHORIZON_LOOKBACK_DAYS` | `365` | oldest publication a live fetch keeps |
| `CLEARHORIZON_PER_QUERY` | `10` | documents kept per query and channel |
| `CLEARHORIZON_CONGRESO_PERIODS` | `2026,2021` | congressional periods searched |
| `CLEARHORIZON_USER_AGENT` | a desktop Chrome UA | User-Agent sent to the portals |

## Autonomy

`AutonomousMonitor` in `core/monitor.jac` is a `@schedule(trigger=ScheduleTrigger.STATIC, interval=21600)`
walker: the server runs a full scan every six hours (ticks on 00/06/12/18 UTC), in live mode by
default (`CLEARHORIZON_MONITOR_MODE`), and open screens watch it live. Set it to `off` before a
presentation if a tick could interrupt the replay demo. Static schedules are discovered from the entry module's members, so it is imported in
`web/main.jac`. They run as the internal `__system__` user, which is why the commons archetypes declare
`__jac_access__` (WRITE): otherwise what the scheduler writes would be invisible to anonymous viewers.

## Contributing

Contributions are welcome. [CONTRIBUTING.md](CONTRIBUTING.md) explains how the project is
organised, which kind of change goes where (most new topics need no code; a new website
needs an adapter), and how to open a pull request.

## Caveats

- **Replay documents are real, summarised.** The bills, the decree and the PRONABEC call are real
  publications with their official links; their short Spanish excerpts are written for the replay
  (`provenance = "replay"`). One step is illustrative and labelled so: the March–April window
  passing with no call, which is an absence rather than a document. The 2025 figure of 150 places
  comes from the person's account and has not been checked against an official 2025 document.
- **Live fetching is active, but live documents carry no budget figures.** The live documents are
  real publications, but no channel publishes a programme's budget line in a form the adapters can
  parse (MEF's Consulta Amigable is an interactive form app), so they have `amount_pen = -1`. The
  deterministic budget-drop rule therefore never fires in live mode: a live alert is raised only by
  the model reading the documents' text (needs `ANTHROPIC_API_KEY`); with rules only, a live scan
  reports what it read and ends clear.
- **The adapters scrape public pages.** El Peruano is read through its search page's data route,
  gob.pe through its HTML listings and Congreso through the JSON API its portal uses. None of
  these is a documented, versioned API: a redesign can break an adapter. It then fails cleanly
  (reported, scan continues), and the fix belongs in `core/adapters.py`.
- **The demo persona is Anthony's 2026 plan.** `USER_SEED` in `core/replay.jac` is seeded once, on
  an empty graph; edit the plan on the Watches page instead. The replay watch is paused, so live
  scans skip it; create a separate watch on the Watches page for live alerts.
- Endpoints are `def:pub` on the shared graph (one demo persona). Per-user watches are a `def:protect` change.
