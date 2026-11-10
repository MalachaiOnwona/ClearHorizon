# Fixtures

**Everything in this directory is a FIXTURE**: a recorded snapshot of an official source, used by tests and by the backtest. None of it is live data, and none of it was written by hand.

Each `*.json` file was produced by `jac run cli record <source>`, which runs the real adapter's `fetch()` once and stores what it returned:

| Field | Meaning |
|---|---|
| `FIXTURE` | banner marking the file as a fixture |
| `source_key` | the adapter that fetched it |
| `url` | the official source URL (alerts link here) |
| `retrieved_at` | when it was fetched (UTC) |
| `sha256` | sha256 of `body` as retrieved |
| `available_on` | the date the content became public at the source |
| `meta` | adapter metadata. For budget laws, `pdf_sha256` is the hash of the original PDF |
| `body` | the payload `parse()` reads |

## `mef-budget/`

| File | What it is |
|---|---|
| `budget_pia-{2024,2025,2026}-117-1438.json` | PRONABEC (Minedu executing unit 117-1438) opening budget (PIA) by product and activity, read from MEF Consulta Amigable. PIA does not change after approval, so a snapshot taken in Nov 2026 shows the same PIA that was published at the start of each fiscal year. `available_on` is 1 January of the fiscal year. |
| `budget_law-2024-Ley_N_31953.json` | Text of Ley N° 31953 (FY2024 budget law), El Peruano separata of 6 Dec 2023, as hosted on gob.pe |
| `budget_law-2025-Ley_N_32185.json` | Text of Ley N° 32185 (FY2025), El Peruano of 11 Dec 2024, as published by MEF |
| `budget_law-2026-Ley_N_32513.json` | Text of Ley N° 32513 (FY2026), El Peruano of 4 Dec 2025, as published by MEF |

Law texts were extracted from the PDFs with pypdf. Ligature and spacing artifacts of the PDF text layer are left as extracted; the rules normalize them.

To refresh them, run `jac run cli record mef-budget --as-of 2025-06-01` and `--as-of 2026-06-01`.

## `elperuano/`

`gazette_day-*.json` holds the El Peruano listings (Normas Legales and Edición Extraordinaria) for 2–4 Dec 2025, including the full text of norms whose summary or issuing entity mentions an education or scholarship term. They were recorded with `jac run cli record elperuano --as-of 2025-12-04`.

## `congreso/`

`bill_list-*.json` holds bills matching `beca`, `pronabec` or `bicentenario` for the 2026–2031 Chamber of Deputies (D), the Senate (S), and the 2021–2026 unicameral Congress (C), with their status at recording time. They were recorded with `jac run cli record congreso`.

## `mef-opendata/`

`budget_pia_meta-{2024,2025,2026}-117-1438.json` are extracts of MEF's open-data spending files (`fs.datosabiertos.mef.gob.pe/datastorefiles/<year>-Gasto*.csv`, about 9–10 GB each). Each one is the full file streamed, filtered to the rows of executing unit PROGRAMA NACIONAL DE BECAS Y CREDITO EDUCATIVO, with `MONTO_PIA` summed by FINALIDAD (the META level, finer than Consulta Amigable). `source_file_sha256` is the hash of the whole streamed file.

Regenerate with `jac run scripts/mef_opendata.jac <year> <file>`. These files are evidence for the open issue in BACKTEST_RULES.md and are not used by the pipeline.
