import os;
import time;
import from typing { Generator }
import from core.env { load_env }
import from core.graph {
    User,
    Topic,
    GovernmentSource,
    SourceDocument,
    Alert,
    ActionableNextStep,
    ScanRun,
    users,
    user_topics,
    topic_sources,
    source_documents,
    topic_alerts,
    all_alerts,
    alert_steps,
    find_step,
    find_alert,
    alert_topic,
    scan_runs
}
import from core.analysis { llm_ready, WatchDraft, known_institution_lines }
import from core.live { emit, events_after, latest_seq, wait_events }
import from core.monitor {
    SCHEDULE_SECONDS,
    ensure_seed,
    reset_replay,
    run_scan,
    scan_running,
    scan_running_mode,
    scan_mode,
    monitor_mode,
    documents_for,
    next_tick,
    node_view,
    scans_topic,
    create_watch,
    update_watch,
    delete_watch,
    set_watch_active,
    update_person,
    draft_watch_for,
    the_user
}
import from core.replay { REPLAY_POINTS }

"""Every endpoint ClearHorizon serves.

They are `def:pub`: ClearHorizon has one person (no accounts yet), so everything lives
on the shared commons graph and anyone who can reach the server can watch the walker and
edit the watches. Per-user watches (each person's plan on their own root) are a
`def:protect` switch away.
"""
obj GraphNode {
    has id: str = "",
        ntype: str = "",
        label: str = "",
        sub: str = "",
        status: str = "",
        kind: str = "",
        done: bool = False;
}

obj GraphEdge {
    has src: str = "",
        dst: str = "",
        kind: str = "";
}

obj StepView {
    has id: str = "",
        kind: str = "",
        title: str = "",
        detail: str = "",
        when: str = "",
        done: bool = False;
}

obj AlertView {
    has id: str = "",
        topic: str = "",
        topic_title: str = "",
        severity: str = "",
        headline: str = "",
        summary: str = "",
        evidence: list[str] = [],
        source_refs: list[str] = [],
        source_urls: list[str] = [],
        baseline_year: int = 0,
        baseline_amount: float = 0.0,
        current_year: int = 0,
        current_amount: float = 0.0,
        change_pct: float = 0.0,
        lead_days: int = 0,
        as_of: str = "",
        confidence: float = 0.0,
        analyzed_by: str = "",
        updated: float = 0.0,
        mode: str = "replay",
        steps: list[StepView] = [];
}

obj RunView {
    has id: str = "",
        trigger: str = "",
        as_of: str = "",
        started: float = 0.0,
        finished: float = 0.0,
        steps: int = 0,
        documents: int = 0,
        alerts: int = 0,
        analyzed_by: str = "",
        status: str = "",
        mode: str = "replay",
        fetched: int = 0,
        error: str = "";
}

obj ReplayPoint {
    has as_of: str = "",
        label: str = "",
        note: str = "";
}

obj PersonView {
    has name: str = "",
        profile: str = "",
        plan: str = "",
        plan_deadline: str = "";
}

obj TopicView {
    has id: str = "",
        title: str = "",
        agency: str = "",
        status: str = "",
        watch_year: int = 0,
        expected_open: str = "",
        last_as_of: str = "",
        kind: str = "",
        origin: str = "",
        active: bool = True;
}

"""A watch as the setup screen edits it: the whole profile."""
obj WatchView {
    has id: str = "",
        title: str = "",
        kind: str = "program",
        description: str = "",
        jurisdiction: str = "Peru",
        program: str = "",
        agency: str = "",
        institutions: list[str] = [],
        sector: str = "",
        keywords: list[str] = [],
        also_match: list[str] = [],
        gazette_query: str = "",
        threat_terms: list[str] = [],
        budget_line: str = "",
        watch_year: int = 0,
        expected_open: str = "",
        status: str = "",
        origin: str = "user",
        active: bool = True,
        drafted_by: str = "",
        last_scanned: float = 0.0,
        live_documents: int = 0,
        alerts: int = 0;
}

obj WatchesView {
    has person: PersonView = PersonView(),
        watches: list[WatchView] = [],
        llm: bool = False,
        model: str = "",
        institutions: list[str] = [];
}

