import os;
import logging;

"""Budget-drop analysis.

Two layers, as in diffwalker's review pipeline:

1. `budget_delta` is deterministic: it lines the watched program's budget lines up by
   fiscal year and computes the drop. Those numbers are the facts an alert reports.
2. `assess_budget_impact` and `plan_next_steps` are typed `by llm` calls. The model
   reads the documents and the computed delta, judges what it means for this
   person's plan, and proposes next steps. The deterministic risk is a floor the model
   cannot talk down, so an omitted budget line is always at least critical.

Without model credentials the rules alone produce the assessment and a vetted set of
next steps, so the replay works offline.
"""
glob log: any = logging.getLogger("clearhorizon.analysis");

obj DocBrief {
    has ref: str = "",
        title: str = "",
        provenance: str = "replay",
        kind: str = "",
        published: str = "",
        fiscal_year: int = 0,
        line_item: str = "",
        amount_pen: float = -1.0,
        excerpt: str = "";
}

sem DocBrief = "An official publication the monitor read for this topic.";
sem DocBrief.amount_pen = "Soles allocated to the program's new awards; 0 = line absent; -1 = document has no figure.";
sem DocBrief.provenance = "replay: historical reconstruction with illustrative figures; live: the real publication, fetched today from the official channel (its figures are not extracted, so amount_pen is -1).";

obj BudgetDelta {
    has baseline_year: int = 0,
        baseline_amount: float = 0.0,
        baseline_ref: str = "",
        current_year: int = 0,
        current_amount: float = 0.0,
        current_ref: str = "",
        has_current: bool = False,
        omitted: bool = False,
        change_pct: float = 0.0;
}

sem BudgetDelta = "Deterministic comparison of the program's budget line: the latest earlier fiscal year against the watched year.";
sem BudgetDelta.omitted = "True when the watched year's budget carries no money for the program although an earlier year did.";
sem BudgetDelta.change_pct = "Percent change from the baseline to the watched year; -100 means the funding disappeared.";

enum RiskLevel {
    NONE,
    WATCH,
    WARNING,
    CRITICAL
}

sem RiskLevel.NONE = "Nothing threatens the plan in what has been published.";
sem RiskLevel.WATCH = "A signal worth following, such as a small cut or a debate, but the plan is still viable.";
sem RiskLevel.WARNING = "A large cut or a decision that makes the plan unlikely without action.";
sem RiskLevel.CRITICAL = "Funding the plan depends on has been removed or the program will not run.";

obj BudgetAssessment {
    has risk: RiskLevel = RiskLevel.NONE,
        headline: str = "",
        summary: str = "",
        evidence: list[str] = [],
        cited_refs: list[str] = [],
        confidence: float = 0.5;
}

sem BudgetAssessment.headline = "One sentence alert headline addressed to the person, naming the program, the year and what changed.";
sem BudgetAssessment.summary = "Two to four plain-language sentences: what was decided, by which instrument, and what it means for the person's plan and timeline.";
sem BudgetAssessment.evidence = "Short factual bullets, each tied to one document (ref and date).";
sem BudgetAssessment.cited_refs = "The `ref` of every document the assessment relies on, copied exactly.";
sem BudgetAssessment.confidence = "0-1: how sure the assessment is, given the documents.";

enum StepKind {
    LEGAL,
    ADVOCACY,
    BACKUP_FUNDING,
    PLAN
}

sem StepKind.LEGAL = "A formal legal or administrative avenue, such as an information request or a complaint.";
sem StepKind.ADVOCACY = "Pressing decision makers to restore the funding: legislators, committees, coalitions, press.";
sem StepKind.BACKUP_FUNDING = "An alternative way to pay for the plan.";
sem StepKind.PLAN = "Changing the personal plan itself: deferral, timeline, alternatives.";

obj NextStepDraft {
    has kind: StepKind = StepKind.PLAN,
        title: str = "",
        detail: str = "",
        when: str = "";
}

sem NextStepDraft.title = "Imperative, under 12 words.";
sem NextStepDraft.detail = "One or two sentences with the concrete institution, instrument or channel to use.";
sem NextStepDraft.when = "When to do it relative to the person's deadline, e.g. 'this week' or 'before 30 Nov 2024'.";

"""Line the program's budget figures up by fiscal year and compare the watched year with the latest earlier one."""
def budget_delta(watch_year: int, docs: list[DocBrief]) -> BudgetDelta {
    out = BudgetDelta(current_year=watch_year);
    lines = [d for d in docs if d.kind == "budget" and d.amount_pen >= 0];
    lines = sorted(lines, key=lambda (d: DocBrief) -> str { return d.published; });
    for d in lines {
        if d.fiscal_year < watch_year and d.fiscal_year >= out.baseline_year {
            out.baseline_year = d.fiscal_year;
            out.baseline_amount = d.amount_pen;
            out.baseline_ref = d.ref;
        } elif d.fiscal_year == watch_year {
            # the latest publication for the watched year wins (bill, then law)
            out.has_current = True;
            out.current_amount = d.amount_pen;
            out.current_ref = d.ref;
        }
    }
    if out.has_current and out.baseline_amount > 0 {
        out.change_pct = round(
            (out.current_amount - out.baseline_amount) / out.baseline_amount * 100.0, 1
        );
        out.omitted = out.current_amount <= 0;
    }
    return out;
}

