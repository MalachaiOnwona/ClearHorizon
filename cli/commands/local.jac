"""Commands that run the pipeline in this process, on the CLI's own local graph."""
import os;
import json;
import from core.env { PROJECT_DIR, llm_ready, model_name }
import from core.graph { Hub, HasTopic, About }
import from core.adapters.registry { all_adapters }
import from core.adapters.base { load_fixture, fixture_paths }
import from core.adapters.congreso { CongresoAdapter }
import from core.pipeline.run { run_pipeline }
import from core.pipeline.classify { USAGE, TopicBrief, classify_text, cache_get }
import from core.topics { TOPICS }
import from cli.commands.common { EXIT_OK, EXIT_FAILURE, EXIT_USAGE, bold, dim, red, green, yellow, teal, warn }

def local_hub -> Hub {
    hubs = [root -->[?:Hub]];
    if hubs {
        return hubs[0];
    }
    h = Hub(name="cli");
    root ++> h;
    return h;
}

"""Fetch every live source once and print the topic signals found (no users here)."""
def run_check(topic: str, as_json: bool) -> int {
    use_llm = llm_ready();
    if not as_json {
        print(bold("checking live sources") + dim(f"  (classifier: {'model ' + model_name() if use_llm else 'keywords'})"));
    }
    hub = local_hub();
    r = run_pipeline(hub, all_adapters(), [], use_llm=use_llm);
    links = [nl for nl in r.links if not topic or nl.topic.key == topic];
    if as_json {
        print(json.dumps({"summary": r.summary(), "errors": r.errors, "usage": USAGE.line(), "signals": [{"topic": nl.topic.key, "signal": nl.about.signal, "severity": nl.about.severity, "funding_risk": nl.about.funding_risk, "published": nl.doc.published, "url": nl.doc.url, "summary": nl.about.summary} for nl in links]}, indent=2, ensure_ascii=False));
    } else {
        for nl in links {
            sev = nl.about.severity;
            tone = red if sev == "high" else (yellow if sev == "medium" else dim);
            print(tone(f"[{sev}]") + " " + bold(nl.topic.key) + dim(f"  {nl.about.signal} · {nl.doc.published}"));
            print("   " + nl.about.summary[:200]);
            print("   " + teal(nl.doc.url));
        }
        print("");
        print(r.summary() + dim("  (new signals only; documents already seen are skipped)"));
        for e in r.errors {
            warn(red("source error: ") + e);
        }
    }
    print(dim(USAGE.line()));
    return EXIT_OK if not r.errors else EXIT_FAILURE;
}

"""The single allowed real-model smoke test: classify one recorded official bill.
Cached by document id, so running it again costs nothing."""
def run_smoke(as_json: bool) -> int {
    if not llm_ready() {
        warn(yellow("no model available: ") + "set ANTHROPIC_API_KEY in .env (and CLEARHORIZON_LLM=on)");
        return EXIT_USAGE;
    }
    ad = CongresoAdapter();
    doc = None;
    for p in fixture_paths(os.path.join(PROJECT_DIR, "fixtures", "congreso")) {
        for d in ad.parse(load_fixture(p)) {
            if "14826" in d.title {
                doc = d;
            }
        }
    }
    if doc is None {
        warn(red("smoke-test document (PL 14826/2025-CR fixture) not found"));
        return EXIT_FAILURE;
    }
    briefs = [TopicBrief(key=t.key, name=t.name, description=t.description) for t in TOPICS];
    kws = [(t.key, list(t.keywords)) for t in TOPICS];
    did = doc.doc_id();
    cached = cache_get(did) is not None;
    (v, method) = classify_text(did, doc.title, doc.published, doc.kind, doc.body, briefs, kws, True);
    print(bold("smoke test") + dim(f"  model {model_name()} · {'cached answer' if cached else 'live call'}"));
    print("  document: " + doc.title[:120]);
    print("  " + teal(doc.url));
    print(f"  label: {v.label.value}  topics: {v.topics}  confidence: {v.confidence}  via {method}");
    print("  rationale: " + v.rationale);
    print(dim(USAGE.line()));
    return EXIT_OK if method == "llm" else EXIT_FAILURE;
}
