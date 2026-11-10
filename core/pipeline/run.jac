"""The pipeline: a chain of walkers over the Hub.

    FetchSources  -> ParseDocs -> ClassifyDocs -> DispatchAlerts

Each walker spawns the next from its Hub exit ability, carrying one PipelineRun
that collects what happened. run_pipeline() is the single entry point used by
the 6-hourly schedule, the "check now" endpoint, the CLI and the backtest.
"""
import logging;
import hashlib;
import from uuid { UUID }
import from jaclang { JacRuntime as Jac }
import from core.graph {
    Hub,
    Source,
    Topic,
    Document,
    User,
    Watch,
    Alert,
    SourceRun,
    HasSource,
    HasTopic,
    Published,
    About,
    Follows,
    WatchesTopic,
    Raised,
    CausedBy,
    now,
    is_funding_risk
}
import from core.adapters.base { SourceAdapter, RawDoc, ParsedDoc, FetchError, is_official_url }
import from core.pipeline.diff { Finding, diff_budget_lines, diff_budget_laws }
import from core.pipeline.classify { DocLabel, TopicBrief, classify_text }
import from core.topics { TOPICS }

glob log = logging.getLogger("clearhorizon.pipeline"),
     MAX_RUNS_KEPT: int = 20,
     SEVERITY_FOR: dict[str, str] = {
         "budget_omission": "high",
         "budget_cut": "medium",
         "budget_increase": "low",
         "new_rule": "low",
         "bill_progress": "low"
     };

"""Who gets alerts from a run, and whether the alert must be granted to them
(the pipeline runs as the system user and writes into their root)."""
obj Recipient {
    has user: User,
        root_id: str = "",
        grant: bool = False;
}

"""A new Document -> Topic link the run created, waiting to be dispatched."""
obj NewLink {
    has doc: Document,
        topic: Topic,
        about: About;
}

obj PipelineRun {
    has as_of: str = "",
        adapters: dict[str, SourceAdapter] = {},
        recipients: list[Recipient] = [],
        use_llm: bool = True,
        replay: bool = False,
        sweep: bool = False,
        raw: dict[str, list[RawDoc]] = {},
        new_docs: list[Document] = [],
        links: list[NewLink] = [],
        alerts: list[Alert] = [],
        errors: list[str] = [],
        fetched: int = 0,
        llm_docs: int = 0;

    def summary -> str {
        return f"{self.fetched} fetched, {len(self.new_docs)} new documents, {len(self.links)} topic signals, {len(self.alerts)} alerts, {len(self.errors)} errors";
    }
}

def find_source(hub: Hub, key: str) -> Source | None {
    for s in [hub ->:HasSource:->] {
        if s.key == key {
            return s;
        }
    }
    return None;
}

def record_run(src: Source, run: SourceRun) {
    src.last_run = run.ts;
    if run.ok {
        src.last_ok = run.ts;
    }
    src.runs = (list(src.runs) + [run])[-MAX_RUNS_KEPT:];
}

def fail_source(prun: PipelineRun, src: Source, run: SourceRun, message: str) {
    run.ok = False;
    run.error = (run.error + "; " if run.error else "") + message;
    src.status = "error";
    src.last_error = message;
    prun.errors.append(f"{src.key}: {message}");
    log.error("source %s failed: %s", src.key, message);
}

"""Make sure the hub has a Source per adapter and the configured Topics."""
def ensure_hub(hub: Hub, adapters: dict[str, SourceAdapter]) {
    have = {s.key: s for s in [hub ->:HasSource:->]};
    for (key, ad) in adapters.items() {
        if key not in have {
            hub +>:HasSource:+> Source(key=key, kind=ad.kind, name=ad.name, url=ad.url);
        } else {
            have[key].name = ad.name;
            have[key].url = ad.url;
            have[key].kind = ad.kind;
        }
    }
    topics = {t.key: t for t in [hub ->:HasTopic:->]};
    for spec in TOPICS {
        t = topics.get(spec.key);
        if t is None {
            t = Topic(key=spec.key);
            hub +>:HasTopic:+> t;
        }
        t.name = spec.name;
        t.description = spec.description;
        t.keywords = list(spec.keywords);
        t.law_terms = list(spec.law_terms);
        t.budget_lines = list(spec.budget_lines);
        t.expected_opening = spec.expected_opening;
        t.opening_note = spec.opening_note;
    }
}

