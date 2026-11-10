test "omission when a funded line disappears" {
    (sig, sev, _c) = classify_line_change(100.0, None);
    assert sig == "budget_omission" and sev == "high";
    (sig2, _s2, _c2) = classify_line_change(100.0, 0.0);
    assert sig2 == "budget_omission";
}

test "cut thresholds are the fixed ones" {
    assert classify_line_change(100.0, 80.0)[0:2] == ("budget_cut", "high");
    assert classify_line_change(100.0, 94.4)[0:2] == ("budget_cut", "medium");
    assert classify_line_change(100.0, 95.0)[0:2] == ("budget_cut", "medium");
    assert classify_line_change(100.0, 96.0)[0] == "";
    assert classify_line_change(100.0, 104.0)[0] == "";
    assert classify_line_change(100.0, 105.0)[0:2] == ("budget_increase", "low");
    assert classify_line_change(0.0, 50.0)[0] == "";
}

test "diff only looks at the topic's lines" {
    prev = [BudgetLine(key="a", name="A", pia=100.0), BudgetLine(key="b", name="B", pia=100.0)];
    cur = [BudgetLine(key="a", name="A", pia=50.0)];
    fs = diff_budget_lines(["b"], prev, cur, 2025, 2026);
    assert len(fs) == 1;
    assert fs[0].signal == "budget_omission";
    assert fs[0].line_key == "b";
    assert "2026" in fs[0].summary;
    assert diff_budget_lines(["zzz"], prev, cur, 2025, 2026) == [];
}

test "law authorization missing" {
    prev = "Artículo 1. Objeto\nAlgo.\nQUINTA. Beca\nSe autoriza al Ministerio de Educación a financiar la Beca Generación del Bicentenario.\nSEXTA. Otra\nNada.";
    cur = "Artículo 1. Objeto\nAlgo.\nQUINTA. Otra cosa\nSe autoriza otras becas.";
    fs = diff_budget_laws(["Generación del Bicentenario"], prev, cur, 2025, 2026);
    assert len(fs) == 1 and fs[0].signal == "law_authorization_missing";
    assert diff_budget_laws(["Generación del Bicentenario"], prev, prev, 2025, 2026) == [];
    assert diff_budget_laws(["Generación del Bicentenario"], cur, cur, 2025, 2026) == [];
}

test "mention without authorization verb is not an authorization" {
    t = "Artículo 3. Juegos\nLos Juegos Bolivarianos del Bicentenario 2024 se realizaron.";
    assert topic_authorizations(t, ["Generación del Bicentenario"]) == [];
}

test "normalize repairs ligatures and accents" {
    assert normalize("ﬁ nanciar la GENERACIÓN") == "financiar la generacion";
}
