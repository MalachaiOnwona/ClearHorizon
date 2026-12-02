import os;
import re;
import datetime;
import logging;
import unicodedata;

"""Budget-drop analysis.

Two layers, as in diffwalker's review pipeline:

1. `budget_delta` is deterministic: it lines the watched program's budget lines up by
   fiscal year and computes the drop. Those numbers are the facts an alert reports.
2. `text_signals` is deterministic too: it reads each live publication's title and
   summary for phrases that signal a threat (suspende, deroga, sin financiamiento...)
   and that name the watched topic. Live documents carry no budget figures, so this is
   what lets a live scan raise an alert without a model.
3. `assess_budget_impact` and `plan_next_steps` are typed `by llm` calls. The model
   reads the documents, the computed delta and the text signals, judges what they mean
   for this person's plan, and proposes next steps. The budget risk is a floor the model
   cannot talk down, so an omitted budget line is always at least critical.

`draft_watch_profile` (by llm) turns a sentence like "I'm a teacher, alert me if Congress
cuts my salary" into a watch profile: agency, gob.pe institutions, keywords, threat
phrases. `rules_watch_profile` is its offline fallback, a small catalog of concepts.

Without model credentials the rules alone draft the watch, produce the assessment and a
vetted set of next steps, so everything works offline.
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
sem NextStepDraft.when = "When to do it relative to the person's deadline, e.g. 'this week' or 'before 13 Nov 2026'.";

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

"""Lower-case and strip accents, for matching 'Remuneración' against 'REMUNERACION'."""
def fold(text: str) -> str {
    norm = unicodedata.normalize("NFKD", text or "");
    return "".join([c for c in norm if not unicodedata.combining(c)]).lower();
}

def names_any(text: str, terms: list[str]) -> str {
    t = fold(text);
    for k in terms {
        fk = fold(k).strip();
        if fk and fk in t {
            return k;
        }
    }
    return "";
}

def first_phrase(text: str, phrases: list[str]) -> str {
    t = fold(text);
    for p in phrases {
        fp = fold(p).strip();
        if fp and re.search("\\b" + re.escape(fp), t) {
            return p;
        }
    }
    return "";
}

# ------------------------------------------------------------------ text rules (live)

"""Phrases that, in a publication naming the watched topic, signal that it threatens the
plan (WARNING) or changes it in a way worth following (WATCH). Matched accent-free, at a
word start, so 'suspende' also catches 'suspenden'."""
glob STRONG_THREATS: list[str] = [
         "suspende", "suspension de", "deroga", "derogatoria", "cancela", "cancelacion",
         "sin financiamiento", "no cuenta con financiamiento", "sin presupuesto", "recorte",
         "recorta", "reduce", "reduccion de", "elimina", "eliminacion de", "desactiva",
         "desactivacion", "congela", "congelamiento", "extincion", "extingue", "cierre de",
         "no se convocara", "posterga", "postergacion", "prohibe", "restringe",
         "restricciones al gasto", "desfinancia", "anula"
     ],
     SOFT_THREATS: list[str] = [
         "modifica", "modificacion de", "reorganiza", "reorganizacion", "reestructura",
         "reestructuracion", "fusiona", "fusion de", "deja sin efecto", "dejan sin efecto",
         "evalua la continuidad"
     ];

obj TextSignal {
    has ref: str = "",
        published: str = "",
        title: str = "",
        kind: str = "",
        phrase: str = "",
        topic_term: str = "",
        risk: RiskLevel = RiskLevel.NONE;
}

sem TextSignal = "A live publication whose summary names the watched topic and contains a threat phrase.";

"""Every live document that names the topic (`terms`) and carries a threat phrase, the
strongest first. `threat_terms` are the watch's own phrases and count as strong.
`include_replay` also reads replay documents (the replay set is real publications
summarised as text, like live ones)."""
def text_signals(docs: list[DocBrief], terms: list[str], threat_terms: list[str], include_replay: bool = False) -> list[TextSignal] {
    out: list[TextSignal] = [];
    strong = [t for t in threat_terms if fold(t).strip()] + STRONG_THREATS;
    for d in docs {
        if d.provenance != "live" and not include_replay {
            continue;
        }
        text = d.title + " " + d.excerpt;
        hit = names_any(text, terms);
        if not hit {
            continue;
        }
        level = RiskLevel.WARNING;
        phrase = first_phrase(text, strong);
        if not phrase {
            level = RiskLevel.WATCH;
            phrase = first_phrase(text, SOFT_THREATS);
        }
        if not phrase {
            continue;
        }
        out.append(
            TextSignal(
                ref=d.ref, published=d.published, title=d.title, kind=d.kind,
                phrase=phrase, topic_term=hit, risk=level
            )
        );
    }
    return sorted(
        out,
        key=lambda (x: TextSignal) -> str { return str(risk_rank(x.risk)) + x.published; },
        reverse=True
    );
}

def signal_line(x: TextSignal) -> str {
    return (
        x.ref + " (" + x.published + "): " + x.title[:160] + " [matched '" + x.phrase
        + "' and '" + x.topic_term + "' -> " + risk_name(x.risk) + "]"
    );
}

def text_risk(signals: list[TextSignal]) -> RiskLevel {
    return signals[0].risk if signals else RiskLevel.NONE;
}

# ------------------------------------------------------------------ assessment

def assess_budget_impact(
    person: str,
    plan: str,
    plan_deadline: str,
    program: str,
    watch_year: int,
    expected_open: str,
    as_of: str,
    concern: str,
    delta: BudgetDelta,
    rule_signals: list[str],
    documents: list[DocBrief]
) -> BudgetAssessment by llm(temperature=0.1);

sem assess_budget_impact = "You are a civic early-warning analyst. Decide whether the published official documents threaten this person's plan, and write the alert they should receive. The watched topic can be anything public the plan depends on: a scholarship, a salary scale, a pension, a subsidy, a program or a regulation. Rely only on the documents, the computed delta and the rule signals; do not invent figures, laws or dates. Budget figures marked illustrative are part of a historical replay. Live documents are real publications summarised from the official channel: judge them by their title and excerpt, and do not raise an alert unless one of them actually affects this person's plan. Rule signals are keyword matches and can be false positives: confirm or dismiss each one.";
sem assess_budget_impact.plan = "The person's plan, in their words.";
sem assess_budget_impact.concern = "What the person asked to watch, in their words.";
sem assess_budget_impact.as_of = "The date the analysis is made; only documents published by then are given.";
sem assess_budget_impact.delta = "Deterministic budget comparison; treat its numbers as correct.";
sem assess_budget_impact.expected_open = "The key date: when the program's call normally opens or when the plan needs the resource.";
sem assess_budget_impact.rule_signals = "Publications the keyword rules flagged, with the phrase that matched.";

def plan_next_steps(
    person: str,
    plan: str,
    plan_deadline: str,
    jurisdiction: str,
    program: str,
    agency: str,
    concern: str,
    headline: str,
    summary: str,
    as_of: str
) -> list[NextStepDraft] by llm(temperature=0.3);

sem plan_next_steps = "Propose four to six actionable next steps for this person, ordered by urgency, given the alert. Cover legal or administrative avenues to obtain information and demand the decision be reversed or the funding restored, advocacy toward the decision makers before the relevant vote, a backup (alternative funding, income or program), and a fallback for the plan. Use institutions and instruments that really exist in the jurisdiction; never invent laws, offices or URLs.";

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
    program: str,
    watch_year: int,
    expected_open: str,
    delta: BudgetDelta,
    docs: list[DocBrief],
    signals: list[TextSignal] | None = None
) -> BudgetAssessment {
    signals = signals or [];
    risk = rules_risk(delta);
    by_text = risk_rank(text_risk(signals)) > risk_rank(risk);
    if by_text {
        top = signals[0];
        flagged = [x for x in signals if risk_rank(x.risk) == risk_rank(top.risk)];
        risk = top.risk;
        headline = (
            program + ": " + top.ref + " may threaten your plan."
            if risk == RiskLevel.WARNING
            else program + ": " + str(len(flagged)) + " official publication(s) worth following."
        );
        summary = (
            top.ref + " (" + top.published + ") names the topic and says '" + top.phrase + "': "
            + top.title[:220] + ". The rules only read the published summary: open the official "
            + "text to confirm what it changes and from when."
        );
        return BudgetAssessment(
            risk=risk,
            headline=headline,
            summary=summary,
            evidence=[signal_line(x) for x in signals[:5]],
            cited_refs=[x.ref for x in signals[:5]],
            confidence=0.5 if risk == RiskLevel.WARNING else 0.4
        );
    }
    refs = [r for r in [delta.baseline_ref, delta.current_ref] if r];
    evidence: list[str] = [];
    for d in docs {
        if d.kind == "budget" and d.amount_pen >= 0 {
            evidence.append(
                d.ref + " (" + d.published + "): FY" + str(d.fiscal_year) + " new awards " + soles(d.amount_pen)
            );
        }
    }
    for x in signals[:3] {
        evidence.append(signal_line(x));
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
            "No FY" + str(watch_year) + " budget figure has been published yet, and no publication about the topic contains a threat phrase."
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

"""Assess one topic; the model writes it when available, the rules otherwise. Returns the
assessment and who wrote it. With the model, only the budget figures are a floor: text
signals are keyword matches, so the model may dismiss them."""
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
    use_llm: bool,
    concern: str = "",
    signals: list[TextSignal] | None = None
) -> tuple[BudgetAssessment, str] {
    signals = signals or [];
    by_rules = rules_assessment(program, watch_year, expected_open, delta, docs, signals);
    if not use_llm or not llm_ready() {
        return (by_rules, "rules");
    }
    floor = rules_risk(delta);
    try {
        got = assess_budget_impact(
            person, plan, plan_deadline, program, watch_year, expected_open, as_of,
            concern or program, delta, [signal_line(x) for x in signals[:8]], docs
        );
        if risk_rank(got.risk) < risk_rank(floor) {
            got.risk = floor;
        }
        if not got.headline {
            got.headline = by_rules.headline;
        }
        if not got.cited_refs {
            got.cited_refs = by_rules.cited_refs;
        }
        return (got, "llm");
    } except Exception as e {
        log.warning("budget assessment fell back to rules: %s", e);
        return (by_rules, "rules");
    }
}

# ------------------------------------------------------------------ next steps

"""Congress committees by the sector a watch names (accent-free prefixes)."""
glob COMMITTEES: list[list[str]] = [
         ["educacion", "Comisión de Educación, Juventud y Deporte"],
         ["salud", "Comisión de Salud y Población"],
         ["trabajo", "Comisión de Trabajo y Seguridad Social"],
         ["vivienda", "Comisión de Vivienda y Construcción"],
         ["agrar", "Comisión Agraria"],
         ["desarrollo agrario", "Comisión Agraria"],
         ["inclusion", "Comisión de Inclusión Social y Personas con Discapacidad"],
         ["mujer", "Comisión de la Mujer y Familia"],
         ["cultura", "Comisión de Cultura y Patrimonio Cultural"],
         ["transportes", "Comisión de Transportes y Comunicaciones"]
     ],
     BUDGET_COMMITTEE: str = "Comisión de Presupuesto y Cuenta General de la República";

def committee_for(sector: str) -> str {
    s = fold(sector);
    for pair in COMMITTEES {
        if s and s.startswith(pair[0]) {
            return pair[1];
        }
    }
    return BUDGET_COMMITTEE;
}

"""The vetted steps of the replay watch (Anthony's real 2026 story), by where the call stands
on `as_of`: not open yet, open for applications, or closed and awaiting results. Dates
are PRONABEC's published schedule for the 2026 call."""
def demo_next_steps(as_of: str) -> list[NextStepDraft] {
    day = as_of or "9999-12-31";
    if day < "2026-09-01" {
        return [
            NextStepDraft(
                kind=StepKind.LEGAL,
                title="Ask PRONABEC in writing when the 2026 call opens",
                detail="File an access-to-information request under Ley N° 27806 asking whether the Beca Generación del Bicentenario 2026 call is financed and when it will open; the written reply documents the delay.",
                when="this week"
            ),
            NextStepDraft(
                kind=StepKind.ADVOCACY,
                title="Back the bills that would fund the call",
                detail="Write to the Comisión de Educación, Juventud y Deporte supporting the bills that guarantee the beca's execution and funding (e.g. Proyecto de Ley 14569/2025-CR), with your admission letter as an example of who is waiting.",
                when="this month"
            ),
            NextStepDraft(
                kind=StepKind.BACKUP_FUNDING,
                title="Secure backup funding for the first year",
                detail="Apply now to foundations, the university's fellowships and assistantships (GSI/GSRA) and external awards, so the Fall 2026 start does not depend on the call opening.",
                when="before your enrolment deposit"
            ),
            NextStepDraft(
                kind=StepKind.PLAN,
                title="Plan to apply later for the remaining years",
                detail="The call lets studies start between 1 Jul 2026 and 31 Dec 2027, so a late call can still fund later years of the programme: keep your documents ready.",
                when="ongoing"
            )
        ];
    }
    if day <= "2026-11-13" {
        left = 0;
        try {
            left = (datetime.date(2026, 11, 13) - datetime.date.fromisoformat(day)).days;
        } except Exception {
            left = 0;
        }
        return [
            NextStepDraft(
                kind=StepKind.PLAN,
                title="Apply before 13 Nov 2026, 23:59",
                detail="Only 20 scholarships this year: submit the application on PRONABEC's portal early in the 30 Oct - 13 Nov window rather than on the last day.",
                when=(str(left) + " days left: " if left > 0 else "") + "before 13 Nov 2026"
            ),
            NextStepDraft(
                kind=StepKind.PLAN,
                title="Gather the documents the bases require",
                detail="Admission letter, transcripts, ID and the forms listed in the bases (RDE N° 149-2026-MINEDU/VMGI-PRONABEC); check your university is on the eligible list.",
                when="this week"
            ),
            NextStepDraft(
                kind=StepKind.LEGAL,
                title="Watch for observations during subsanación",
                detail="Between 3 and 24 Nov 2026 PRONABEC can ask you to correct your file; check the portal and your email so an observation does not disqualify you.",
                when="3 - 24 Nov 2026"
            ),
            NextStepDraft(
                kind=StepKind.BACKUP_FUNDING,
                title="Keep your backup funding in place",
                detail="With 20 places for the whole country, keep the foundation support and university funding active until the results are out.",
                when="until 15 Dec 2026"
            )
        ];
    }
    after = [
        NextStepDraft(
            kind=StepKind.PLAN,
            title="Check the results on 15 Dec 2026",
            detail="PRONABEC publishes the selected candidates on 15 Dec 2026; if selected, accept the scholarship between 16 and 21 Dec 2026.",
            when="15 - 21 Dec 2026"
        ),
        NextStepDraft(
            kind=StepKind.LEGAL,
            title="Answer any pending observation by 24 Nov",
            detail="If PRONABEC observed your file, the subsanación phase closes on 24 Nov 2026; keep proof of what you submitted.",
            when="by 24 Nov 2026"
        ),
        NextStepDraft(
            kind=StepKind.BACKUP_FUNDING,
            title="Line up second-year funding in case you are not selected",
            detail="Renew the foundation support and ask your department about assistantships for the 2027-28 year before the results.",
            when="before 15 Dec 2026"
        )
    ];
    # the correction step only while the subsanación phase is still open
    return [x for x in after if day <= "2026-11-24" or not x.title.startswith("Answer any pending")];
}

"""Next steps that hold for any watch in Peru: the institutions come from the watch."""
def rules_next_steps(
    jurisdiction: str,
    program: str,
    agency: str,
    as_of: str,
    topic_kind: str = "program",
    sector: str = "",
    origin: str = "user"
) -> list[NextStepDraft] {
    if origin == "seed" and jurisdiction == "Peru" {
        return demo_next_steps(as_of);
    }
    who = agency or "the responsible agency";
    if jurisdiction != "Peru" {
        return [
            NextStepDraft(kind=StepKind.LEGAL, title="Request the official decision in writing", detail="File an access-to-information request with " + who + ".", when="this week"),
            NextStepDraft(kind=StepKind.PLAN, title="Prepare a fallback for your plan", detail="Work out what you would do if " + program + " changes as published.", when="this month")
        ];
    }
    committee = committee_for(sector);
    steps = [
        NextStepDraft(
            kind=StepKind.LEGAL,
            title="Ask " + who.split(" - ")[0] + " in writing what was decided",
            detail="File an access-to-information request under Ley N° 27806 (Transparencia y Acceso a la Información Pública) asking how the publication affects " + program + " and from when; the entity must answer within the legal deadline, and the reply documents the change.",
            when="this week"
        ),
        NextStepDraft(
            kind=StepKind.ADVOCACY,
            title="Write to the " + committee.split(",")[0] + " in Congress",
            detail="Send the " + committee + (" and the " + BUDGET_COMMITTEE if committee != BUDGET_COMMITTEE else "") + " the publication and how it affects you, and ask them to review it before it is voted or applied.",
            when="before the next vote"
        ),
        NextStepDraft(
            kind=StepKind.ADVOCACY,
            title="Coordinate with others affected",
            detail="Bring the publication to your union, guild, student or user association, so a joint request or statement carries more weight than an individual one.",
            when="this month"
        ),
        NextStepDraft(
            kind=StepKind.LEGAL,
            title="File a complaint with the Defensoría del Pueblo",
            detail="If the decision cuts a right or benefit you were already entitled to, the Defensoría can request information from " + who.split(" - ")[0] + " and mediate.",
            when="within 2 weeks"
        )
    ];
    k = fold(topic_kind);
    if k in ["scholarship", "grant", "benefit", "subsidy"] {
        steps.append(NextStepDraft(kind=StepKind.BACKUP_FUNDING, title="Line up an alternative way to pay", detail="Apply in parallel to another scholarship, grant or credit, so your plan does not depend on " + program + " alone.", when="now"));
    } elif k in ["salary", "pension", "job"] {
        steps.append(NextStepDraft(kind=StepKind.PLAN, title="Keep a record of your current terms", detail="Save your pay slips, contract or appointment resolution and the published norm, in case you need to file a claim.", when="this week"));
    } else {
        steps.append(NextStepDraft(kind=StepKind.PLAN, title="Prepare a fallback for your plan", detail="Work out what you would do if " + program + " changes as published, and what it would cost you.", when="this month"));
    }
    return steps;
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
    use_llm: bool,
    topic_kind: str = "program",
    sector: str = "",
    origin: str = "user",
    concern: str = ""
) -> tuple[list[NextStepDraft], str] {
    fallback = rules_next_steps(jurisdiction, program, agency, as_of, topic_kind, sector, origin);
    if not use_llm or not llm_ready() {
        return (fallback, "rules");
    }
    try {
        got = plan_next_steps(
            person, plan, plan_deadline, jurisdiction, program, agency, concern or program, headline, summary, as_of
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

# ------------------------------------------------------------------ drafting a watch

obj WatchDraft {
    has title: str = "",
        kind: str = "program",
        description: str = "",
        jurisdiction: str = "Peru",
        program: str = "",
        agency: str = "",
        institutions: list[str] = [],
        sector: str = "",
        keywords: list[str] = [],
        also_match: list[str] = [],
        gazette_query: str = "",
        threat_terms: list[str] = [],
        budget_line: str = "",
        watch_year: int = 0,
        expected_open: str = "",
        notes: str = "";
}

sem WatchDraft = "How ClearHorizon watches one public topic in Peru: what to search for in the official channels (El Peruano, gob.pe, Congreso) and what counts as a threat.";
sem WatchDraft.title = "Short name for the watch, e.g. 'Beca Generación del Bicentenario 2026' or 'Teacher salary scale 2026'.";
sem WatchDraft.kind = "One of: scholarship, salary, pension, benefit, program, regulation.";
sem WatchDraft.program = "The official name of the program, law or budget line, in Spanish as the government writes it.";
sem WatchDraft.agency = "The responsible entity, e.g. 'PRONABEC - Ministerio de Educación'.";
sem WatchDraft.institutions = "gob.pe institution slugs whose legal norms to read, taken from the known list when possible (1 to 3).";
sem WatchDraft.sector = "The ministry sector as El Peruano names the issuer, lower-case without accents: educacion, salud, trabajo y promocion del empleo, economia y finanzas, desarrollo e inclusion social, vivienda...";
sem WatchDraft.keywords = "3 to 6 precise Spanish search terms that appear in official titles about this topic (program names, acronyms, law names). Avoid generic words like 'presupuesto' or 'educación'.";
sem WatchDraft.also_match = "1 to 4 broader Spanish words that make a publication relevant without being searched (e.g. 'beca', 'docente').";
sem WatchDraft.gazette_query = "One precise query for El Peruano's full-text search: the program's acronym or a distinctive name.";
sem WatchDraft.threat_terms = "2 to 5 Spanish phrases specific to this topic that would signal a threat in an official summary (e.g. 'congela la escala magisterial').";
sem WatchDraft.budget_line = "The budget line whose funding matters, if any.";
sem WatchDraft.watch_year = "The fiscal year the plan depends on.";
sem WatchDraft.expected_open = "ISO date when the program opens its call or the plan needs it; empty if unknown.";
sem WatchDraft.notes = "One sentence on what you assumed or what the person should check.";

"""gob.pe institution slugs the drafting knows, with the sector El Peruano gives them."""
glob KNOWN_INSTITUTIONS: dict[str, list[str]] = {
         "pronabec": ["PRONABEC - Programa Nacional de Becas y Crédito Educativo", "educacion"],
         "minedu": ["Ministerio de Educación (MINEDU)", "educacion"],
         "sunedu": ["Superintendencia Nacional de Educación Superior Universitaria (SUNEDU)", "educacion"],
         "concytec": ["Consejo Nacional de Ciencia, Tecnología e Innovación (CONCYTEC)", "presidencia del consejo de ministros"],
         "minsa": ["Ministerio de Salud (MINSA)", "salud"],
         "essalud": ["Seguro Social de Salud (EsSalud)", "trabajo y promocion del empleo"],
         "mtpe": ["Ministerio de Trabajo y Promoción del Empleo (MTPE)", "trabajo y promocion del empleo"],
         "servir": ["Autoridad Nacional del Servicio Civil (SERVIR)", "presidencia del consejo de ministros"],
         "onp": ["Oficina de Normalización Previsional (ONP)", "economia y finanzas"],
         "midis": ["Ministerio de Desarrollo e Inclusión Social (MIDIS)", "desarrollo e inclusion social"],
         "vivienda": ["Ministerio de Vivienda, Construcción y Saneamiento", "vivienda, construccion y saneamiento"],
         "midagri": ["Ministerio de Desarrollo Agrario y Riego (MIDAGRI)", "desarrollo agrario y riego"],
         "mimp": ["Ministerio de la Mujer y Poblaciones Vulnerables (MIMP)", "mujer y poblaciones vulnerables"],
         "cultura": ["Ministerio de Cultura", "cultura"],
         "mef": ["Ministerio de Economía y Finanzas (MEF)", "economia y finanzas"]
     };

def known_institution_lines -> list[str] {
    return [k + ": " + v[0] for (k, v) in KNOWN_INSTITUTIONS.items()];
}

def draft_watch_profile(
    request: str,
    person: str,
    plan: str,
    today: str,
    known_institutions: list[str]
) -> WatchDraft by llm(temperature=0.2);

sem draft_watch_profile = "Turn what the person asked to watch into a watch profile for Peru's official channels. Prefer institutions from the known list; name real programs, laws and agencies only, never invented ones. Write search terms in Spanish, the way official titles write them.";
sem draft_watch_profile.request = "What the person wants to be alerted about, in their own words (any language).";
sem draft_watch_profile.today = "Today's date (ISO), to resolve 'next year' and similar.";
sem draft_watch_profile.known_institutions = "gob.pe slugs ClearHorizon can read, with the entity's name.";

"""Concepts the offline drafting recognises: words in the request (accent-free) that map
to institutions, keywords and the kind of watch. Order matters: earlier concepts win
the agency and the gazette query."""
glob CONCEPTS: list[dict[str, any]] = [
         {"when": ["beca", "scholarship", "pronabec"], "kind": "scholarship", "inst": ["pronabec"], "agency": "PRONABEC - Ministerio de Educación", "keywords": ["PRONABEC"], "also": ["beca"], "query": "PRONABEC", "threats": ["sin financiamiento para nuevas becas"]},
         {"when": ["docente", "profesor", "maestro", "teacher", "magisteri"], "kind": "", "inst": ["minedu"], "agency": "Ministerio de Educación (MINEDU)", "keywords": ["Ley de Reforma Magisterial", "Carrera Pública Magisterial"], "also": ["docente", "magisterial"], "query": "magisterial", "threats": []},
         {"when": ["sueldo minimo", "salario minimo", "remuneracion minima", "minimum wage"], "kind": "salary", "inst": ["mtpe"], "agency": "Ministerio de Trabajo y Promoción del Empleo (MTPE)", "keywords": ["Remuneración Mínima Vital"], "also": ["remuneracion minima"], "query": "Remuneración Mínima Vital", "threats": []},
         {"when": ["sueldo", "salario", "salary", "remuneracion", "pay ", "wage"], "kind": "salary", "inst": [], "agency": "", "keywords": [], "also": ["remuneracion"], "query": "", "threats": ["congela remuneraciones", "reduce la remuneracion", "suspende el pago"]},
         {"when": ["bono", "subsidio", "subsidy", "pension 65", "juntos", "midis"], "kind": "benefit", "inst": ["midis"], "agency": "Ministerio de Desarrollo e Inclusión Social (MIDIS)", "keywords": ["MIDIS"], "also": ["bono", "subsidio"], "query": "MIDIS", "threats": []},
         {"when": ["pension", "jubilacion", "retire", "onp"], "kind": "pension", "inst": ["onp"], "agency": "Oficina de Normalización Previsional (ONP)", "keywords": ["Sistema Nacional de Pensiones", "ONP"], "also": ["pension"], "query": "ONP", "threats": []},
         {"when": ["medico", "enfermer", "doctor", "nurse", "salud", "health", "hospital"], "kind": "", "inst": ["minsa"], "agency": "Ministerio de Salud (MINSA)", "keywords": ["MINSA"], "also": ["salud"], "query": "MINSA", "threats": []},
         {"when": ["universidad", "university", "sunedu"], "kind": "", "inst": ["sunedu"], "agency": "SUNEDU", "keywords": ["SUNEDU"], "also": ["universidad"], "query": "SUNEDU", "threats": []},
         {"when": ["vivienda", "techo propio", "housing", "mivivienda"], "kind": "benefit", "inst": ["vivienda"], "agency": "Ministerio de Vivienda, Construcción y Saneamiento", "keywords": ["Techo Propio", "Fondo MIVIVIENDA"], "also": ["vivienda"], "query": "Techo Propio", "threats": []}
     ],
     STOPWORDS: list[str] = [
         "i", "im", "am", "a", "an", "the", "is", "are", "be", "been", "to", "of", "in", "on", "for", "and", "or", "if",
         "my", "me", "we", "our", "it", "this", "that", "with", "about", "want", "would", "like", "know", "tell",
         "interested", "interest", "alert", "alerted", "notify", "notified", "watch", "monitor", "follow", "when",
         "congress", "plans", "plan", "reduce", "cut", "cuts", "teacher", "salary", "pay", "will", "there", "any",
         "news", "changes", "change", "get", "please", "so", "can", "could", "should", "do", "does", "not",
         "yo", "soy", "estoy", "me", "mi", "mis", "interesa", "quiero", "saber", "seguir", "monitorear", "avisame",
         "avisen", "alertar", "alerten", "si", "que", "el", "la", "los", "las", "un", "una", "de", "del", "en", "y",
         "o", "para", "por", "con", "sobre", "congreso", "planea", "reducir", "recortar", "mi", "sueldo", "salario",
         "cuando", "hay", "algun", "cambio", "cambios", "noticias", "docente", "profesor", "profesora", "maestro"
     ],
     CONNECTORS: list[str] = ["de", "del", "la", "las", "los", "y", "para", "el"];

"""Runs of meaningful words in the request ('beca generacion del bicentenario'), which
become search terms when they are at least two words long."""
def request_phrases(request: str) -> list[str] {
    words = re.findall("[\\w'-]+", request);
    runs: list[list[str]] = [];
    cur: list[str] = [];
    for w in words {
        f = fold(w).replace("'", "");
        if re.fullmatch("(19|20)\\d\\d", f) {
            if cur {
                runs.append(cur);
            }
            cur = [];
            continue;
        }
        if f in CONNECTORS and cur {
            cur.append(w);
            continue;
        }
        if f in STOPWORDS or len(f) < 3 {
            if cur {
                runs.append(cur);
            }
            cur = [];
            continue;
        }
        cur.append(w);
    }
    if cur {
        runs.append(cur);
    }
    out: list[str] = [];
    for run in runs {
        end = len(run);
        while end > 0 and fold(run[end - 1]) in CONNECTORS {
            end -= 1;
        }
        if end >= 2 {
            out.append(" ".join(run[:end]));
        }
    }
    return out;
}

"""The offline draft: concepts the request mentions, plus its own multi-word phrases."""
def rules_watch_profile(request: str, today: str) -> WatchDraft {
    f = fold(request) + " ";
    d = WatchDraft(description=request.strip(), jurisdiction="Peru", kind="program");
    for c in CONCEPTS {
        if not [w for w in c["when"] if w in f] {
            continue;
        }
        if c["kind"] and (d.kind == "program" or c["kind"] == "salary") {
            d.kind = c["kind"];
        }
        for i in c["inst"] {
            if i not in d.institutions {
                d.institutions.append(i);
            }
        }
        if c["agency"] and not d.agency {
            d.agency = c["agency"];
        }
        if c["query"] and not d.gazette_query {
            d.gazette_query = c["query"];
        }
        d.keywords.extend([k for k in c["keywords"] if k not in d.keywords]);
        d.also_match.extend([k for k in c["also"] if k not in d.also_match]);
        d.threat_terms.extend([k for k in c["threats"] if k not in d.threat_terms]);
    }
    phrases = request_phrases(request);
    d.keywords = phrases[:2] + d.keywords;
    if d.kind == "salary" and "minedu" in d.institutions {
        d.keywords.append("escala magisterial");
        d.threat_terms.append("congela la escala magisterial");
    }
    years = re.findall("\\b(20\\d\\d)\\b", request);
    d.watch_year = int(years[0]) if years else int(today[:4]);
    first = d.institutions[0] if d.institutions else "";
    d.sector = KNOWN_INSTITUTIONS[first][1] if first in KNOWN_INSTITUTIONS else "";
    d.program = phrases[0].title() if phrases else (d.keywords[0] if d.keywords else request.strip()[:80]);
    d.title = (d.program + " " + str(d.watch_year)) if d.program and str(d.watch_year) not in d.program else d.program;
    d.budget_line = d.program if d.kind in ["scholarship", "benefit", "program"] else "";
    if not d.keywords and not d.gazette_query {
        d.notes = "The offline draft found nothing it recognises: add the program's official name and its agency's acronym as keywords.";
    } else {
        d.notes = "Drafted by keyword rules (no model): check the keywords and institutions before saving.";
    }
    return d;
}

def iso_or_empty(s: str) -> str {
    try {
        return datetime.date.fromisoformat((s or "").strip()[:10]).isoformat();
    } except Exception {
        return "";
    }
}

def clean_list(xs: list[str], limit: int) -> list[str] {
    out: list[str] = [];
    for x in xs or [] {
        v = str(x).strip();
        if v and fold(v) not in [fold(o) for o in out] {
            out.append(v);
        }
    }
    return out[:limit];
}

"""Make any draft (model, rules, or the person's form) safe to store and search with."""
def normalize_draft(d: WatchDraft, today: str) -> WatchDraft {
    d.title = (d.title or d.program or d.description or "Untitled watch").strip()[:120];
    d.kind = fold(d.kind).strip() or "program";
    d.jurisdiction = (d.jurisdiction or "Peru").strip();
    d.program = (d.program or d.title).strip()[:200];
    d.institutions = clean_list(
        [re.sub("[^a-z0-9-]", "", fold(i).strip().strip("/").split("/")[-1]) for i in d.institutions], 4
    );
    d.sector = fold(d.sector).strip();
    if not d.sector and d.institutions and d.institutions[0] in KNOWN_INSTITUTIONS {
        d.sector = KNOWN_INSTITUTIONS[d.institutions[0]][1];
    }
    d.keywords = clean_list(d.keywords, 8);
    d.also_match = clean_list(d.also_match, 6);
    d.threat_terms = clean_list(d.threat_terms, 8);
    d.gazette_query = (d.gazette_query or "").strip();
    if not d.watch_year or d.watch_year < 2000 or d.watch_year > 2100 {
        d.watch_year = int(today[:4]);
    }
    d.expected_open = iso_or_empty(d.expected_open);
    return d;
}

"""Draft a watch from what the person typed. Returns the draft and who wrote it."""
def draft_watch(request: str, person: str, plan: str, today: str, use_llm: bool) -> tuple[WatchDraft, str] {
    fallback = normalize_draft(rules_watch_profile(request, today), today);
    if not use_llm or not llm_ready() {
        return (fallback, "rules");
    }
    try {
        got = draft_watch_profile(request, person, plan, today, known_institution_lines());
        got.description = request.strip();
        got = normalize_draft(got, today);
        if got.keywords or got.gazette_query {
            return (got, "llm");
        }
    } except Exception as e {
        log.warning("watch drafting fell back to rules: %s", e);
    }
    return (fallback, "rules");
}
