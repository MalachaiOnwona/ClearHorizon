"""ClearHorizon's HTTP surface.

Every endpoint except server_info is def:protect: a signed-in caller runs on
their own root, where their User, Watches and Alerts live. Sources, documents
and topics are on root.shared (one Hub), filled by the pipeline.

The pipeline runs every 6 hours (PipelineTick, as the system user) for every
user, and on demand ("check now") for the caller.
"""
import os;
import logging;
import from core.env { load_env, llm_ready, model_name }
import from core.graph {
    Hub,
    Source,
    Topic,
    Document,
    User,
    Watch,
    Alert,
    SourceRun,
    BudgetLine,
    HasSource,
    HasTopic,
    Published,
    About,
    Owns,
    Follows,
    WatchesTopic,
    Raised,
    CausedBy,
    now
}
import from core.adapters.registry { all_adapters }
import from core.pipeline.run { Recipient, PipelineRun, run_pipeline, ensure_hub, backfill }
import from core.pipeline.classify { USAGE }
import from core.backtest { get_cycle, cycle_paths, replay_into }

glob log = logging.getLogger("clearhorizon.api"),
     _env_loaded: int = load_env(),
     CRON: str = os.environ.get("CLEARHORIZON_CRON", "") or "0 */6 * * *",
     SCHEDULE: str = ("every 6 hours (00:00, 06:00, 12:00, 18:00 UTC)" if CRON == "0 */6 * * *" else f"on cron '{CRON}' (UTC)"),
     REPLAY_CYCLE: str = "fy2026";

obj ServerInfo {
    has llm: bool = False,
        model: str = "",
        schedule: str = "";
}

obj TopicView {
    has key: str = "",
        name: str = "",
        description: str = "",
        watched: bool = False,
        expected_opening: str = "",
        opening_note: str = "",
        signals: int = 0;
}

obj AlertView {
    has id: str = "",
        topic_key: str = "",
        topic_name: str = "",
        signal: str = "",
        severity: str = "",
        funding_risk: bool = False,
        title: str = "",
        summary: str = "",
        evidence: str = "",
        method: str = "",
        source_url: str = "",
        source_name: str = "",
        document_title: str = "",
        published: str = "",
        created: float = 0.0,
        read: bool = False,
        replay: bool = False;
}

obj LineRow {
    has key: str = "",
        name: str = "",
        level: str = "",
        pia: float = 0.0,
        mapped: bool = False;
}

obj AlertDetail {
    has alert: AlertView = AlertView(),
        found: bool = False,
        document_kind: str = "",
        document_url: str = "",
        provenance: str = "",
        fixture: bool = False,
        excerpt: str = "",
        lines: list[LineRow] = [],
        topic_lines: list[str] = [],
        expected_opening: str = "",
        opening_note: str = "";
}

obj SourceView {
    has key: str = "",
        name: str = "",
        kind: str = "",
        url: str = "",
        status: str = "",
        last_run: float = 0.0,
        last_ok: float = 0.0,
        last_error: str = "",
        documents: int = 0,
        runs: list[SourceRun] = [];
}

obj RunSummary {
    has fetched: int = 0,
        new_documents: int = 0,
        signals: int = 0,
        alerts: int = 0,
        errors: list[str] = [],
        llm: bool = False,
        usage: str = "";
}

obj Profile {
    has name: str = "",
        watches: int = 0,
        alerts: int = 0,
        unread: int = 0;
}

"""The one shared Hub on root.shared (created on first use)."""
def shared_hub -> Hub {
    hubs = [root.shared -->[?:Hub]];
    if hubs {
        return sorted(hubs, key=lambda (h: Hub) -> float { return h.created; })[0];
    }
    h = Hub(created=now());
    root.shared ++> h;
    ensure_hub(h, all_adapters());
    return h;
}

def ensure_user(name: str = "") -> User {
    users = [root ->:Owns:->];
    if users {
        u = users[0];
        if name and not u.name {
            u.name = name;
        }
        return u;
    }
    u = User(name=name, created=now());
    root +>:Owns:+> u;
    return u;
}

