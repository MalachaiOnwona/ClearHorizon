"""Backtest: replay recorded official documents in publication order through the
real pipeline, with a simulated clock, and check BACKTEST_RULES.md:

  fy2026          the FY2026 budget gap: at least one funding-risk alert for the
                  scholarship before the expected opening of the 2026 call.
  fy2025-control  negative control: the FY2025 cycle (the 2025 call did open)
                  must raise no funding-risk alert for the scholarship.

Everything runs on a throwaway in-memory graph; nothing is persisted.
"""
import os;
import json;
import from datetime { date }
import from core.env { PROJECT_DIR }
import from core.graph { Hub, User, Watch, Alert, Follows, HasSource, Published }
import from core.adapters.base { FixtureAdapter, SourceAdapter, load_fixture }
import from core.adapters.mef { MefBudgetAdapter }
import from core.pipeline.run { Recipient, PipelineRun, run_pipeline }
import from core.pipeline.diff { classify_line_change, fmt_pct }

glob FIXTURE_DIR: str = os.path.join(PROJECT_DIR, "fixtures", "mef-budget"),
     TOPIC_KEY: str = "beca-generacion-bicentenario",
     OPENING_URL: str = "https://cdn.www.gob.pe/uploads/document/file/7736603/6542522-rde-n-022-2025-minedu-vmgi-pronabec.pdf",
     UNMAPPED_SHOWN: list[str] = ["117-1438/3000885/5006319", "117-1438/3999999/5001061"];

obj Cycle {
    has key: str,
        label: str,
        fixtures: list[str],
        expected_opening: str,
        opening_basis: str,
        expect_funding_risk: bool;
}

glob CYCLES: list[Cycle] = [
         Cycle(
             key="fy2026",
             label="FY2026 budget (Ley N° 32513) vs FY2025, before the 2026 call",
             fixtures=["budget_pia-2025-117-1438.json", "budget_pia-2026-117-1438.json", "budget_law-2025-Ley_N_32185.json", "budget_law-2026-Ley_N_32513.json"],
             expected_opening="2026-03-05",
             opening_basis="anniversary of the 2025 call's bases, RDE N° 022-2025-MINEDU/VMGI-PRONABEC (05 Mar 2025)",
             expect_funding_risk=True
         ),
         Cycle(
             key="fy2025-control",
             label="Negative control: FY2025 budget (Ley N° 32185) vs FY2024, before the 2025 call (which opened)",
             fixtures=["budget_pia-2024-117-1438.json", "budget_pia-2025-117-1438.json", "budget_law-2024-Ley_N_31953.json", "budget_law-2025-Ley_N_32185.json"],
             expected_opening="2025-03-05",
             opening_basis="actual opening: bases approved by RDE N° 022-2025-MINEDU/VMGI-PRONABEC (05 Mar 2025)",
             expect_funding_risk=False
         )
     ];

obj RaisedAlert {
    has signal: str,
        severity: str,
        funding_risk: bool,
        raised: str,
        days_before: int,
        url: str,
        summary: str,
        document: str,
        fixture: bool;
}

obj UnmappedLine {
    has key: str,
        name: str,
        before: float,
        after: float,
        signal: str,
        change: float;
}

obj CycleResult {
    has key: str,
        label: str,
        expected_opening: str,
        opening_basis: str,
        expect_funding_risk: bool,
        alerts: list[RaisedAlert] = [],
        unmapped: list[UnmappedLine] = [],
        missing: list[str] = [],
        errors: list[str] = [],
        passed: bool = False,
        verdict: str = "";
}

def days_between(a: str, b: str) -> int {
    return (date.fromisoformat(b) - date.fromisoformat(a)).days;
}

def mef_name_mapping(paths: list[str]) -> str {
    return ", ".join([os.path.basename(p) for p in paths]);
}

"""Informational: what the rule would say on lines that are deliberately not mapped."""
def unmapped_lines(paths: list[str]) -> list[UnmappedLine] {
    pia: dict[int, dict[str, tuple[str, float]]] = {};
    ad = MefBudgetAdapter();
    for p in paths {
        raw = load_fixture(p);
        if raw.meta.get("kind", "") != "budget_pia" {
            continue;
        }
        for d in ad.parse(raw) {
            pia[d.year] = {ln.key: (ln.name, ln.pia) for ln in d.lines};
        }
    }
    years = sorted(pia.keys());
    out: list[UnmappedLine] = [];
    if len(years) < 2 {
        return out;
    }
    (y0, y1) = (years[0], years[-1]);
    for key in UNMAPPED_SHOWN {
        if key in pia[y0] {
            (name, before) = pia[y0][key];
            after_t = pia[y1].get(key);
            after = after_t[1] if after_t else 0.0;
            (sig, _sev, ch) = classify_line_change(before, after if after_t else None);
            out.append(UnmappedLine(key=key, name=name, before=before, after=after, signal=sig or "none", change=ch));
        }
    }
    return out;
}

def cycle_paths(c: Cycle) -> tuple[list[str], list[str]] {
    paths: list[str] = [];
    missing: list[str] = [];
    for f in c.fixtures {
        p = os.path.join(FIXTURE_DIR, f);
        if os.path.isfile(p) {
            paths.append(p);
        } else {
            missing.append(f);
        }
    }
    return (paths, missing);
}

