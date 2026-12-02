"""The replay set: "Anthony's real 2026 story" (mode `replay`).

Anthony applied in 2025 and was admitted to the University of Michigan for Fall 2026. The
Beca Generación del Bicentenario 2026 call, which normally opens in March or April, did
not open in the spring; he started in August 2026 with half funding from a foundation.
In September 2026 PRONABEC opened the call late, with 20 scholarships (the 2025 call had
150: 135 master's and 15 doctoral, per the person's account; not yet checked against an
official 2025 document). He applied to fund his second year; results are due 15/12/2026.

These documents are REAL publications (Congress bills, an El Peruano decree, PRONABEC's
call page) with their official links, except the one marked
"(illustrative)": the passing of the usual call window, which is an absence rather than a
document. Excerpts are short summaries in Spanish so the keyword rules can read them; the
schedule is quoted from https://www.pronabec.gob.pe/beca-generacion-bicentenario/.

Replaying with an `as_of` date lets the walker see only what had been published by then:
that is how the demo answers "would Anthony have known in time?".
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
         "plan": "Start a fully funded master's in the United States in Fall 2026, paid for by PRONABEC's Beca Generación del Bicentenario 2026. Admission is secured; the scholarship call is expected in the first half of 2026.",
         "plan_deadline": "2026-08-31"
     },
     URL_BGB: str = "https://www.pronabec.gob.pe/beca-generacion-bicentenario/",
     URL_BGB_BASES: str = "https://cdn.www.gob.pe/uploads/document/file/10618627/8594676-rde-n-149-2026-minedu-vmgi-pronabec.pdf",
     URL_PL: str = "https://wb2server.congreso.gob.pe/spley-portal/#/expediente/2021/",
     TOPIC_SEED: dict[str, any] = {
         "id": "t-bgb-2026-replay",
         "title": "Beca Generación del Bicentenario 2026",
         "kind": "scholarship",
         "jurisdiction": "Peru",
         "program": "Beca Generación del Bicentenario (graduate study abroad)",
         "agency": "PRONABEC - Ministerio de Educación",
         "keywords": ["PRONABEC", "Generación del Bicentenario", "becas de posgrado"],
         "watch_year": 2026,
         # the key date is when the plan needs the money: the start of the Fall 2026 term
         # (the plan deadline on file); the call itself normally opens in March-April
         "expected_open": "2026-08-31",
         "description": "Beca Generación del Bicentenario 2026: will the call open in time to fund my master's at Michigan (Fall 2026)?",
         "institutions": ["pronabec"],
         "sector": "educacion",
         "gazette_query": "PRONABEC",
         "also_match": ["beca"],
         "threat_terms": ["sin financiamiento para nuevas becas", "no ha convocado", "ejecucion inmediata"],
         "budget_line": ""
     },
     SOURCE_SEED: list[dict[str, str]] = [
         {
             "id": "src26-budget",
             "kind": "budget",
             "name": "Public budget",
             "publisher": "Ministerio de Economía y Finanzas (MEF) / Congreso",
             "url": URL_MEF_CONSULTA,
             "cadence": "Budget bill by 30 Aug, law by December, credits and transfers all year"
         },
         {
             "id": "src26-decree",
             "kind": "decree",
             "name": "Official decrees and norms",
             "publisher": "El Peruano · gob.pe/pronabec",
             "url": URL_EL_PERUANO,
             "cadence": "Daily"
         },
         {
             "id": "src26-motion",
             "kind": "motion",
             "name": "Legislative motions",
             "publisher": "Congreso de la República",
             "url": URL_CONGRESO,
             "cadence": "Weekly sessions"
         }
     ],
     DOCUMENT_SEED: list[dict[str, any]] = [
         {
             "id": "doc26-pl-12673",
             "source": "src26-motion",
             "kind": "motion",
             "ref": "Proyecto de Ley 12673/2025-CR",
             "title": "Proyecto de ley que modifica la Ley 29837, ley que crea el Programa Nacional de Becas y Crédito Educativo, a fin de garantizar el uso equitativo y eficiente del financiamiento del PRONABEC",
             "published": "2025-10-03",
             "fiscal_year": 2026,
             "line_item": "",
             "amount_pen": -1.0,
             "excerpt": "Proyecto de ley que modifica la Ley 29837 (PRONABEC) sobre el uso del financiamiento del programa nacional de becas.",
             "url": URL_PL + "12673"
         },
         {
             "id": "doc26-pl-13087",
             "source": "src26-motion",
             "kind": "motion",
             "ref": "Proyecto de Ley 13087/2025-CR",
             "title": "Proyecto de ley que modifica la Ley 29837, ley que crea el Programa Nacional de Becas y Crédito Educativo, sobre el método de cálculo del costo de becas y becarios para el programa Beca 18",
             "published": "2025-11-05",
             "fiscal_year": 2026,
             "line_item": "",
             "amount_pen": -1.0,
             "excerpt": "Proyecto de ley que modifica la Ley 29837 para el cálculo del costo de las becas del programa Beca 18 del PRONABEC.",
             "url": URL_PL + "13087"
         },
         {
             "id": "doc26-pl-13632",
             "source": "src26-motion",
             "kind": "motion",
             "ref": "Proyecto de Ley 13632/2025-CR",
             "title": "Proyecto de ley que fortalece la inclusión educativa a través de la ampliación de la población objetivo de Beca 18, modificando el artículo 3 de la Ley 29837",
             "published": "2025-12-29",
             "fiscal_year": 2026,
             "line_item": "",
             "amount_pen": -1.0,
             "excerpt": "Proyecto de ley que amplía la población objetivo de Beca 18 y modifica la Ley 29837 del PRONABEC: más becas de pregrado compiten por el mismo presupuesto.",
             "url": URL_PL + "13632"
         },
         {
             "id": "doc26-nocall",
             "source": "src26-decree",
             "kind": "decree",
             "ref": "PRONABEC - calendario de convocatorias 2026 (illustrative)",
             "title": "Vence la ventana habitual (marzo-abril) sin convocatoria de la Beca Generación del Bicentenario 2026",
             "published": "2026-04-30",
             "fiscal_year": 2026,
             "line_item": "",
             "amount_pen": -1.0,
             "excerpt": "Al 30 de abril de 2026 el PRONABEC no ha convocado la Beca Generación del Bicentenario 2026, que en 2025 abrió en esta ventana. (Reconstrucción ilustrativa: una ausencia, no un documento.)",
             "url": URL_BGB
         },
         {
             "id": "doc26-pl-14569",
             "source": "src26-motion",
             "kind": "motion",
             "ref": "Proyecto de Ley 14569/2025-CR",
             "title": "Proyecto de ley que garantiza la ejecución inmediata, el financiamiento continuo y la protección efectiva de la Beca Generación del Bicentenario",
             "published": "2026-05-11",
             "fiscal_year": 2026,
             "line_item": "",
             "amount_pen": -1.0,
             "excerpt": "Congresistas presentan un proyecto para garantizar la ejecución inmediata y el financiamiento continuo de la Beca Generación del Bicentenario: la convocatoria 2026 no se ha ejecutado.",
             "url": URL_PL + "14569"
         },
         {
             "id": "doc26-pl-14826",
             "source": "src26-motion",
             "kind": "motion",
             "ref": "Proyecto de Ley 14826/2025-CR",
             "title": "Proyecto de ley que garantiza la continuidad, sostenibilidad financiera y oportuna ejecución del programa Beca Generación del Bicentenario",
             "published": "2026-06-22",
             "fiscal_year": 2026,
             "line_item": "",
             "amount_pen": -1.0,
             "excerpt": "Segundo proyecto de ley del año para asegurar la continuidad y el financiamiento de la Beca Generación del Bicentenario.",
             "url": URL_PL + "14826"
         },
         {
             "id": "doc26-call",
             "source": "src26-decree",
             "kind": "decree",
             "ref": "RDE N° 149-2026-MINEDU/VMGI-PRONABEC",
             "title": "Bases del concurso Beca Generación del Bicentenario 2026: 20 becas integrales de maestría o doctorado en el extranjero",
             "published": "2026-09-14",
             "fiscal_year": 2026,
             "line_item": "",
             "amount_pen": -1.0,
             "excerpt": "El PRONABEC convoca, con retraso, 20 becas integrales de maestría o doctorado en el extranjero (en 2025 fueron 150), una reducción de cerca del 87%. Postulación: del 30/10/2026 al 13/11/2026 (23:59). Subsanación: del 03/11/2026 al 24/11/2026. Publicación de seleccionados: 15/12/2026. Los estudios deben iniciarse entre el 1 de julio de 2026 y el 31 de diciembre de 2027.",
             "url": URL_BGB_BASES
         },
         {
             "id": "doc26-ds-017",
             "source": "src26-decree",
             "kind": "decree",
             "ref": "Decreto Supremo N° 017-2026-MINEDU",
             "title": "Decreto Supremo que modifica el Reglamento de la Ley N° 29837, Ley que crea el Programa Nacional de Becas y Crédito Educativo",
             "published": "2026-09-24",
             "fiscal_year": 2026,
             "line_item": "",
             "amount_pen": -1.0,
             "excerpt": "Decreto supremo que modifica el reglamento del PRONABEC (Ley 29837).",
             "url": "https://busquedas.elperuano.pe/dispositivo/NL/2557791-1"
         }
     ],
     REPLAY_POINTS: list[dict[str, str]] = [
         {"as_of": "2025-12-31", "label": "Dec 2025", "note": "Admitted to Michigan; Congress is busy reshaping Beca 18 while the 2026 call is awaited."},
         {"as_of": "2026-05-15", "label": "May 2026", "note": "The usual March-April window has passed with no call, and a bill asks to fund the beca 'immediately'."},
         {"as_of": "2026-09-30", "label": "Sep 2026", "note": "The call finally opens, late, with 20 scholarships (150 in 2025)."},
         {"as_of": "2026-11-05", "label": "Nov 2026", "note": "Applications are open until 13 Nov."},
         {"as_of": "", "label": "Today", "note": "Applications closed; selected candidates are published on 15 Dec 2026."}
     ];
