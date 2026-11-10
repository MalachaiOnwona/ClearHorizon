"""Deterministic year-over-year rules. These implement BACKTEST_RULES.md exactly;
the thresholds below are the ones fixed there before any replay ran."""
import re;
import unicodedata;
import from core.graph { BudgetLine }

glob CUT_HIGH: float = -0.20,
     CUT_MEDIUM: float = -0.05,
     INCREASE_MIN: float = 0.05,
     AUTH_STEMS: list[str] = [
         "autoriza",
         "asigna",
         "financia",
         "transfiere",
         "transferencia",
         "destina",
         "recursos"
     ];

"""One signal a rule produced for one topic."""
obj Finding {
    has signal: str = "",
        severity: str = "low",
        line_key: str = "",
        line_name: str = "",
        before: float = 0.0,
        after: float = 0.0,
        change: float = 0.0,
        summary: str = "",
        evidence: str = "";
}

def fmt_soles(x: float) -> str {
    return "S/ " + f"{x:,.0f}";
}

def fmt_pct(x: float) -> str {
    return f"{x * 100:+.1f}%";
}

"""Rule 1: compare one budget line between year Y-1 (prev) and year Y (cur)."""
def classify_line_change(prev_pia: float, cur_pia: float | None) -> tuple[str, str, float] {
    if prev_pia > 0 and (cur_pia is None or cur_pia == 0) {
        return ("budget_omission", "high", -1.0);
    }
    if cur_pia is None {
        return ("", "", 0.0);
    }
    if prev_pia <= 0 {
        return ("", "", 0.0);
    }
    change = (cur_pia - prev_pia) / prev_pia;
    if change <= CUT_HIGH {
        return ("budget_cut", "high", change);
    }
    if change <= CUT_MEDIUM {
        return ("budget_cut", "medium", change);
    }
    if change >= INCREASE_MIN {
        return ("budget_increase", "low", change);
    }
    return ("", "", change);
}

"""Apply rule 1 to every line a topic maps to. prev/cur are the two PIA snapshots."""
def diff_budget_lines(
    topic_lines: list[str], prev: list[BudgetLine], cur: list[BudgetLine], prev_year: int, cur_year: int
) -> list[Finding] {
    prev_by: dict[str, BudgetLine] = {};
    for ln in prev {
        prev_by[ln.key] = ln;
    }
    cur_by: dict[str, BudgetLine] = {};
    for ln in cur {
        cur_by[ln.key] = ln;
    }
    out: list[Finding] = [];
    for key in topic_lines {
        p = prev_by.get(key);
        if p is None {
            continue;
        }
        c = cur_by.get(key);
        cur_pia: float | None = c.pia if c is not None else None;
        (signal, severity, change) = classify_line_change(p.pia, cur_pia);
        if not signal {
            continue;
        }
        after = cur_pia if cur_pia is not None else 0.0;
        name = p.name or key;
        if signal == "budget_omission" {
            summary = f"{name}: funded with {fmt_soles(p.pia)} in {prev_year}, no opening budget (PIA) in {cur_year}.";
        } elif signal == "budget_cut" {
            summary = f"{name}: opening budget cut {fmt_pct(change)}, {fmt_soles(p.pia)} ({prev_year}) to {fmt_soles(after)} ({cur_year}).";
        } else {
            summary = f"{name}: opening budget up {fmt_pct(change)}, {fmt_soles(p.pia)} ({prev_year}) to {fmt_soles(after)} ({cur_year}).";
        }
        out.append(
            Finding(
                signal=signal,
                severity=severity,
                line_key=key,
                line_name=name,
                before=p.pia,
                after=after,
                change=change,
                summary=summary,
                evidence=f"MEF PIA line {key}: {prev_year}={p.pia:.0f}, {cur_year}={after:.0f}"
            )
        );
    }
    return out;
}

"""Lowercase, strip accents, repair PDF ligature splits ('ﬁ n' -> 'fin')."""
def normalize(text: str) -> str {
    t = text.replace("ﬁ ", "fi").replace("ﬂ ", "fl");
    t = unicodedata.normalize("NFKD", t);
    t = "".join([ch for ch in t if not unicodedata.combining(ch)]);
    t = re.sub(r"\s+", " ", t);
    return t.lower();
}

glob PROVISION_RE: str = r"(?m)^\s*(Art[ií]culo\s+\d+[\.\-º°]*|(?:PRIMERA|SEGUNDA|TERCERA|CUARTA|QUINTA|SEXTA|S[EÉ]PTIMA|OCTAVA|NOVENA|D[EÉ]CIMA|UND[EÉ]CIMA|DUOD[EÉ]CIMA|VIG[EÉ]SIMA|TRIG[EÉ]SIMA|CUADRAG[EÉ]SIMA|QUINCUAG[EÉ]SIMA|SEXAG[EÉ]SIMA|SEPTUAG[EÉ]SIMA|OCTOG[EÉ]SIMA|NONAG[EÉ]SIMA|CENT[EÉ]SIMA)[A-ZÁÉÍÓÚ ]*\.)";

"""Split a law's text into provisions (articles and numbered complementary provisions)."""
def split_provisions(text: str) -> list[str] {
    starts = [m.start() for m in re.finditer(PROVISION_RE, text)];
    if not starts {
        return [text] if text.strip() else [];
    }
    out: list[str] = [];
    for (i, s) in enumerate(starts) {
        e = starts[i + 1] if i + 1 < len(starts) else len(text);
        chunk = text[s:e].strip();
        if chunk {
            out.append(chunk);
        }
    }
    return out;
}

"""Provisions of a law that authorize funding for a topic (rule 2)."""
def topic_authorizations(text: str, terms: list[str]) -> list[str] {
    wanted = [normalize(t) for t in terms if t.strip()];
    out: list[str] = [];
    if not wanted {
        return out;
    }
    for prov in split_provisions(text) {
        n = normalize(prov);
        if not any([w in n for w in wanted]) {
            continue;
        }
        if any([stem in n for stem in AUTH_STEMS]) {
            out.append(prov);
        }
    }
    return out;
}

"""Rule 2: an authorization the previous year's law had is missing from this year's."""
def diff_budget_laws(
    terms: list[str], prev_text: str, cur_text: str, prev_year: int, cur_year: int
) -> list[Finding] {
    before = topic_authorizations(prev_text, terms);
    after = topic_authorizations(cur_text, terms);
    if before and not after {
        first = re.sub(r"\s+", " ", before[0])[:280];
        return [
            Finding(
                signal="law_authorization_missing",
                severity="high",
                before=float(len(before)),
                after=0.0,
                summary=f"The {cur_year} budget law has no provision funding this program; the {prev_year} law had {len(before)}.",
                evidence=f"{prev_year} law: \"{first}...\""
            )
        ];
    }
    return [];
}
