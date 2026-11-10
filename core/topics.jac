"""The topics users can watch. The budget-line mapping and law terms of
`beca-generacion-bicentenario` are fixed by BACKTEST_RULES.md; change them
only in a commit of their own that explains why."""

obj TopicSpec {
    has key: str,
        name: str,
        description: str,
        keywords: list[str] = [],
        law_terms: list[str] = [],
        budget_lines: list[str] = [],
        expected_opening: str = "",
        opening_note: str = "";
}

glob TOPICS: list[TopicSpec] = [
         TopicSpec(
             key="beca-generacion-bicentenario",
             name="Beca Generación del Bicentenario (PRONABEC)",
             description="Government-funded scholarship for master's and doctoral studies at top-ranked universities abroad (Beca Posgrado, modality 'Beca para Maestría y Doctorado').",
             keywords=[
                 "Generación del Bicentenario",
                 "Generacion del Bicentenario",
                 "Beca Posgrado",
                 "becas de posgrado",
                 "Beca para Maestría y Doctorado"
             ],
             law_terms=["Generación del Bicentenario"],
             budget_lines=["117-1438/3000885/5004963"],
             expected_opening="2026-03-05",
             opening_note="Anniversary of the 2025 call: bases approved by RDE N° 022-2025-MINEDU/VMGI-PRONABEC, Lima, 05 March 2025."
         ),
         TopicSpec(
             key="pronabec",
             name="PRONABEC scholarships (all programs)",
             description="Any scholarship or education credit run by PRONABEC (Programa Nacional de Becas y Crédito Educativo): Beca 18, Beca Permanencia, postgraduate scholarships, education credit.",
             keywords=[
                 "PRONABEC",
                 "Programa Nacional de Becas y Crédito Educativo",
                 "Programa Nacional de Becas y Credito Educativo",
                 "Beca 18",
                 "Beca Permanencia",
                 "Generación del Bicentenario"
             ],
             law_terms=["Programa Nacional de Becas y Crédito Educativo"],
             budget_lines=["117-1438/3000885", "117-1438/3999999/5001061", "117-1438/3000870"]
         )
     ];
