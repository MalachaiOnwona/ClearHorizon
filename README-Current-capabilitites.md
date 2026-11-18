ClearHorizon is a working **demo-grade civic monitor**. It shows one pre-loaded person and one scholarship watch, scans official sources (from a historical replay or live from today's portals), raises alerts with next steps, and animates the whole process. One gap first: **there is no way to set up watches yet.** The person, the topic and its keywords come from `core/replay.jac` and are loaded once.

## 1. Core features and user flows

### Web UI (`jac run web` → http://localhost:8000)

**Monitor page** (the main demo screen)
- **Header:** Anthony's plan, the watched topic (Beca Generación del Bicentenario 2025) and a status chip (CLEAR / WATCH / WARNING / CRITICAL).
- **Mode switch:** *Replay 2024-25* or *Live sources*.
  - Replay shows date chips (Jun 2024, Sep 2024, Dec 2024, May 2025, Today), each with a short note.
  - Live shows how many real documents are in the graph.
- **Controls:**
  - a walker pace slider (seconds per node)
  - a "by llm" checkbox (it says "no key: rules" when there's no API key)
  - **Reset replay**
  - **Run the walker**
- **Live walk graph:** columns from System → User → Topic → Sources → Publications → Alert → Next steps. The node the walker is on lights up, visited nodes are marked, and documents not yet published on the replay date show as skipped.
- **Walker steps feed:** a running narration ("Reading public budget…", "Budget diff: FY2024 S/140M → FY2025 S/0 (-100%)", "CRITICAL: …").
- **Autonomous monitor panel:** time until the next 6-hour run, when the last scheduled run happened, the scheduled mode, and the scan count.
- **Latest alert card,** compact version.

**Alerts page**
- A Replay / Live switch.
- Full alert cards with:
  - the headline and a plain-language summary
  - evidence bullets
  - links to the official sources
  - next steps you can **check off** (saved on the server and updated on every open screen)
- **Scan history** table: time, trigger (manual / cli / schedule), mode, as-of date, steps, alerts, and who did the analysis (llm or rules).

**Mobile page** (`/mobile`): an embedded preview of the phone app.

### Phone app (`jac run --dev --platform web mobile`, or the `/mobile` preview)
- The same server and data in a phone layout: plan, status, alerts and next steps.
- You can run a scan (fixed pace, AI on), follow its progress, and check off steps.
- It's **replay-only**. I didn't add the live switch to the phone app.

### CLI (`jac run cli -- <command>`)
| Command                                                           | What it does                                                                           |
| ----------------------------------------------------------------- | -------------------------------------------------------------------------------------- |
| `scan [--as-of DATE] [--mode replay\|live] [--no-llm] [--pace N]` | Runs the walker and prints each step with icons and colors                             |
| `fetch`                                                           | Live fetch only: attaches new real documents and prints each one with its link         |
| `docs [--live]`                                                   | Lists the documents in the graph                                                       |
| `alerts`                                                          | Lists alerts (tagged `[replay]` or `[live]`) with summary, evidence, sources and steps |
| `reset [--live-docs]`                                             | Clears alerts and scan history (and optionally the fetched documents)                  |
| `replay`                                                          | Lists the replay dates                                                                 |

The CLI uses **its own local graph**, separate from the web server's.

## 2. Backend and analysis pipeline

**The graph** (`core/graph.jac`)
```
Root → User → Topic → GovernmentSource → SourceDocument
                 └→ Alert → ActionableNextStep,  Alert → User (Notifies)
Root → ScanRun (history)
```
- Everything sits in one shared public space (`root.shared`), so the browser, phone, CLI and scheduler all see the same data.
- Every node and edge is open to all callers, and all endpoints are `def:pub` (no login).

**The walkers** (`core/monitor.jac`)
- **`HorizonScan`:**
  1. Root: logs a ScanRun.
  2. User: reads the plan.
  3. Topic: sends out `SourceSweep`, then analyzes what it collected.
  4. Creates or refreshes an Alert, then the next steps.
  5. Back to User: "delivered".
- **`SourceSweep`:** visits each source. In live mode it fetches new documents first. It then reads each document, or skips it if it wasn't published yet as of the scan date.
- **One scan at a time:** a lock enforces this, and a second request gets "busy".
- **Live streaming:** every step is sent to an in-process event bus (`core/live.jac`). Screens follow it over a live stream; the phone checks for updates instead. Because the bus lives inside the process, the server is pinned to **one worker**.

**Scheduled monitor**
- `AutonomousMonitor` is an `@schedule` walker that runs every 6 hours (00/06/12/18 UTC).
- It runs in `CLEARHORIZON_MONITOR_MODE`: `live` by default, or `replay` / `off`.
- It's wrapped so an error can't stop it.

**Analysis** (`core/analysis.jac`), two layers:
1. **`budget_delta` (fixed rules):** compares the program's budget line for the watched year against the latest earlier year and computes the % change.
   - Line missing (S/ 0) → **CRITICAL**
   - Cut of 30% or more → WARNING
   - Any smaller cut → WATCH
2. **AI assessment (`by llm`, Claude Sonnet):** `assess_budget_impact` reads the documents and the delta and writes the headline, summary, evidence and risk level. `plan_next_steps` writes 4–6 next steps.
   - The rules' risk is a **floor**: the AI can raise the risk level but never lower it.
   - Without an API key, or if the AI call fails, the system falls back to rules: a rule-written alert plus a fixed list of 5 Peru-specific steps (a transparency request under Ley 27806, the budget committee, the Defensoría, university funding, deferral).

**Avoiding repeat alerts:** an alert's fingerprint is mode + topic + risk level + budget reference. Seeing the same evidence again refreshes the existing alert instead of creating a new one.

## 3. Live vs. replay data

|                               | Replay                                                    | Live                                                                                                                    |
| ----------------------------- | --------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------- |
| Data                          | 7 hand-written documents (2023–2025) in `core/replay.jac` | Real publications fetched by `core/adapters.py`                                                                         |
| Sources                       | Fixed                                                     | **El Peruano** (gazette search), **gob.pe** (PRONABEC and MEF norms), **Congreso** (bills API), all working as of today |
| Budget figures                | Yes, but illustrative                                     | **None** (amount = −1)                                                                                                  |
| Can raise CRITICAL from rules | Yes (Sep 2024 → CRITICAL, 191 days before the call)       | No; only the AI can raise a live alert                                                                                  |
| Duplicates                    | n/a                                                       | Stable IDs plus URL check: a second fetch gives "11 matching, 0 new"                                                    |
| Failures                      | n/a                                                       | 20 s timeout, one retry; a failing source is reported and the scan continues                                            |

**Not live at all:** MEF Consulta Amigable (the real budget-execution figures). It's an interactive form app with nothing the adapters can parse.

**How to test right now:**
```bash
# Replay: the presentation storyline
jac run cli -- reset
jac run cli -- scan --as-of 2024-06-30 --no-llm   # clear
jac run cli -- scan --as-of 2024-09-05 --no-llm   # CRITICAL, 191 days of warning

# Live: real documents
python3 -I core/adapters.py          # hit each source directly
jac run cli -- fetch                 # put them into the graph, print each one
jac run cli -- scan --mode live      # add --no-llm to skip the AI

# Web
jac run web    # Monitor → pick a mode → Run the walker
```

## 4. Current limitations and pre-demo checklist

**Mocked or incomplete**
- **No watch setup.** You can't add a person, topic or keywords from the UI, CLI or API. It's one seeded persona, and the seed only applies to an empty graph.
- **Replay figures are made up.** The soles amounts and some documents are labeled "(illustrative)". The law names and portals are real. Verify the figures before quoting them.
- **Live mode can't detect budget cuts by itself.** No figures are extracted, so live alerts depend entirely on the AI; with rules only, a live scan always ends "clear".
- **The persona doesn't fit live mode.** Anthony's plan is Fall 2025 with a FY2025 watch, so the AI judges 2026 documents against an expired deadline. Update `USER_SEED` / `TOPIC_SEED` for meaningful live alerts.
- **The rules-based next steps are written for 2024/2025** ("before 30 Nov 2024"). Only the AI version adapts to the date.
- **The AI path with the new live documents hasn't been run yet.** I avoided spending your credits.
- **The live adapters scrape pages that aren't official APIs,** so a site redesign can break one. It fails cleanly, but you'd get no data from that source.
- **"Delivering" an alert means it appears on screen.** There's no email, SMS or push notification.
- **No accounts:** everyone shares one graph, and **Reset** wipes it for all viewers.
- **One worker, data kept in memory:** the event history is lost on restart and the server can't scale out.
- **No live switch on the phone app.**
- **The CLI and web server keep separate graphs,** which can confuse a live demo.
- **The changes from the last session aren't committed.**

**Before a live demo**
1. Set `CLEARHORIZON_MONITOR_MODE=off` in `.env`, so a 6-hour tick can't start a live scan mid-presentation.
2. Press **Reset replay** (or run `jac run cli -- reset`) so the story starts clean.
3. Decide on the AI: with `ANTHROPIC_API_KEY` you get better text; without it, the rules path is fully predictable. Do a dry run either way.
4. If you show live mode, run one live scan beforehand. That warms the data and confirms every source is reachable from the venue's network.
5. Be ready to say that replay figures are illustrative and that live mode reads real documents without figures.
6. Commit the current work.

I can also put this overview on a shareable page if you want to send it to teammates or a reviewer.