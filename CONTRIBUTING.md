# Contributing to ClearHorizon

Thanks for helping! ClearHorizon warns people, in time, when a government publication
could affect their plan (a scholarship, a salary, a pension…). This guide explains how the
project is organised, which kind of change goes where, and how to send it.

## Set up

```bash
jac install
CLEARHORIZON_MONITOR_MODE=off jac run web --dev   # http://localhost:8000 (API on :8001)
```

- **No API key needed.** Without `ANTHROPIC_API_KEY` in `.env`, every check uses the
  built-in rules. To force rules-only even with a key: `CLEARHORIZON_NO_LLM=1`.
- `CLEARHORIZON_MONITOR_MODE=off` stops the automatic 6-hour check while you develop.
- New to Jac? Run `jac guide jac-essentials` first (see `AGENTS.md`).

## How the project is organised

```
core/graph.jac      the data: User, Topic (a watch), GovernmentSource, SourceDocument, Alert, ActionableNextStep
core/monitor.jac    the walkers (HorizonScan, SourceSweep) and the 6-hour schedule
core/adapters.py    one adapter per government website (El Peruano, gob.pe, Congreso), plain Python
core/analysis.jac   keyword and budget rules, and the AI functions ("by llm")
core/replay.jac     the example story (Anthony's 2026 scholarship), frozen documents and dates
core/api.jac        the endpoints the screens call
core/site/          the web screens;  core/native/  the phone app;  cli/  the command line
```

In one sentence: **the adapters collect documents, the walker moves through the graph,
the rules and the AI turn documents into alerts and next steps.**

## Which change goes where

| You want to… | Change | Code? |
|---|---|---|
| Track a new topic in Peru (another scholarship, a salary, a pension) | Nothing: create a watch in the app with the right search words and gob.pe sites | No |
| Let the offline "Set it up for me" recognise a new topic | Add an entry to `CONCEPTS` in `core/analysis.jac` | A little |
| Offer another gob.pe institution as a choice | Add it to `KNOWN_INSTITUTIONS` in `core/analysis.jac` (slug, name, El Peruano sector) | A little |
| Add new warning words for every watch | `STRONG_THREATS` (WARNING) or `SOFT_THREATS` (WATCH) in `core/analysis.jac` | A little |
| Read a new website (e.g. PRONABEC's calls page, MEF budget data) | **A new adapter**, see below | Yes |
| Support another country | New adapters for its gazette and congress, plus next-step templates for its institutions in `core/analysis.jac` | Yes, larger |
| Improve the AI's alerts or next steps | The `sem` instructions of `assess_budget_impact` / `plan_next_steps` in `core/analysis.jac` | Yes |
| New alert types (e.g. good news: "the call opened") | `core/graph.jac` and `core/analysis.jac` | Yes |
| Email or phone notifications | The walker's delivery step (`at_user` in `core/monitor.jac`) | Yes |
| Screens and design | `core/site/` (shared wording and widgets in `core/site/plain.jac`) | Yes |

Most new topics need **no code**: the adapters are generic per website, and a watch is
just data telling them what to search for.

## Adding an adapter (a new source)

1. **Write the adapter** in `core/adapters.py`: a function that queries the site and adds
   documents with `make_doc(...)` (ref, title, published date, short excerpt, url). Follow
   the rules at the top of the file: standard library only, a timeout, never raise
   (report problems in `res.errors`), a stable id per publication.
2. **Route to it** in `fetch_live(kind, spec, as_of)`: call it from an existing source
   kind (`budget`, `decree`, `motion`) or add a new kind.
3. **Attach it to watches**: for a new kind, add it to `source_specs` in `core/monitor.jac`.
4. **Check it on its own**: `python3 -I core/adapters.py` hits every channel without the app.

## Before you open a pull request

- `jac check` passes (run it in the project root).
- Test with the AI off (`CLEARHORIZON_NO_LLM=1`): an AI key costs money, and results must
  still make sense without it.
- Try the change in the app: the example (Dec 2025, May 2026, Sep 2026) on **Run a check**,
  and a live check if you touched sources or analysis.
- Never commit `.env`, keys or anything under `.ssh/`.
- Facts in the example data need an official source; mark anything else as illustrative.

## Sending your change

1. Branch from `main`: `feature/main/<short-name>` for new work, `hotfix/main/<short-name>` for fixes.
2. Small, focused commits with a message that says what changed.
3. Open a pull request into `main` describing **what** changed, **why**, and **how you tested it**
   (screenshots help for screen changes).

Found a bug or have an idea? Open an issue with what you did, what you expected and what happened.

By contributing you agree that your work is released under the project's [MIT License](LICENSE).