"""Replay a cycle's fixtures into a hub, one pipeline run per publication date up to
the expected opening. Used by the backtest and by the web app's replay button."""
def replay_into(c: Cycle, paths: list[str], hub: Hub, recipients: list[Recipient]) -> list[tuple[str, PipelineRun]] {
    fa = FixtureAdapter(key="mef-budget", kind="budget", name="MEF (fixtures)", url="https://apps5.mineco.gob.pe/transparencia/Navegador/default.aspx", inner=MefBudgetAdapter(), paths=paths);
    adapters: dict[str, SourceAdapter] = {"mef-budget": fa};
    out: list[tuple[str, PipelineRun]] = [];
    dates = sorted({load_fixture(p).available_on for p in paths});
    for d in dates {
        if d > c.expected_opening {
            continue;
        }
        out.append((d, run_pipeline(hub, adapters, recipients, as_of=d, use_llm=False, replay=True)));
    }
    return out;
}

def get_cycle(key: str) -> Cycle | None {
    for c in CYCLES {
        if c.key == key {
            return c;
        }
    }
    return None;
}

def run_cycle(c: Cycle) -> CycleResult {
    res = CycleResult(key=c.key, label=c.label, expected_opening=c.expected_opening, opening_basis=c.opening_basis, expect_funding_risk=c.expect_funding_risk);
    (paths, res.missing) = cycle_paths(c);
    if res.missing {
        res.verdict = "cannot run: missing fixtures " + ", ".join(res.missing) + " (record them with `jac run cli record mef-budget`)";
        return res;
    }
    hub = Hub();
    user = User(email="backtest@local");
    w = Watch(topic_key=TOPIC_KEY);
    user +>:Follows:+> w;
    for (d, prun) in replay_into(c, paths, hub, [Recipient(user=user)]) {
        res.errors.extend(prun.errors);
        for a in prun.alerts {
            res.alerts.append(
                RaisedAlert(
                    signal=a.signal,
                    severity=a.severity,
                    funding_risk=a.funding_risk,
                    raised=d,
                    days_before=days_between(d, c.expected_opening),
                    url=a.source_url,
                    summary=a.summary,
                    document=a.document_title,
                    fixture=a.replay
                )
            );
        }
    }
    res.unmapped = unmapped_lines(paths);
    risky = [a for a in res.alerts if a.funding_risk and a.raised < c.expected_opening];
    if c.expect_funding_risk {
        res.passed = len(risky) > 0;
        res.verdict = (f"PASS: {len(risky)} funding-risk alert(s) before the expected opening" if res.passed else "FAIL: no funding-risk alert before the expected opening");
    } else {
        res.passed = len(risky) == 0;
        res.verdict = ("PASS: no funding-risk alert (negative control)" if res.passed else f"FAIL: {len(risky)} false-positive funding-risk alert(s) in the negative control");
    }
    return res;
}

def run_backtest(only: str = "") -> list[CycleResult] {
    return [run_cycle(c) for c in CYCLES if not only or c.key == only];
}

def result_dict(r: CycleResult) -> dict[str, any] {
    return {
        "cycle": r.key,
        "label": r.label,
        "expected_opening": r.expected_opening,
        "opening_basis": r.opening_basis,
        "passed": r.passed,
        "verdict": r.verdict,
        "alerts": [{"signal": a.signal, "severity": a.severity, "funding_risk": a.funding_risk, "date_raised": a.raised, "days_before_opening": a.days_before, "official_url": a.url, "summary": a.summary, "document": a.document, "fixture": a.fixture} for a in r.alerts],
        "unmapped_lines": [{"key": u.key, "name": u.name, "before": u.before, "after": u.after, "rule_would_say": u.signal, "change": u.change} for u in r.unmapped],
        "errors": r.errors,
        "missing_fixtures": r.missing,
        "warning": "topic-to-line mapping probably wrong; see BACKTEST_RULES.md 'Open issue'" if r.key == "fy2026" else ""
    };
}

def format_result(r: CycleResult) -> str {
    lines: list[str] = [];
    lines.append(f"== {r.key}: {r.label}");
    lines.append(f"   expected opening {r.expected_opening} ({r.opening_basis})");
    if r.missing {
        lines.append("   " + r.verdict);
        return "\n".join(lines);
    }
    if not r.alerts {
        lines.append("   no alerts raised");
    } else {
        lines.append(f"   {'signal':<26} {'sev':<7} {'raised':<11} {'days before':>11}  official URL");
        for a in sorted(r.alerts, key=lambda (x: RaisedAlert) -> str { return x.raised; }) {
            mark = "*" if a.funding_risk else " ";
            lines.append(f" {mark} {a.signal:<26} {a.severity:<7} {a.raised:<11} {a.days_before:>11}  {a.url}");
            lines.append(f"     {a.summary}");
        }
        lines.append("   (* = funding-risk signal; only these count)");
    }
    if r.unmapped {
        lines.append("   unmapped lines, shown for transparency (not part of the pass rule):");
        for u in r.unmapped {
            lines.append(f"     {u.key} {u.name[:48]}: {u.before:,.0f} -> {u.after:,.0f} ({fmt_pct(u.change)}), rule would say: {u.signal}");
        }
    }
    for e in r.errors {
        lines.append("   error: " + e);
    }
    lines.append("   " + r.verdict);
    if r.key == "fy2026" {
        lines.append("   WARNING: the topic-to-line mapping is probably wrong (BACKTEST_RULES.md, 'Open issue'): the");
        lines.append("   scholarship's own MEF line (finalidad 0303726, ex Beca Presidente de la Republica) grew +4.1% in");
        lines.append("   FY2026, so with that mapping this cycle would FAIL. Pending the project owner's decision.");
    }
    return "\n".join(lines);
}
