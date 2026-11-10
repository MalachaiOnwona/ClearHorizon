import from core.backtest { run_backtest, CYCLES }

test "backtest: FY2026 funding risk flagged before the opening; FY2025 control clean" {
    results = run_backtest();
    assert len(results) == len(CYCLES);
    for r in results {
        assert not r.missing, f"missing fixtures: {r.missing}";
        assert r.passed, r.verdict;
        for a in r.alerts {
            assert a.url.startswith("https://"), a.url;
            assert a.fixture;
        }
    }
    fy26 = [r for r in results if r.key == "fy2026"][0];
    risky = [a for a in fy26.alerts if a.funding_risk];
    assert risky and all([a.days_before > 0 for a in risky]);
}

test "open-data evidence: the scholarship's own META line (ex Beca Presidente) grew" {
    import os;
    import json;
    import from core.env { PROJECT_DIR }
    import from core.adapters.base { load_fixture }
    pia: dict[int, float] = {};
    for y in [2024, 2025, 2026] {
        raw = load_fixture(os.path.join(PROJECT_DIR, "fixtures", "mef-opendata", f"budget_pia_meta-{y}-117-1438.json"));
        lines = json.loads(raw.body)["lines"];
        hit = [l for l in lines if l["key"].endswith("/5001061/0303726")];
        assert hit and "PRESIDENTE DE LA REPUBLICA" in hit[0]["name"];
        pia[y] = float(hit[0]["pia"]);
    }
    assert pia == {2024: 40672069.0, 2025: 45617617.0, 2026: 47485658.0};
}
