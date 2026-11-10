# Labeling guide

Each row of `labels.csv` is one official document (a gazette norm from El Peruano or a bill from Congress). The label says **how the document affects a watched topic**. The classifier is scored against these labels.

## Topics

| key | what it covers |
|---|---|
| `beca-generacion-bicentenario` | PRONABEC's Beca Generación del Bicentenario: master's and doctorate abroad, formerly Beca Presidente de la República |
| `pronabec` | any PRONABEC scholarship or education credit (Beca 18, Permanencia, postgraduate, credit, …) |

When a document fits both topics, put the more specific one (`beca-generacion-bicentenario`) in the `topic` column and mention the other in `notes`.

## Labels: pick exactly one

| label | use it when the document… | examples |
|---|---|---|
| `budget_cut` | **reduces** money available to the topic's program: a lower allocation, an annulment, or a transfer **out** of PRONABEC/the program | DS transferring credits *from* Minedu/PRONABEC to another entity |
| `budget_omission` | shows the program gets **no** money where it previously did, or states that funding is absent so the program cannot run | "no call this year for lack of budget"; a budget that leaves the program out |
| `budget_increase` | **adds** money to the topic's program: a transfer **in**, a supplementary credit, a higher allocation | DS authorizing a *transferencia de partidas a favor* of PRONABEC for scholarships |
| `new_rule` | is an official rule, resolution or decision **about the topic's program** that is not mainly about money | approval of bases, calendars, requirements, results lists, regulations, appointments *inside* PRONABEC that change how the program runs |
| `bill_progress` | is a **bill** (Congress) about the topic's program | a bill to guarantee funding for Beca Generación del Bicentenario |
| `not_relevant` | does not affect any watched topic | anything else, including near misses: "Escuelas Bicentenario", the bicentennial celebrations, other ministries' training grants, a university's internal *becas*, a generic Minedu norm with no PRONABEC effect |

### Rules of thumb

- Judge the **document itself**, not what you know happened later.
- A bill is always `bill_progress` when it concerns a watched topic, even when the bill is about money.
- A money transfer that merely passes through Minedu without touching PRONABEC's scholarships or credits is `not_relevant`.
- Routine administrative acts (an appointment, a delegation of powers, a travel authorization) are `not_relevant` unless they change how the scholarship runs.
- If you can't decide from the document text, use `not_relevant` and explain in `notes`.

## Columns

| column | meaning |
|---|---|
| `doc_id` | file name of the document in `eval/docs/` (without `.json`) |
| `source` | `elperuano` or `congreso` |
| `url` | official URL (open it to read the original) |
| `title` | title as recorded |
| `published` | publication or filing date |
| `topic` | topic key the label refers to; empty for `not_relevant` |
| `label` | one of the six labels |
| `labeled_by` | `draft` = proposed by the assistant; put your name or initials when you set or change the label |
| `verified` | `yes` when a human has checked the label. **Only `yes` rows count toward accuracy.** Use `no` to exclude a row on purpose |
| `notes` | reasoning, doubts, cross-topic remarks |

## How to verify

1. Open `labels.csv` in a spreadsheet.
2. For each row, open `url` (or read `eval/docs/<doc_id>.json`), check `label` and `topic`, fix them if needed, and set `labeled_by` to yourself and `verified` to `yes`.
3. Run `jac run cli eval` (keyword baseline, no API key needed).

Keyword lists and prompts must not be tuned using these documents (see `README.md` in this folder).