obj DraftResult {
    has watch: WatchView = WatchView(),
        drafted_by: str = "rules",
        notes: str = "";
}

obj Snapshot {
    has person: PersonView = PersonView(),
        topics: list[TopicView] = [],
        nodes: list[GraphNode] = [],
        edges: list[GraphEdge] = [],
        alerts: list[AlertView] = [],
        runs: list[RunView] = [],
        replay: list[ReplayPoint] = [],
        llm: bool = False,
        model: str = "",
        running: str = "",
        running_mode: str = "",
        schedule_seconds: int = 0,
        next_run: float = 0.0,
        mode: str = "replay",
        monitor_mode: str = "live",
        live_documents: int = 0,
        seq: int = 0;
}

obj ScanResult {
    has run_id: str = "",
        status: str = "";
}

glob _env_loaded: int = load_env();

def model_name -> str {
    return os.environ.get("BYLLM_DEFAULT_MODEL", "") or "anthropic/claude-sonnet-5-5";
}

def _node(v: dict[str, any]) -> GraphNode {
    return GraphNode(
        id=v.get("id", ""),
        ntype=v.get("type", ""),
        label=v.get("label", ""),
        sub=v.get("sub", ""),
        status=v.get("status", ""),
        kind=v.get("kind", ""),
        done=bool(v.get("done", False))
    );
}

def topic_title_of(a: Alert) -> str {
    t = alert_topic(a);
    return t.title if t else "";
}

def _alert(a: Alert) -> AlertView {
    return AlertView(
        id=a.id,
        topic=a.topic_id,
        topic_title=topic_title_of(a),
        severity=a.severity,
        headline=a.headline,
        summary=a.summary,
        evidence=a.evidence,
        source_refs=a.source_refs,
        source_urls=a.source_urls,
        baseline_year=a.baseline_year,
        baseline_amount=a.baseline_amount,
        current_year=a.current_year,
        current_amount=a.current_amount,
        change_pct=a.change_pct,
        lead_days=a.lead_days,
        as_of=a.as_of,
        confidence=a.confidence,
        analyzed_by=a.analyzed_by,
        updated=a.updated,
        mode=a.mode,
        steps=[
            StepView(id=s.id, kind=s.kind, title=s.title, detail=s.detail, when=s.when, done=s.done)
            for s in alert_steps(a)
        ]
    );
}

"""The screens' view of the commons in one mode: replay shows the historical documents
and replay alerts; live shows the newest fetched documents and live alerts."""
def build_snapshot(mode: str = "replay") -> Snapshot {
    ensure_seed();
    mode = scan_mode(mode);
    out = Snapshot(
        mode=mode,
        monitor_mode=monitor_mode(),
        llm=llm_ready(),
        model=model_name(),
        running=scan_running(),
        running_mode=scan_running_mode(),
        schedule_seconds=SCHEDULE_SECONDS,
        next_run=next_tick(),
        seq=latest_seq(),
        replay=[ReplayPoint(as_of=p["as_of"], label=p["label"], note=p["note"]) for p in REPLAY_POINTS]
    );
    out.nodes.append(_node(node_view(None)));
    for u in users() {
        out.person = PersonView(name=u.name, profile=u.profile, plan=u.plan, plan_deadline=u.plan_deadline);
        out.nodes.append(_node(node_view(u)));
        out.edges.append(GraphEdge(src="root", dst=u.id, kind="HasUser"));
        for t in [x for x in user_topics(u) if scans_topic(x, mode)] {
            out.topics.append(
                TopicView(
                    id=t.id,
                    title=t.title,
                    agency=t.agency,
                    status=t.status,
                    watch_year=t.watch_year,
                    expected_open=t.expected_open,
                    last_as_of=t.last_as_of,
                    kind=t.kind,
                    origin=t.origin,
                    active=t.active
                )
            );
            out.nodes.append(_node(node_view(t)));
            out.edges.append(GraphEdge(src=u.id, dst=t.id, kind="Watches"));
            for s in topic_sources(t) {
                out.nodes.append(_node(node_view(s)));
                out.edges.append(GraphEdge(src=t.id, dst=s.id, kind="MonitoredBy"));
                out.live_documents += len([d for d in source_documents(s) if d.provenance == "live"]);
                for d in documents_for(s, mode, "") {
                    out.nodes.append(_node(node_view(d)));
                    out.edges.append(GraphEdge(src=s.id, dst=d.id, kind="Published"));
                }
            }
            # the graph view shows the newest alert per topic and its steps
            alerts = [a for a in topic_alerts(t) if a.mode == mode];
            if alerts {
                a = alerts[0];
                out.nodes.append(_node(node_view(a)));
                out.edges.append(GraphEdge(src=t.id, dst=a.id, kind="Raised"));
                out.edges.append(GraphEdge(src=a.id, dst=u.id, kind="Notifies"));
                for s in alert_steps(a) {
                    out.nodes.append(_node(node_view(s)));
                    out.edges.append(GraphEdge(src=a.id, dst=s.id, kind="Suggests"));
                }
            }
        }
    }
    out.alerts = [_alert(a) for a in all_alerts() if a.mode == mode];
    out.runs = [
        RunView(
            id=r.id,
            trigger=r.trigger,
            as_of=r.as_of,
            started=r.started,
            finished=r.finished,
            steps=r.steps,
            documents=r.documents,
            alerts=r.alerts,
            analyzed_by=r.analyzed_by,
            status=r.status,
            mode=r.mode,
            fetched=r.fetched,
            error=r.error
        )
        for r in scan_runs(15)
    ];
    return out;
}

