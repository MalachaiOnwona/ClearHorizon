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
    scan_runs
}
import from core.analysis { llm_ready }
import from core.live { emit, events_after, latest_seq, wait_events }
import from core.monitor {
    SCHEDULE_SECONDS,
    ensure_seed,
    reset_replay,
    run_scan,
    scan_running,
    scan_mode,
    monitor_mode,
    documents_for,
    next_tick,
    node_view
}
import from core.replay { REPLAY_POINTS }

"""Every endpoint ClearHorizon serves.

They are `def:pub`: ClearHorizon V1 watches public information for a demo persona, so
everything lives on the shared commons graph and anyone with the link can watch the
walker. Per-user watches (each person's plan on their own root) are a `def:protect`
switch away, as in diffwalker.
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
        last_as_of: str = "";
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

def _alert(a: Alert) -> AlertView {
    return AlertView(
        id=a.id,
        topic=a.topic_id,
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
        for t in user_topics(u) {
            out.topics.append(
                TopicView(
                    id=t.id,
                    title=t.title,
                    agency=t.agency,
                    status=t.status,
                    watch_year=t.watch_year,
                    expected_open=t.expected_open,
                    last_as_of=t.last_as_of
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

"""Clear alerts, next steps and scan history to replay the case from the start."""
def:pub reset_demo -> int {
    if scan_running() {
        return -1;
    }
    ensure_seed();
    n = reset_replay();
    emit("reset", {"removed": n});
    return n;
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
