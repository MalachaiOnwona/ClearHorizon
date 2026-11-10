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
