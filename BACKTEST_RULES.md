# Backtest rules, fixed before any replay

These rules were written and committed before the backtest fixtures were collected and before any replay ran. They must not be changed to make the backtest pass. If a rule changes later, the change gets its own commit explaining why, and the backtest result before and after is reported.

## What the backtest checks

**Case:** PRONABEC's *Beca Generación del Bicentenario* (government-funded master's and doctorate abroad at top-ranked universities).
- The FY2026 budget (Ley N° 32513, Ley de Presupuesto del Sector Público para el Año Fiscal 2026, approved by Congress in November 2025) did not fund a new 2026 call.
- No call opened in early 2026.

**Pass:** at least one **funding-risk alert** for topic `beca-generacion-bicentenario` is raised from an official document, on a date **before the expected opening** of the 2026 call.

**Negative control:** replaying the FY2025 cycle (the 2025 call did open) must raise **no** funding-risk alert for the topic. If it does, the backtest reports a false positive and fails.

**Funding-risk alerts:** only `budget_omission`, `budget_cut` and `law_authorization_missing` count. A document that merely mentions the topic (for example a gazette notice or a bill) is never a pass.

Each alert prints: signal, date raised, days before expected opening, and the official URL of the specific document.

## Signal 1: budget line diff (MEF PIA, year over year)

The source is MEF Consulta Amigable (`apps5.mineco.gob.pe/transparencia/Navegador`), activities/projects view, PIA (Presupuesto Institucional de Apertura).

A line item is keyed by (executing unit, product/project, activity). PIA(Y) is compared with PIA(Y-1) in nominal soles:

| Condition | Signal | Severity |
|---|---|---|
| PIA(Y-1) > 0 and the line is absent in Y or PIA(Y) = 0 | `budget_omission` | high |
| change ≤ −20% | `budget_cut` | high |
| −20% < change ≤ −5% | `budget_cut` | medium |
| −5% < change < +5% | no signal | — |
| change ≥ +5% | `budget_increase` (informational, **not** funding-risk) | low |

**The document date** of PIA(Y) is the first day of fiscal year Y. That's when the PIA takes effect and appears in Consulta Amigable. PIA does not change after approval (the modified budget is PIM), so a snapshot taken later shows the same PIA.

### Topic mapping (which lines belong to the scholarship)

Topic `beca-generacion-bicentenario` maps to:
- executing unit `117-1438` PROGRAMA NACIONAL DE BECAS Y CREDITO EDUCATIVO (Minedu, pliego 010)
- product `3000885` ENTREGA DE BECA DE EDUCACION SUPERIOR A POBLACION CON ALTO RENDIMIENTO ACADEMICO
- activity `5004963` ENTREGA DE BECA INTEGRAL EN LA MODALIDAD ESPECIAL

**Why this line:** Beca Generación del Bicentenario is one of PRONABEC's special-modality scholarships (becas especiales), so its awards are funded from the special-modality activity. The activity-level view is the finest public granularity in Consulta Amigable; the scholarship has no line of its own there.

**Lines deliberately not mapped:**
- `5006319` APLICACION DE MECANISMOS DE SELECCION Y ADJUDICACION DE LA BECA EN EDUCACION SUPERIOR. It funds selection for all PRONABEC scholarships (Beca 18 and others), not this one.
- `5004960` (ordinary modality) and `5006318` (permanence). Those are other scholarships.

**Disclosure:** before writing these rules, the author and the user had already seen activity-level PIA totals for 2023–2026:
- `5004963` went 204.0M (2024) → 305.6M (2025) → 288.4M (2026).
- `5006319` went 9.5M (2024) → 2.7M (2025) → 10.5M (2026).

Under these rules:
- The FY2026 `5004963` change (−5.6%) is a medium `budget_cut`.
- Had `5006319` been mapped, the FY2025 negative control would have produced a high `budget_cut` (−72%).

It is excluded for the reason above, not for that outcome. The backtest prints it as an unmapped line for transparency.

## Signal 2: budget-law authorization diff

The source is the text of the annual Ley de Presupuesto as published in El Peruano.

1. The text is split into provisions (articles and complementary provisions).
2. A provision **mentions the topic** if it contains `Generación del Bicentenario` (accent- and case-insensitive).
3. A mentioning provision is an **authorization** if it also contains one of: `autoriza`, `asigna`, `financia`, `transfiere`, `transferencia`, `destina`, `recursos` (accent- and case-insensitive, stems).

| Condition | Signal | Severity |
|---|---|---|
| law(Y-1) has ≥1 authorization for the topic and law(Y) has none | `law_authorization_missing` | high |
| any other case | no signal | — |

The document date is the law's publication date in El Peruano.

## Expected opening date

**FY2026 cycle:** the expected opening of the 2026 call is the anniversary of the 2025 call's official opening, the date of the PRONABEC resolution approving the 2025 bases (RDE N° 022-2025-MINEDU/VMGI-PRONABEC). The exact date is taken from that official document.

**FY2025 negative control:** the expected opening is the 2025 call's actual official opening date.

## Fixtures

Every fixture file is a snapshot of an official document or official data, stored with:
- a `FIXTURE` marker
- its official source URL
- the retrieval timestamp
- the sha256 of the retrieved content

Nothing is synthesized. If a needed document cannot be retrieved, the backtest reports the gap rather than substituting data.