"""Everything a screen draws: the person, the graph, alerts with next steps, scan history,
and the autonomous schedule, for `mode` (replay | live). `nonce` makes each refresh a
distinct call past the client's read cache."""
def:pub snapshot(nonce: int, mode: str = "replay") -> Snapshot {
    return build_snapshot(mode);
}

"""Run one scan now and return when it finishes; every open screen follows it live.
`as_of` replays history (only documents published by that date are read); `pace` is the
pause in seconds at each node so people can follow the walker. `mode` = "replay" reads the
historical set; "live" first fetches current publications from the official channels."""
def:pub start_scan(as_of: str, pace: float, use_llm: bool, mode: str = "replay") -> ScanResult {
    if scan_running() {
        return ScanResult(status="busy");
    }
    rid = run_scan("manual", as_of, pace, use_llm, mode);
    return ScanResult(run_id=rid, status="done" if rid else "failed");
}

"""Clear the alerts, next steps and scan history of one mode (replay | live; '' = both).
Watches and fetched documents stay."""
def:pub reset_demo(mode: str = "replay") -> int {
    if scan_running() {
        return -1;
    }
    ensure_seed();
    n = reset_replay(scan_mode(mode) if mode else "");
    emit("reset", {"removed": n, "mode": mode});
    return n;
}

def watch_view(t: Topic) -> WatchView {
    live = 0;
    for s in topic_sources(t) {
        live += len([d for d in source_documents(s) if d.provenance == "live"]);
    }
    return WatchView(
        id=t.id,
        title=t.title,
        kind=t.kind,
        description=t.description,
        jurisdiction=t.jurisdiction,
        program=t.program,
        agency=t.agency,
        institutions=list(t.institutions),
        sector=t.sector,
        keywords=list(t.keywords),
        also_match=list(t.also_match),
        gazette_query=t.gazette_query,
        threat_terms=list(t.threat_terms),
        budget_line=t.budget_line,
        watch_year=t.watch_year,
        expected_open=t.expected_open,
        status=t.status,
        origin=t.origin,
        active=t.active,
        drafted_by=t.drafted_by,
        last_scanned=t.last_scanned,
        live_documents=live,
        alerts=len(topic_alerts(t))
    );
}

def draft_view(d: WatchDraft) -> WatchView {
    return WatchView(
        title=d.title,
        kind=d.kind,
        description=d.description,
        jurisdiction=d.jurisdiction,
        program=d.program,
        agency=d.agency,
        institutions=list(d.institutions),
        sector=d.sector,
        keywords=list(d.keywords),
        also_match=list(d.also_match),
        gazette_query=d.gazette_query,
        threat_terms=list(d.threat_terms),
        budget_line=d.budget_line,
        watch_year=d.watch_year,
        expected_open=d.expected_open
    );
}