walker FetchSources {
    has run: PipelineRun;

    can start with Hub entry {
        ensure_hub(here, self.run.adapters);
        visit [here ->:HasSource:->];
    }

    can fetch with Source entry {
        ad = self.run.adapters.get(here.key);
        if ad is None {
            skip;
        }
        rec = SourceRun(ts=now());
        try {
            raws = ad.fetch("", self.run.as_of);
        } except FetchError as e {
            fail_source(self.run, here, rec, e.detail);
            record_run(here, rec);
            skip;
        } except Exception as e {
            fail_source(self.run, here, rec, f"{type(e).__name__}: {str(e)[:300]}");
            record_run(here, rec);
            skip;
        }
        good: list[RawDoc] = [];
        for r in raws {
            if r.meta.get("kind", "") == "error" {
                # Partial failure: the adapter read some data but not all of it.
                fail_source(self.run, here, rec, r.body);
            } else {
                good.append(r);
            }
        }
        rec.fetched = len(good);
        self.run.fetched += len(good);
        self.run.raw[here.key] = good;
        if rec.ok {
            here.status = "ok";
            here.last_error = "";
        }
        record_run(here, rec);
    }

    can done with Hub exit {
        here spawn ParseDocs(run=self.run);
    }
}

walker ParseDocs {
    has run: PipelineRun;

    can parse with Hub entry {
        for (key, raws) in self.run.raw.items() {
            src = find_source(here, key);
            ad = self.run.adapters.get(key);
            if src is None or ad is None {
                continue;
            }
            existing = {d.id for d in [src ->:Published:->]};
            added = 0;
            for raw in raws {
                try {
                    parsed = ad.parse(raw);
                } except Exception as e {
                    msg = f"could not parse {raw.url}: {type(e).__name__}: {str(e)[:200]}";
                    src.status = "error";
                    src.last_error = msg;
                    self.run.errors.append(f"{key}: {msg}");
                    log.error("%s: %s", key, msg);
                    continue;
                }
                for pd in parsed {
                    if not is_official_url(pd.url) {
                        msg = f"dropped a document without an official source URL ({pd.url or 'none'}): {pd.title[:80]}";
                        self.run.errors.append(f"{key}: {msg}");
                        log.error("%s: %s", key, msg);
                        continue;
                    }
                    did = pd.doc_id();
                    if did in existing {
                        continue;
                    }
                    existing.add(did);
                    doc = Document(
                        id=did,
                        source_key=key,
                        kind=pd.kind,
                        url=pd.url,
                        title=pd.title,
                        published=pd.published,
                        year=pd.year,
                        fetched_at=now(),
                        body=pd.body,
                        lines=pd.lines,
                        fixture=pd.fixture,
                        provenance=pd.provenance
                    );
                    src +>:Published:+> doc;
                    self.run.new_docs.append(doc);
                    added += 1;
                }
            }
            if src.runs {
                src.runs[-1].added = added;
                src.runs = list(src.runs);
            }
        }
    }

    can done with Hub exit {
        here spawn ClassifyDocs(run=self.run);
    }
}

def link(prun: PipelineRun, doc: Document, topic: Topic, signal: str, severity: str, summary: str, evidence: str, method: str, confidence: float = 1.0) {
    for e in [edge doc ->:About:-> topic] {
        if e.signal == signal and e.evidence == evidence {
            return;
        }
    }
    doc +>:About(signal=signal, severity=severity, funding_risk=is_funding_risk(signal), summary=summary, evidence=evidence, method=method, confidence=confidence, created=now()):+> topic;
    for e in [edge doc ->:About:-> topic] {
        if e.signal == signal and e.evidence == evidence {
            prun.links.append(NewLink(doc=doc, topic=topic, about=e));
            return;
        }
    }
}

