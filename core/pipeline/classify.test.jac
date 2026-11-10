import os;
import tempfile;
import from jaclang.byllm.lib { MockLLM, MockRawResponse }

# MockLLM replaces only the network call. A dummy key makes llm_ready() true;
# if the mock were ever bypassed, the dummy key fails auth: no real call is billed.
glob llm = MockLLM(
         outputs=[
             MockRawResponse(content="{\"label\": \"budget_omission\", \"topics\": [\"beca-generacion-bicentenario\", \"nope\"], \"confidence\": 0.9, \"rationale\": \"sin financiamiento\"}")
         ]
     );

def kw -> list[tuple[str, list[str]]] {
    return [("beca-generacion-bicentenario", ["Generación del Bicentenario"])];
}

def briefs -> list[TopicBrief] {
    return [TopicBrief(key="beca-generacion-bicentenario", name="Beca Generación del Bicentenario", description="posgrado")];
}

test "keyword baseline labels" {
    assert keyword_classify("Decreto sobre pesca", "nada", "gazette_norm", kw()).label == DocLabel.NOT_RELEVANT;
    assert keyword_classify("Proyecto de ley", "Beca Generación del Bicentenario", "bill", kw()).label == DocLabel.BILL_PROGRESS;
    assert keyword_classify("Comunicado", "Beca Generación del Bicentenario sin financiamiento", "gazette_norm", kw()).label == DocLabel.BUDGET_OMISSION;
    assert keyword_classify("Resolución", "Aprueban bases de la Beca Generación del Bicentenario", "gazette_norm", kw()).label == DocLabel.NEW_RULE;
}

test "llm verdicts are cached by document id and never re-asked" {
    os.environ["CLEARHORIZON_CACHE"] = tempfile.mkdtemp();
    os.environ["CLEARHORIZON_LLM"] = "on";
    os.environ["ANTHROPIC_API_KEY"] = "dummy-mock-key";
    (v1, m1) = classify_text("doc1", "Pronabec", "2026-04-01", "gazette_norm", "Beca Generación del Bicentenario sin financiamiento", briefs(), kw());
    assert m1 == "llm";
    assert v1.label == DocLabel.BUDGET_OMISSION;
    assert v1.topics == ["beca-generacion-bicentenario"];
    calls = USAGE.calls;
    (v2, m2) = classify_text("doc1", "Pronabec", "2026-04-01", "gazette_norm", "Beca Generación del Bicentenario sin financiamiento", briefs(), kw());
    assert m2 == "llm" and v2.label == DocLabel.BUDGET_OMISSION;
    assert USAGE.calls == calls;
    assert USAGE.cache_hits >= 1;
    # an unrelated document never reaches the model
    (v3, m3) = classify_text("doc2", "Pesca", "2026-04-01", "gazette_norm", "anchoveta", briefs(), kw());
    assert m3 == "keyword" and v3.label == DocLabel.NOT_RELEVANT;
    assert USAGE.calls == calls;
    assert "Generación del Bicentenario" in str(llm.sent("messages")[0]);
}

test "llm off uses keywords" {
    os.environ["CLEARHORIZON_LLM"] = "off";
    (v, m) = classify_text("doc3", "Resolución", "2026-04-01", "gazette_norm", "bases Beca Generación del Bicentenario", briefs(), kw());
    assert m == "keyword" and v.label == DocLabel.NEW_RULE;
}
