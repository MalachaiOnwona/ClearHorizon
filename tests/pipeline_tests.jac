import os;
import json;
import from core.graph { Hub, User, Watch, Follows, Raised, HasSource, Published }
import from core.adapters.base { SourceAdapter, RawDoc, ParsedDoc, FetchError }
import from core.adapters.mef { MefBudgetAdapter }
import from core.pipeline.run { Recipient, run_pipeline, backfill }

# Test doubles: an adapter that serves hand-written payloads (TEST DATA, not
# real budgets) through the real MEF parser, and one that always fails.
obj StubBudget(MefBudgetAdapter) {
    has payloads: list[RawDoc] = [];

    override def fetch(since: str, as_of: str) -> list[RawDoc] {
        return [p for p in self.payloads if not as_of or p.available_on <= as_of];
    }
}

obj Broken(SourceAdapter) {
    override def fetch(since: str, as_of: str) -> list[RawDoc] {
        raise FetchError(source_key=self.key, detail="HTTP 503 from https://example.gob.pe/x");
    }

    override def parse(raw: RawDoc) -> list[ParsedDoc] {
        return [];
    }
}

def pia(year: int, special: float, url: str = "") -> RawDoc {
    rows = [
        {"level": "product", "codes": ["117-1438", "3000885"], "name": "BECAS", "pia": 1000.0},
        {"level": "activity", "codes": ["117-1438", "3000885", "5004963"], "name": "MODALIDAD ESPECIAL", "pia": special}
    ];
    body = json.dumps({"year": year, "scope": "117-1438", "label": "TEST", "rows": rows});
    return RawDoc(
        source_key="mef-budget",
        url=url or f"https://apps5.mineco.gob.pe/transparencia/Navegador/default.aspx?y={year}&ap=ActProy",
        body=body,
        available_on=f"{year}-01-01",
        meta={"kind": "budget_pia", "year": str(year), "scope": "117-1438"}
    );
}

def setup(payloads: list[RawDoc]) -> tuple[Hub, User, dict[str, SourceAdapter]] {
    os.environ["CLEARHORIZON_LLM"] = "off";
    hub = Hub();
    u = User(email="t@example.com");
    w = Watch(topic_key="beca-generacion-bicentenario");
    u +>:Follows:+> w;
    ads: dict[str, SourceAdapter] = {"mef-budget": StubBudget(payloads=payloads), "broken": Broken(key="broken", kind="test", name="Broken", url="https://example.gob.pe")};
    return (hub, u, ads);
}

test "a cut on a mapped line raises one alert with the official URL" {
    (hub, u, ads) = setup([pia(2025, 100.0), pia(2026, 90.0)]);
    r = run_pipeline(hub, ads, [Recipient(user=u)], as_of="2026-02-01");
    alerts = [a for w in [u ->:Follows:->] for a in [w ->:Raised:->]];
    assert len(alerts) == 1, r.summary();
    a = alerts[0];
    assert a.signal == "budget_cut" and a.severity == "medium" and a.funding_risk;
    assert a.source_url.startswith("https://apps5.mineco.gob.pe/");
    assert "-10.0%" in a.summary;
    assert len([a.published for a in alerts if a.published == "2026-01-01"]) == 1;
}

test "a failing source is recorded and surfaced, never faked" {
    (hub, u, ads) = setup([pia(2025, 100.0)]);
    r = run_pipeline(hub, ads, [Recipient(user=u)], as_of="2026-02-01");
    broken = [s for s in [hub ->:HasSource:->] if s.key == "broken"][0];
    assert broken.status == "error";
    assert "HTTP 503" in broken.last_error;
    assert broken.runs and not broken.runs[-1].ok;
    assert any(["broken" in e for e in r.errors]);
    assert len([d for s in [hub ->:HasSource:->] if s.key == "broken" for d in [s ->:Published:->]]) == 0;
}

test "documents without an official URL are dropped" {
    (hub, u, ads) = setup([pia(2025, 100.0, "https://example.com/fake"), pia(2026, 0.0)]);
    r = run_pipeline(hub, ads, [Recipient(user=u)], as_of="2026-02-01");
    assert any(["official source URL" in e for e in r.errors]);
    assert len([a for w in [u ->:Follows:->] for a in [w ->:Raised:->]]) == 0;
}

test "re-running does not duplicate documents or alerts" {
    (hub, u, ads) = setup([pia(2025, 100.0), pia(2026, 0.0)]);
    run_pipeline(hub, ads, [Recipient(user=u)], as_of="2026-02-01");
    r2 = run_pipeline(hub, ads, [Recipient(user=u)], as_of="2026-02-01");
    assert len(r2.new_docs) == 0;
    alerts = [a for w in [u ->:Follows:->] for a in [w ->:Raised:->]];
    assert len(alerts) == 1;
    assert alerts[0].signal == "budget_omission" and alerts[0].severity == "high";
}

test "simulated clock holds back documents not yet published" {
    (hub, u, ads) = setup([pia(2025, 100.0), pia(2026, 50.0)]);
    r = run_pipeline(hub, ads, [Recipient(user=u)], as_of="2025-06-01");
    assert len(r.alerts) == 0;
    r2 = run_pipeline(hub, ads, [Recipient(user=u)], as_of="2026-01-01");
    assert len(r2.alerts) == 1 and r2.alerts[0].severity == "high";
}

test "backfill gives a new watch the existing signals" {
    (hub, u, ads) = setup([pia(2025, 100.0), pia(2026, 0.0)]);
    run_pipeline(hub, ads, [], as_of="2026-02-01");
    u2 = User(email="late@example.com");
    w2 = Watch(topic_key="beca-generacion-bicentenario");
    u2 +>:Follows:+> w2;
    got = backfill(hub, Recipient(user=u2), w2);
    assert len(got) == 1 and got[0].signal == "budget_omission";
}

test "a sweep delivers signals a watch missed, once" {
    (hub, u, ads) = setup([pia(2025, 100.0), pia(2026, 0.0)]);
    run_pipeline(hub, ads, [], as_of="2026-02-01");
    r = run_pipeline(hub, ads, [Recipient(user=u)], as_of="2026-02-01", sweep=True);
    assert len(r.alerts) == 1;
    r2 = run_pipeline(hub, ads, [Recipient(user=u)], as_of="2026-02-01", sweep=True);
    assert len(r2.alerts) == 0;
}