def my_alerts(u: User) -> list[Alert] {
    out: list[Alert] = [];
    for w in [u ->:Follows:->] {
        out.extend([w ->:Raised:->]);
    }
    return out;
}

def alert_view(a: Alert) -> AlertView {
    return AlertView(
        id=a.id,
        topic_key=a.topic_key,
        topic_name=a.topic_name,
        signal=a.signal,
        severity=a.severity,
        funding_risk=a.funding_risk,
        title=a.title,
        summary=a.summary,
        evidence=a.evidence,
        method=a.method,
        source_url=a.source_url,
        source_name=a.source_name,
        document_title=a.document_title,
        published=a.published,
        created=a.created,
        read=a.read,
        replay=a.replay
    );
}

def summary_of(runs: list[PipelineRun], use_llm: bool) -> RunSummary {
    s = RunSummary(llm=use_llm, usage=USAGE.line());
    for r in runs {
        s.fetched += r.fetched;
        s.new_documents += len(r.new_docs);
        s.signals += len(r.links);
        s.alerts += len(r.alerts);
        s.errors.extend(r.errors);
    }
    return s;
}

"""Every signed-in user's User node, for the scheduled run (system user)."""
def all_recipients -> list[Recipient] {
    out: list[Recipient] = [];
    for r in allroots() {
        for u in [r ->:Owns:->] {
            out.append(Recipient(user=u, root_id=jid(r), grant=True));
        }
    }
    return out;
}

"""The 6-hourly pipeline over every source, for every user (runs as the system user)."""
@schedule(trigger=ScheduleTrigger.STATIC, cron=CRON)
walker PipelineTick {
    can run with Root entry {
        use_llm = llm_ready();
        hub = shared_hub();
        recips = all_recipients();
        r = run_pipeline(hub, all_adapters(), recips, use_llm=use_llm, sweep=True);
        log.info("scheduled pipeline: %s for %d users (llm %s). %s", r.summary(), len(recips), "on" if use_llm else "off", USAGE.line());
        for e in r.errors {
            log.error("scheduled pipeline error: %s", e);
        }
    }
}

def:pub server_info -> ServerInfo {
    return ServerInfo(llm=llm_ready(), model=model_name(), schedule=SCHEDULE);
}

def:protect me(name: str) -> Profile {
    u = ensure_user(name);
    alerts = my_alerts(u);
    return Profile(name=u.name, watches=len([w for w in [u ->:Follows:->] if w.active]), alerts=len(alerts), unread=len([a for a in alerts if not a.read]));
}

def:protect list_topics -> list[TopicView] {
    u = ensure_user();
    watched = {w.topic_key for w in [u ->:Follows:->] if w.active};
    hub = shared_hub();
    ensure_hub(hub, all_adapters());
    out: list[TopicView] = [];
    for t in [hub ->:HasTopic:->] {
        out.append(TopicView(key=t.key, name=t.name, description=t.description, watched=t.key in watched, expected_opening=t.expected_opening, opening_note=t.opening_note, signals=len([edge t <-:About:<-])));
    }
    return out;
}

"""Watch or unwatch a topic. A new watch immediately gets the signals already known."""
def:protect set_watch(topic_key: str, watched: bool) -> list[TopicView] {
    u = ensure_user();
    hub = shared_hub();
    topic: Topic | None = None;
    for t in [hub ->:HasTopic:->] {
        if t.key == topic_key {
            topic = t;
        }
    }
    if topic is None {
        return list_topics();
    }
    existing = [w for w in [u ->:Follows:->] if w.topic_key == topic_key];
    if watched {
        if existing {
            existing[0].active = True;
            w = existing[0];
        } else {
            w = Watch(topic_key=topic_key, created=now());
            u +>:Follows:+> w;
            w +>:WatchesTopic:+> topic;
        }
        backfill(hub, Recipient(user=u), w);
    } else {
        for w in existing {
            w.active = False;
        }
    }
    return list_topics();
}