def rules_risk(delta: BudgetDelta) -> RiskLevel {
    if not delta.has_current {
        return RiskLevel.NONE;
    }
    if delta.omitted {
        return RiskLevel.CRITICAL;
    }
    if delta.change_pct <= -30.0 {
        return RiskLevel.WARNING;
    }
    if delta.change_pct < 0 {
        return RiskLevel.WATCH;
    }
    return RiskLevel.NONE;
}

def risk_rank(r: RiskLevel) -> int {
    order = [RiskLevel.NONE, RiskLevel.WATCH, RiskLevel.WARNING, RiskLevel.CRITICAL];
    return order.index(r);
}

def risk_name(r: RiskLevel) -> str {
    return ["none", "watch", "warning", "critical"][risk_rank(r)];
}

def soles(x: float) -> str {
    if x >= 1000000 {
        return "S/ " + str(round(x / 1000000, 1)) + "M";
    }
    return "S/ " + str(int(x));
}

def assess_budget_impact(
    person: str,
    plan: str,
    plan_deadline: str,
    program: str,
    watch_year: int,
    expected_open: str,
    as_of: str,
    delta: BudgetDelta,
    documents: list[DocBrief]
) -> BudgetAssessment by llm(temperature=0.1);

sem assess_budget_impact = "You are a civic early-warning analyst. Decide whether the published official documents threaten this person's plan, and write the alert they should receive. Rely only on the documents and the computed delta; do not invent figures, laws or dates. Budget figures marked illustrative are part of a historical replay. Live documents are real publications summarised from the official channel: judge them by their title and excerpt, and do not raise an alert unless one of them actually affects this person's plan.";
sem assess_budget_impact.plan = "The person's plan, in their words.";
sem assess_budget_impact.as_of = "The date the analysis is made; only documents published by then are given.";
sem assess_budget_impact.delta = "Deterministic budget comparison; treat its numbers as correct.";
sem assess_budget_impact.expected_open = "When the program's call normally opens.";

def plan_next_steps(
    person: str,
    plan: str,
    plan_deadline: str,
    jurisdiction: str,
    program: str,
    agency: str,
    headline: str,
    summary: str,
    as_of: str
) -> list[NextStepDraft] by llm(temperature=0.3);

sem plan_next_steps = "Propose four to six actionable next steps for this person, ordered by urgency, given the alert. Cover legal or administrative avenues to demand the budget be restored, advocacy toward the decision makers before the relevant vote, backup funding channels, and a fallback for the plan. Use institutions and instruments that really exist in the jurisdiction; never invent laws, offices or URLs.";

"""Model credentials or a local model are configured, and the model is not switched off."""
def llm_ready -> bool {
    if os.environ.get("CLEARHORIZON_NO_LLM", "") {
        return False;
    }
    model = os.environ.get("BYLLM_DEFAULT_MODEL", "");
    if model.startswith("ollama/") or model.startswith("local:") {
        return True;
    }
    for key in ["ANTHROPIC_API_KEY", "OPENAI_API_KEY", "GEMINI_API_KEY", "GOOGLE_API_KEY"] {
        if os.environ.get(key, "") {
            return True;
        }
    }
    return False;
}

def rules_assessment(
    program: str, watch_year: int, expected_open: str, delta: BudgetDelta, docs: list[DocBrief]
) -> BudgetAssessment {
    risk = rules_risk(delta);
    refs = [r for r in [delta.baseline_ref, delta.current_ref] if r];
    evidence: list[str] = [];
    for d in docs {
        if d.kind == "budget" and d.amount_pen >= 0 {
            evidence.append(
                d.ref + " (" + d.published + "): FY" + str(d.fiscal_year) + " new awards " + soles(d.amount_pen)
            );
        }
    }
    if risk == RiskLevel.CRITICAL {
        headline = program + ": the " + str(watch_year) + " budget carries no money for new awards.";
        summary = (
            delta.current_ref + " allocates " + soles(delta.current_amount) + " to new awards, against "
            + soles(delta.baseline_amount) + " in FY" + str(delta.baseline_year) + " (" + delta.baseline_ref
            + "). Without that line the call expected around " + expected_open
            + " cannot open unless the funding is restored."
        );
    } elif risk == RiskLevel.NONE {
        headline = program + ": no threat in what has been published.";
        summary = (
            "No FY" + str(watch_year) + " budget figure has been published yet."
            if not delta.has_current
            else "FY" + str(watch_year) + " funding is at or above the previous year."
        );
    } else {
        headline = program + ": FY" + str(watch_year) + " funding falls " + str(abs(delta.change_pct)) + "%.";
        summary = (
            delta.current_ref + " cuts new-award funding from " + soles(delta.baseline_amount) + " to "
            + soles(delta.current_amount) + ", which can sharply reduce the number of awards."
        );
    }
    return BudgetAssessment(
        risk=risk,
        headline=headline,
        summary=summary,
        evidence=evidence,
        cited_refs=refs,
        confidence=0.9 if delta.has_current else 0.6
    );
}

