"""Adapter tests against recorded fixtures (fixtures/<source>/)."""
import os;
import from core.env { PROJECT_DIR }
import from core.adapters.base { FixtureAdapter, SourceAdapter, load_fixture, fixture_paths, is_official_url }
import from core.adapters.mef { MefBudgetAdapter, spanish_date, split_code }
import from core.adapters.elperuano { ElPeruanoAdapter, decode_turbo, html_to_text }
import from core.adapters.congreso { CongresoAdapter, bill_url }
import from core.adapters.registry { all_adapters }

def fx(source: str) -> list[str] {
    return fixture_paths(os.path.join(PROJECT_DIR, "fixtures", source));
}

def parse_all(ad: SourceAdapter, source: str) -> list[any] {
    out: list[any] = [];
    for p in fx(source) {
        out.extend(ad.parse(load_fixture(p)));
    }
    return out;
}

test "every fixture is marked, official and hashed" {
    for src in ["mef-budget", "elperuano", "congreso"] {
        paths = fx(src);
        assert paths, f"no fixtures for {src}";
        for p in paths {
            raw = load_fixture(p);
            assert raw.fixture;
            assert is_official_url(raw.url), raw.url;
            assert raw.provenance.startswith("FIXTURE");
            assert raw.source_key == src;
        }
    }
}

test "registry has the three sources with official landing pages" {
    ads = all_adapters();
    assert sorted(ads.keys()) == ["congreso", "elperuano", "mef-budget"];
    for a in ads.values() {
        assert is_official_url(a.url), a.url;
    }
}

test "mef: PIA lines and budget laws parse" {
    docs = parse_all(MefBudgetAdapter(), "mef-budget");
    pia = [d for d in docs if d.kind == "budget_pia"];
    laws = [d for d in docs if d.kind == "budget_law"];
    assert sorted([d.year for d in pia]) == [2024, 2025, 2026];
    assert sorted([d.year for d in laws]) == [2024, 2025, 2026];
    for d in pia {
        keys = [ln.key for ln in d.lines];
        assert "117-1438/3000885/5004963" in keys;
        assert d.published == f"{d.year}-01-01";
    }
    assert {d.year: d.published for d in laws} == {2024: "2023-12-06", 2025: "2024-12-11", 2026: "2025-12-04"};
}

test "mef helpers" {
    assert spanish_date("Jueves 4 de diciembre de 2025") == "2025-12-04";
    assert split_code("5004963: ENTREGA DE BECA") == ("5004963", "ENTREGA DE BECA");
}

test "elperuano: every hit becomes a norm linking to its dispositivo page" {
    docs = parse_all(ElPeruanoAdapter(), "elperuano");
    assert len(docs) > 50;
    for d in docs {
        assert d.kind == "gazette_norm";
        assert d.url.startswith("https://busquedas.elperuano.pe/dispositivo/"), d.url;
        assert d.published[:4] == "2025";
        assert d.title;
    }
    assert len({d.doc_id() for d in docs}) == len(docs);
}

test "elperuano helpers" {
    assert html_to_text("<p>Hola&nbsp;<b>mundo</b></p><script>x</script>") == "Hola mundo";
    page = "<script>window.__reactRouterContext.streamController.enqueue(\"[{\\\"_1\\\":2},\\\"loaderData\\\",{\\\"_3\\\":4},\\\"k\\\",\\\"v\\\"]\\n\");</script>";
    assert decode_turbo(page) == {"loaderData": {"k": "v"}};
}

test "congreso: bills link to their expediente page" {
    docs = parse_all(CongresoAdapter(), "congreso");
    assert len(docs) > 10;
    for d in docs {
        assert d.kind == "bill";
        assert d.url.startswith("https://wb2server.congreso.gob.pe/spley-portal/#/"), d.url;
        assert "Estado:" in d.body;
    }
    assert bill_url(2026, "D", 79).endswith("diputados/expediente/2026/79");
}

test "fixture adapter releases payloads on the simulated clock" {
    fa = FixtureAdapter(key="mef-budget", inner=MefBudgetAdapter(), paths=fx("mef-budget"));
    first = fa.fetch("", "2024-06-01");
    assert sorted([r.available_on for r in first]) == ["2023-12-06", "2024-01-01"];
    nxt = fa.fetch("", "2025-01-01");
    assert sorted([r.available_on for r in nxt]) == ["2024-12-11", "2025-01-01"];
    assert fa.fetch("", "2025-01-01") == [];
}