"""The person and every watch, with its full profile, for the setup screen."""
def:pub watches(nonce: int) -> WatchesView {
    ensure_seed();
    out = WatchesView(llm=llm_ready(), model=model_name(), institutions=known_institution_lines());
    u = the_user();
    if u {
        out.person = PersonView(name=u.name, profile=u.profile, plan=u.plan, plan_deadline=u.plan_deadline);
        out.watches = [watch_view(t) for t in user_topics(u)];
    }
    return out;
}

"""Draft a watch profile from what the person typed: by the model when `use_llm` and a
key are available, else by the offline concept rules. Nothing is saved yet."""
def:pub draft_watch_from_text(request: str, use_llm: bool) -> DraftResult {
    if not request.strip() {
        return DraftResult(notes="Describe what you want to watch first.");
    }
    (d, author) = draft_watch_for(request, use_llm);
    return DraftResult(watch=draft_view(d), drafted_by=author, notes=d.notes);
}

"""Create (empty `topic_id`) or update a watch from the setup form."""
def:pub save_watch(
    topic_id: str,
    title: str,
    kind: str,
    description: str,
    program: str,
    agency: str,
    institutions: list[str],
    sector: str,
    keywords: list[str],
    also_match: list[str],
    gazette_query: str,
    threat_terms: list[str],
    budget_line: str,
    watch_year: int,
    expected_open: str,
    drafted_by: str = "form"
) -> WatchView {
    d = WatchDraft(
        title=title,
        kind=kind,
        description=description,
        jurisdiction="Peru",
        program=program,
        agency=agency,
        institutions=institutions,
        sector=sector,
        keywords=keywords,
        also_match=also_match,
        gazette_query=gazette_query,
        threat_terms=threat_terms,
        budget_line=budget_line,
        watch_year=watch_year,
        expected_open=expected_open
    );
    t = update_watch(topic_id, d) if topic_id else create_watch(d, drafted_by);
    if t is None {
        return WatchView();
    }
    emit("watches", {"id": t.id});
    return watch_view(t);
}

def:pub pause_watch(topic_id: str, active: bool) -> bool {
    ok = set_watch_active(topic_id, active);
    if ok {
        emit("watches", {"id": topic_id});
    }
    return ok;
}

"""Delete a watch you set up, with its documents and alerts (the demo watch can only be paused)."""
def:pub remove_watch(topic_id: str) -> int {
    if scan_running() {
        return -1;
    }
    n = delete_watch(topic_id);
    if n > 0 {
        emit("watches", {"id": topic_id});
    }
    return n;
}

def:pub save_person(name: str, profile: str, plan: str, plan_deadline: str) -> bool {
    ok = update_person(name, profile, plan, plan_deadline);
    if ok {
        emit("watches", {"person": True});
    }
    return ok;
}

"""How many alerts the person hasn't seen yet: the badge on the Alerts tab."""
def:pub unseen_alerts(nonce: int) -> int {
    return len([a for a in all_alerts() if not a.seen]);
}

"""The person opened the Alerts page: every alert counts as seen."""
def:pub mark_alerts_seen -> int {
    fresh = [a for a in all_alerts() if not a.seen];
    for a in fresh {
        a.seen = True;
    }
    if fresh {
        emit("alerts_seen", {"count": len(fresh)});
    }
    return len(fresh);
}

def:pub set_step_done(step_id: str, done: bool) -> bool {
    s = find_step(step_id);
    if s is None {
        return False;
    }
    s.done = done;
    emit("step_done", {"id": step_id, "done": done});
    return True;
}

"""Events since `after`, without streaming: the phone polls this while a scan runs."""
def:pub events_since(after: int, nonce: int) -> list[dict[str, any]] {
    return events_after(after);
}

"""The live stream every web screen holds open: walker steps, scan start/finish, resets."""
def:pub live(after: int) {
    def stream -> Generator[dict[str, any], None, None] {
        cursor = after if after > 0 else latest_seq();
        yield {"kind": "hello", "seq": cursor};
        deadline = time.time() + 600;
        while time.time() < deadline {
            batch = wait_events(cursor, 8.0);
            if not batch {
                yield {"kind": "ping", "seq": cursor};
                continue;
            }
            for e in batch {
                cursor = e["seq"];
                yield e;
            }
        }
    }
    report stream();
}
