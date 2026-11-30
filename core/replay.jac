"""Historical replay set: "The Anthony Case".

A Peruvian engineer is admitted to a U.S. master's programme and plans to fund it with
PRONABEC's Beca Generación del Bicentenario (fully funded graduate study at top-ranked
universities abroad). The 2025 call never opened: the 2025 budget carried no money for
new awards.

The documents below replay that timeline across the three official channels the monitor
reads (public budget, state decrees, legislative motions). Instrument names and the
portals they link to are the real public channels; the soles figures and several
document details are ILLUSTRATIVE reconstructions for the demo, flagged with
`provenance = "replay"`, and must be checked against MEF's Consulta Amigable and
El Peruano before being quoted as fact. Replaying with an `as_of` date lets the walker
see only what had been published by then, which is how the project proves its first
success metric: the alert fires months before the call was due to open.
"""
glob URL_EL_PERUANO: str = "https://busquedas.elperuano.pe/",
     URL_MEF_CONSULTA: str = "https://apps5.mineco.gob.pe/transparencia/Navegador/default.aspx",
     URL_CONGRESO: str = "https://wb2server.congreso.gob.pe/spley-portal/",
     URL_PRONABEC: str = "https://www.gob.pe/pronabec",
     USER_SEED: dict[str, str] = {
         "id": "u-anthony",
         "name": "Anthony",
         "country": "Peru",
         "profile": "First-generation Peruvian engineer, admitted to a master's programme at the University of Michigan.",
         "plan": "Start a fully funded master's in the United States in Fall 2025, paid for by PRONABEC's Beca Generación del Bicentenario 2025. Admission is secured; the scholarship call is expected in the first half of 2025.",
         "plan_deadline": "2025-06-30"
     },
     TOPIC_SEED: dict[str, any] = {
         "id": "t-bgb-2025",
         "title": "Beca Generación del Bicentenario 2025",
         "kind": "scholarship",
         "jurisdiction": "Peru",
         "program": "Beca Generación del Bicentenario (graduate study abroad)",
         "agency": "PRONABEC - Ministerio de Educación",
         "keywords": [
             "PRONABEC",
             "Generación del Bicentenario",
             "becas de posgrado",
             "Ministerio de Educación",
             "presupuesto"
         ],
         "watch_year": 2025,
         "expected_open": "2025-03-15",
         "description": "Beca Generación del Bicentenario 2025: will the 2025 call be funded?",
         "institutions": ["pronabec"],
         "sector": "educacion",
         "gazette_query": "PRONABEC",
         "also_match": ["beca"],
         "threat_terms": ["sin financiamiento para nuevas becas"],
         "budget_line": "PRONABEC - Beca Generación del Bicentenario, new awards"
     },
     SOURCE_SEED: list[dict[str, str]] = [
         {
             "id": "src-budget",
             "kind": "budget",
             "name": "Public budget",
             "publisher": "Ministerio de Economía y Finanzas (MEF) / Congreso",
             "url": URL_MEF_CONSULTA,
             "cadence": "Budget bill by 30 Aug, law by December, execution monthly"
         },
         {
             "id": "src-decree",
             "kind": "decree",
             "name": "Official state decrees",
             "publisher": "Diario Oficial El Peruano",
             "url": URL_EL_PERUANO,
             "cadence": "Daily"
         },
         {
             "id": "src-motion",
             "kind": "motion",
             "name": "Legislative motions",
             "publisher": "Congreso de la República",
             "url": URL_CONGRESO,
             "cadence": "Weekly sessions"
         }
     ],
     DOCUMENT_SEED: list[dict[str, any]] = [
         {
             "id": "doc-law-2024",
             "source": "src-budget",
             "kind": "budget",
             "ref": "Ley N° 31953",
             "title": "Ley de Presupuesto del Sector Público para el Año Fiscal 2024",
             "published": "2023-12-06",
             "fiscal_year": 2024,
             "line_item": "PRONABEC - Beca Generación del Bicentenario, new awards (illustrative figure)",
             "amount_pen": 140000000.0,
             "excerpt": "The 2024 budget funds PRONABEC's graduate scholarships abroad, including a new Generación del Bicentenario call and continuity for current scholars.",
             "url": URL_MEF_CONSULTA
         },
         {
             "id": "doc-call-2024",
             "source": "src-decree",
             "kind": "decree",
             "ref": "Resolución Directoral Ejecutiva (PRONABEC)",
             "title": "Approval of the rules (bases) for the Beca Generación del Bicentenario 2024 call",
             "published": "2024-03-12",
             "fiscal_year": 2024,
             "line_item": "",
             "amount_pen": -1.0,
             "excerpt": "PRONABEC approves the bases of the 2024 call: fully funded master's and doctoral study at top-ranked universities abroad; applicants must already hold an admission letter.",
             "url": URL_PRONABEC
         },
         {
             "id": "doc-bill-2025",
             "source": "src-budget",
             "kind": "budget",
             "ref": "Proyecto de Ley de Presupuesto del Sector Público para el Año Fiscal 2025",
             "title": "Executive's 2025 budget bill, submitted to Congress",
             "published": "2024-08-30",
             "fiscal_year": 2025,
             "line_item": "PRONABEC - Beca Generación del Bicentenario, new awards (illustrative figure)",
             "amount_pen": 0.0,
             "excerpt": "The bill keeps funding for the continuity of current PRONABEC scholars, but no line finances a new Generación del Bicentenario call in 2025. Education spending is reprioritised under fiscal consolidation.",
             "url": URL_CONGRESO
         },
         {
             "id": "doc-motion-2024",
             "source": "src-motion",
             "kind": "motion",
             "ref": "Comisión de Presupuesto - sustentación del pliego Educación (illustrative)",
             "title": "Budget committee hearing on the Education ministry's 2025 allocation",
             "published": "2024-10-08",
             "fiscal_year": 2025,
             "line_item": "",
             "amount_pen": -1.0,
             "excerpt": "Members ask the ministry why graduate scholarships abroad have no new-award funding for 2025; no amendment restoring the line is adopted.",
             "url": URL_CONGRESO
         },
         {
             "id": "doc-law-2025",
             "source": "src-budget",
             "kind": "budget",
             "ref": "Ley N° 32185",
             "title": "Ley de Presupuesto del Sector Público para el Año Fiscal 2025",
             "published": "2024-12-12",
             "fiscal_year": 2025,
             "line_item": "PRONABEC - Beca Generación del Bicentenario, new awards (illustrative figure)",
             "amount_pen": 0.0,
             "excerpt": "The enacted 2025 budget law, like the bill, carries no allocation for a new Generación del Bicentenario call.",
             "url": URL_EL_PERUANO
         },
         {
             "id": "doc-austerity-2025",
             "source": "src-decree",
             "kind": "decree",
             "ref": "Decreto Supremo - medidas de disciplina fiscal (illustrative)",
             "title": "Supreme decree restricting new spending commitments in 2025",
             "published": "2025-02-20",
             "fiscal_year": 2025,
             "line_item": "",
             "amount_pen": -1.0,
             "excerpt": "Ministries may not start new programmes or calls without guaranteed financing, closing the door to a mid-year transfer for new scholarships.",
             "url": URL_EL_PERUANO
         },
         {
             "id": "doc-nocall-2025",
             "source": "src-decree",
             "kind": "decree",
             "ref": "PRONABEC call calendar 2025",
             "title": "Expected call window passes with no Generación del Bicentenario 2025 announcement",
             "published": "2025-04-30",
             "fiscal_year": 2025,
             "line_item": "",
             "amount_pen": -1.0,
             "excerpt": "PRONABEC publishes other calls, but no 2025 call for graduate study abroad.",
             "url": URL_PRONABEC
         }
     ],
     REPLAY_POINTS: list[dict[str, str]] = [
         {"as_of": "2024-06-30", "label": "Jun 2024", "note": "Before the 2025 budget bill: the 2024 call ran normally."},
         {"as_of": "2024-09-05", "label": "Sep 2024", "note": "A week after the Executive's 2025 budget bill."},
         {"as_of": "2024-12-20", "label": "Dec 2024", "note": "After the 2025 budget law is enacted."},
         {"as_of": "2025-05-01", "label": "May 2025", "note": "After the expected call window."},
         {"as_of": "", "label": "Today", "note": "Everything published so far."}
     ];