def:protect list_alerts -> list[AlertView] {
    u = ensure_user();
    alerts = [alert_view(a) for a in my_alerts(u)];
    return sorted(alerts, key=lambda (a: AlertView) -> float { return -a.created; });
}

def find_alert(u: User, alert_id: str) -> Alert | None {
    for a in my_alerts(u) {
        if a.id == alert_id {
            return a;
        }
    }
    return None;
}

def:protect alert_detail(alert_id: str) -> AlertDetail {
    u = ensure_user();
    a = find_alert(u, alert_id);
    if a is None {
        return AlertDetail(found=False);
    }
    det = AlertDetail(alert=alert_view(a), found=True);
    docs = [a ->:CausedBy:->];
    if docs {
        d = docs[0];
        det.document_kind = d.kind;
        det.document_url = d.url;
        det.provenance = d.provenance;
        det.fixture = d.fixture;
        if d.kind == "budget_pia" {
            det.excerpt = d.body.split("\n")[0];
        } else {
            det.excerpt = d.body[:2500];
        }
        for t in [d ->:About:->] {
            if t.key == a.topic_key {
                det.topic_lines = list(t.budget_lines);
                det.expected_opening = t.expected_opening;
                det.opening_note = t.opening_note;
            }
        }
        det.lines = [LineRow(key=ln.key, name=ln.name, level=ln.level, pia=ln.pia, mapped=ln.key in det.topic_lines) for ln in d.lines];
    }
    return det;
}

def:protect mark_read(alert_id: str, read: bool) -> bool {
    u = ensure_user();
    a = find_alert(u, alert_id);
    if a is None {
        return False;
    }
    a.read = read;
    return True;
}

def:protect sources_status -> list[SourceView] {
    hub = shared_hub();
    ensure_hub(hub, all_adapters());
    return [
        SourceView(key=s.key, name=s.name, kind=s.kind, url=s.url, status=s.status, last_run=s.last_run, last_ok=s.last_ok, last_error=s.last_error, documents=len([s ->:Published:->]), runs=list(reversed(s.runs))[:10])
        for s in [hub ->:HasSource:->]
    ];
}

"""Run the pipeline now over the live sources, delivering to the caller's watches.
Other users get the same signals on the next scheduled run."""
def:protect check_now -> RunSummary {
    u = ensure_user();
    use_llm = llm_ready();
    r = run_pipeline(shared_hub(), all_adapters(), [Recipient(user=u)], use_llm=use_llm);
    log.info("check now: %s. %s", r.summary(), USAGE.line());
    return summary_of([r], use_llm);
}

"""Replay the recorded FY2026 scholarship case (fixtures) into the caller's alerts.
Runs on a private hub in the caller's own root; the alerts are marked as replays."""
def:protect replay_case -> RunSummary {
    u = ensure_user();
    c = get_cycle(REPLAY_CYCLE);
    if c is None {
        return RunSummary(errors=["replay case not configured"]);
    }
    (paths, missing) = cycle_paths(c);
    if missing {
        return RunSummary(errors=[f"missing fixtures: {', '.join(missing)}"]);
    }
    hubs = [h for h in [root -->[?:Hub]] if h.name == "replay"];
    if hubs {
        hub = hubs[0];
    } else {
        hub = Hub(name="replay", created=now());
        root ++> hub;
    }
    shared = shared_hub();
    found = [w for w in [u ->:Follows:->] if w.topic_key == "beca-generacion-bicentenario"];
    if not found {
        w = Watch(topic_key="beca-generacion-bicentenario", created=now());
        u +>:Follows:+> w;
        for t in [shared ->:HasTopic:->] {
            if t.key == "beca-generacion-bicentenario" {
                w +>:WatchesTopic:+> t;
            }
        }
    } else {
        found[0].active = True;
    }
    runs = [prun for (_d, prun) in replay_into(c, paths, hub, [Recipient(user=u)])];
    return summary_of(runs, False);
}