"""Documents of one kind, same source, a given fiscal year (latest first)."""
def docs_of_year(hub: Hub, source_key: str, kind: str, year: int) -> list[Document] {
    out: list[Document] = [];
    for s in [hub ->:HasSource:->] {
        if s.key != source_key {
            continue;
        }
        for d in [s ->:Published:->] {
            if d.kind == kind and d.year == year {
                out.append(d);
            }
        }
    }
    return sorted(out, key=lambda (d: Document) -> float { return -d.fetched_at; });
}

def apply_findings(prun: PipelineRun, cur: Document, topic: Topic, findings: list[Finding]) {
    for f in findings {
        link(prun, cur, topic, f.signal, f.severity, f.summary, f.evidence, "rule");
    }
}

"""Rule 1 and rule 2: compare a budget document with its neighbour years.
The alert attaches to the later year's document (the one that changed)."""
def classify_budget(prun: PipelineRun, hub: Hub, doc: Document, topics: list[Topic]) {
    pairs: list[tuple[Document, Document]] = [];
    for p in docs_of_year(hub, doc.source_key, doc.kind, doc.year - 1)[:1] {
        pairs.append((p, doc));
    }
    for n in docs_of_year(hub, doc.source_key, doc.kind, doc.year + 1)[:1] {
        pairs.append((doc, n));
    }
    for (prev, cur) in pairs {
        for t in topics {
            if doc.kind == "budget_pia" and t.budget_lines {
                apply_findings(prun, cur, t, diff_budget_lines(t.budget_lines, prev.lines, cur.lines, prev.year, cur.year));
            }
            if doc.kind == "budget_law" and t.law_terms {
                apply_findings(prun, cur, t, diff_budget_laws(t.law_terms, prev.body, cur.body, prev.year, cur.year));
            }
        }
    }
}

def classify_textdoc(prun: PipelineRun, doc: Document, topics: list[Topic]) {
    briefs = [TopicBrief(key=t.key, name=t.name, description=t.description) for t in topics];
    kws = [(t.key, list(t.keywords)) for t in topics];
    (v, method) = classify_text(doc.id, doc.title, doc.published, doc.kind, doc.body, briefs, kws, prun.use_llm);
    if method == "llm" {
        prun.llm_docs += 1;
    }
    if v.label == DocLabel.NOT_RELEVANT {
        return;
    }
    label = str(v.label.value);
    by_key = {t.key: t for t in topics};
    for key in v.topics {
        t = by_key.get(key);
        if t is not None {
            summary = (v.rationale if method == "llm" and v.rationale else doc.title)[:400];
            link(prun, doc, t, label, SEVERITY_FOR.get(label, "low"), summary, f"{method}: {v.rationale}"[:400], method, v.confidence);
        }
    }
}

walker ClassifyDocs {
    has run: PipelineRun,
        topics: list[Topic] = [];

    can start with Hub entry {
        self.topics = [here ->:HasTopic:->];
        for doc in self.run.new_docs {
            if doc.classified {
                continue;
            }
            try {
                if doc.kind in ("budget_pia", "budget_law") {
                    classify_budget(self.run, here, doc, self.topics);
                } else {
                    classify_textdoc(self.run, doc, self.topics);
                }
                doc.classified = True;
            } except Exception as e {
                msg = f"could not classify {doc.url}: {type(e).__name__}: {str(e)[:200]}";
                self.run.errors.append(f"{doc.source_key}: {msg}");
                log.error(msg);
            }
        }
    }

    can done with Hub exit {
        here spawn DispatchAlerts(run=self.run);
    }
}

def alert_exists(w: Watch, doc_id: str, signal: str, evidence: str, replay: bool) -> bool {
    for a in [w ->:Raised:->] {
        if a.document_id == doc_id and a.signal == signal and a.evidence == evidence and a.replay == replay {
            return True;
        }
    }
    return False;
}