def rules_next_steps(jurisdiction: str, program: str, agency: str, as_of: str) -> list[NextStepDraft] {
    if jurisdiction != "Peru" {
        return [
            NextStepDraft(kind=StepKind.LEGAL, title="Request the official budget allocation in writing", detail="File an access-to-information request with " + agency + ".", when="this week"),
            NextStepDraft(kind=StepKind.BACKUP_FUNDING, title="Line up a backup funding source", detail="Apply to at least one alternative programme in parallel.", when="this month")
        ];
    }
    vote_open = as_of < "2024-11-30" if as_of else False;
    steps = [
        NextStepDraft(
            kind=StepKind.LEGAL,
            title="Ask PRONABEC in writing whether a 2025 call is financed",
            detail="File an access-to-information request under Ley N° 27806 (Transparencia y Acceso a la Información Pública); the entity must answer within the legal deadline, and the reply documents the gap.",
            when="this week"
        ),
        NextStepDraft(
            kind=StepKind.ADVOCACY,
            title=(
                "Press the budget committee to restore the line before the vote"
                if vote_open
                else "Press for a supplementary credit to fund the call"
            ),
            detail=(
                "Write to the Comisión de Presupuesto y Cuenta General de la República and the Comisión de Educación with the figures; Congress must approve the budget by 30 November."
                if vote_open
                else "Ask MINEDU and the Comisión de Educación to finance the call through a supplementary credit or a budget transfer, and coordinate with other admitted applicants."
            ),
            when="before 30 Nov 2024" if vote_open else "this month"
        ),
        NextStepDraft(
            kind=StepKind.LEGAL,
            title="File a complaint with the Defensoría del Pueblo",
            detail="Report that a published scholarship programme was left unfunded after applicants committed to its requirements; the Defensoría can request information from MINEDU.",
            when="within 2 weeks"
        ),
        NextStepDraft(
            kind=StepKind.BACKUP_FUNDING,
            title="Apply for university funding and assistantships",
            detail="Ask the admitting department about fellowships, GSI/GSRA appointments and tuition waivers, and look at external awards such as Fulbright (Comisión Fulbright Perú) and OAS scholarships.",
            when="now - deadlines are months ahead"
        ),
        NextStepDraft(
            kind=StepKind.PLAN,
            title="Ask the university about deferring admission one year",
            detail="Request a deferral in writing before the enrolment deposit deadline, so the admission survives if funding returns in the next budget.",
            when="before the deposit deadline"
        )
    ];
    return steps;
}

"""Assess one topic; the model writes it when available, the rules otherwise. Returns the assessment and who wrote it."""
def assess(
    person: str,
    plan: str,
    plan_deadline: str,
    program: str,
    watch_year: int,
    expected_open: str,
    as_of: str,
    delta: BudgetDelta,
    docs: list[DocBrief],
    use_llm: bool
) -> tuple[BudgetAssessment, str] {
    floor = rules_assessment(program, watch_year, expected_open, delta, docs);
    if not use_llm or not llm_ready() {
        return (floor, "rules");
    }
    try {
        got = assess_budget_impact(
            person, plan, plan_deadline, program, watch_year, expected_open, as_of, delta, docs
        );
        if risk_rank(got.risk) < risk_rank(floor.risk) {
            got.risk = floor.risk;
        }
        if not got.headline {
            got.headline = floor.headline;
        }
        if not got.cited_refs {
            got.cited_refs = floor.cited_refs;
        }
        return (got, "llm");
    } except Exception as e {
        log.warning("budget assessment fell back to rules: %s", e);
        return (floor, "rules");
    }
}

def next_steps(
    person: str,
    plan: str,
    plan_deadline: str,
    jurisdiction: str,
    program: str,
    agency: str,
    headline: str,
    summary: str,
    as_of: str,
    use_llm: bool
) -> tuple[list[NextStepDraft], str] {
    fallback = rules_next_steps(jurisdiction, program, agency, as_of);
    if not use_llm or not llm_ready() {
        return (fallback, "rules");
    }
    try {
        got = plan_next_steps(
            person, plan, plan_deadline, jurisdiction, program, agency, headline, summary, as_of
        );
        if got {
            return (got[:6], "llm");
        }
    } except Exception as e {
        log.warning("next-step planning fell back to rules: %s", e);
    }
    return (fallback, "rules");
}

def step_kind_name(k: StepKind) -> str {
    return ["legal", "advocacy", "backup_funding", "plan"][
        [StepKind.LEGAL, StepKind.ADVOCACY, StepKind.BACKUP_FUNDING, StepKind.PLAN].index(k)
    ];
}
