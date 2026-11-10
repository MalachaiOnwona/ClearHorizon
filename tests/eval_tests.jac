"""Tests of the eval metrics on toy predictions (not on the eval set)."""
import os;
import tempfile;
import from core.eval { Prediction, score, read_labels, run_eval, COLUMNS }

test "accuracy, per-class precision/recall and confusion" {
    preds = [
        Prediction(doc_id="a", gold="new_rule", gold_topic="t", pred="new_rule", pred_topics=["t"]),
        Prediction(doc_id="b", gold="new_rule", gold_topic="t", pred="not_relevant"),
        Prediction(doc_id="c", gold="not_relevant", gold_topic="", pred="not_relevant"),
        Prediction(doc_id="d", gold="bill_progress", gold_topic="t", pred="bill_progress", pred_topics=["other"])
    ];
    (acc, tacc, per, conf) = score(preds);
    assert acc == 0.75;
    assert tacc == 0.5;
    assert per["new_rule"]["recall"] == 0.5 and per["new_rule"]["precision"] == 1.0;
    assert per["not_relevant"]["precision"] == 0.5;
    assert conf["new_rule"]["not_relevant"] == 1;
}

test "only verified rows are scored" {
    d = tempfile.mkdtemp();
    p = os.path.join(d, "labels.csv");
    with open(p, "w") as fh {
        fh.write(",".join(COLUMNS) + "\n");
        fh.write("x1,elperuano,https://busquedas.elperuano.pe/dispositivo/NL/1,t,2026-01-01,,not_relevant,draft,,\n");
        fh.write("x2,elperuano,https://busquedas.elperuano.pe/dispositivo/NL/2,t,2026-01-01,,not_relevant,draft,no,\n");
    }
    rows = read_labels(p);
    assert len(rows) == 2;
    rep = run_eval(False, p);
    assert rep.scored == 0;
    assert rep.unverified == ["x1", "x2"];
}

test "tuning documents never overlap eval documents" {
    import from core.env { PROJECT_DIR }
    import from core.adapters.base { fixture_paths, load_fixture }
    ev = {load_fixture(p).url for p in fixture_paths(os.path.join(PROJECT_DIR, "eval", "docs"))} if os.path.isdir(os.path.join(PROJECT_DIR, "eval", "docs")) else set();
    tu = {load_fixture(p).url for p in fixture_paths(os.path.join(PROJECT_DIR, "tuning"))};
    assert not (ev & tu), f"overlap: {ev & tu}";
}