"""Create one alert for one watch from one topic link. Refuses (and logs) when the
document has no official URL: every alert must link to its official source."""
def make_alert(prun: PipelineRun | None, rec: Recipient, w: Watch, nl: NewLink, replay: bool) -> Alert | None {
    doc = nl.doc;
    if not is_official_url(doc.url) {
        msg = f"alert not created: document {doc.id} has no official source URL";
        log.error(msg);
        if prun is not None {
            prun.errors.append(msg);
        }
        return None;
    }
    is_replay = replay or doc.fixture;
    if alert_exists(w, doc.id, nl.about.signal, nl.about.evidence, is_replay) {
        return None;
    }
    a = Alert(
        id=("R" if is_replay else "A") + hashlib.sha256(f"{doc.id}|{nl.about.signal}|{nl.about.evidence}|{w.topic_key}".encode("utf-8")).hexdigest()[:15],
        topic_key=nl.topic.key,
        topic_name=nl.topic.name,
        signal=nl.about.signal,
        severity=nl.about.severity,
        funding_risk=nl.about.funding_risk,
        title=f"{nl.topic.name}: {nl.about.signal.replace('_', ' ')}",
        summary=nl.about.summary,
        evidence=nl.about.evidence,
        method=nl.about.method,
        source_url=doc.url,
        source_name=doc.source_key,
        document_id=doc.id,
        document_title=doc.title,
        published=doc.published,
        created=now(),
        replay=is_replay
    );
    w +>:Raised:+> a;
    a +>:CausedBy:+> doc;
    if rec.grant and rec.root_id {
        Jac.allow_root(a, UUID(rec.root_id), AccessLevel.WRITE);  # jac:ignore[E1053]
    }
    return a;
}

walker DispatchAlerts {
    has run: PipelineRun;

    can send with Hub entry {
        swept: dict[str, list[NewLink]] = {};
        if not self.run.links and not self.run.sweep {
            return;
        }
        for rec in self.run.recipients {
            for w in [rec.user ->:Follows:->] {
                if not w.active {
                    continue;
                }
                links = self.run.links;
                if self.run.sweep {
                    # Catch-up: every known signal for the topic; make_alert skips existing ones.
                    if w.topic_key not in swept {
                        swept[w.topic_key] = links_for_topic(here, w.topic_key);
                    }
                    links = swept[w.topic_key];
                }
                for nl in links {
                    if nl.topic.key != w.topic_key {
                        continue;
                    }
                    a = make_alert(self.run, rec, w, nl, self.run.replay);
                    if a is not None {
                        self.run.alerts.append(a);
                    }
                }
            }
        }
    }
}

"""Run the whole chain once on a hub. Returns what happened."""
def run_pipeline(
    hub: Hub,
    adapters: dict[str, SourceAdapter],
    recipients: list[Recipient],
    as_of: str = "",
    use_llm: bool = True,
    replay: bool = False,
    sweep: bool = False
) -> PipelineRun {
    prun = PipelineRun(as_of=as_of, adapters=adapters, recipients=recipients, use_llm=use_llm, replay=replay, sweep=sweep);
    hub spawn FetchSources(run=prun);
    log.info("pipeline run: %s", prun.summary());
    return prun;
}

"""Every topic link already in the hub for one topic, as dispatchable links."""
def links_for_topic(hub: Hub, topic_key: str) -> list[NewLink] {
    out: list[NewLink] = [];
    for t in [hub ->:HasTopic:->] {
        if t.key != topic_key {
            continue;
        }
        for s in [hub ->:HasSource:->] {
            for d in [s ->:Published:->] {
                for e in [edge d ->:About:-> t] {
                    out.append(NewLink(doc=d, topic=t, about=e));
                }
            }
        }
    }
    return out;
}

"""Give a new watch the alerts its topic already has (no fetching)."""
def backfill(hub: Hub, rec: Recipient, w: Watch, replay: bool = False) -> list[Alert] {
    out: list[Alert] = [];
    for nl in links_for_topic(hub, w.topic_key) {
        a = make_alert(None, rec, w, nl, replay);
        if a is not None {
            out.append(a);
        }
    }
    return out;
}
