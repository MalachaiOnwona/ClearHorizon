import from "react" { useEffect }
import from "@jac/runtime" { Link }
import from core.api {
    Snapshot,
    GraphNode,
    GraphEdge,
    AlertView,
    snapshot,
    start_scan,
    reset_demo
}
import from core.site.live { on_live, scan_log, clear_scan_log }
import from core.site.WalkerGraph { WalkerGraph }
import from core.site.AlertCard { AlertCard }

"""The person's Monitor choices, kept outside the component so they survive switching tabs."""
glob PREFS: dict[str, any] = {"mode": "replay", "as_of": "2026-05-15", "pace": 0.7, "use_llm": True};

"""The replay date the replay starts on: the moment the story turns (May 2026)."""
glob DEFAULT_AS_OF: dict[str, str] = {"replay": "2026-05-15"};

glob PHASE_ICON: dict[str, str] = {
         "enter": "→",
         "read": "▤",
         "skip": "◌",
         "analyze": "✦",
         "create": "＋",
         "clear": "✓",
         "deliver": "✉"
     };

def hours_until(ts: float) -> str {
    left = int(max(0.0, ts - Date.now() / 1000));
    h = int(left / 3600);
    m = int((left - h * 3600) / 60);
    return str(h) + "h " + str(m) + "m";
}

def utc_hm(ts: float) -> str {
    d = new(Date, ts * 1000);
    return d.toISOString()[11:16] + " UTC";
}

def ago(ts: float) -> str {
    if ts <= 0 {
        return "";
    }
    s = int(Date.now() / 1000 - ts);
    if s < 60 {
        return "just now";
    }
    if s < 3600 {
        return str(int(s / 60)) + " min ago";
    }
    if s < 86400 {
        return str(int(s / 3600)) + " h ago";
    }
    return str(int(s / 86400)) + " d ago";
}

def:pub Monitor -> JsxElement {
    has snap: Snapshot | None = None,
        nodes: list[GraphNode] = [],
        edges: list[GraphEdge] = [],
        current: str = "",
        visited: list[str] = [],
        skipped: list[str] = [],
        hot: list[str] = [],
        feed: list[any] = [],
        running: bool = False,
        watching: str = "",
        as_of: str = PREFS["as_of"],
        pace: float = PREFS["pace"],
        use_llm: bool = PREFS["use_llm"],
        mode: str = PREFS["mode"],
        error: str = "";

    async def reload(want: str = "") {
        try {
            fresh = await snapshot(int(Date.now()), want or mode);
            snap = fresh;
            nodes = fresh.nodes;
            edges = fresh.edges;
            if fresh.running and not running {
                running = True;
                watching = fresh.running;
                if fresh.running_mode and fresh.running_mode != fresh.mode {
                    # A scan in the other mode is under way: show that one.
                    mode = fresh.running_mode;
                    await reload(fresh.running_mode);
                }
            }
        } except Exception as e {
            error = "Cannot reach the ClearHorizon server.";
        }
    }

    """Apply one live event. `replaying` = rebuilding the walk from the tab's buffer on
    open, where the server refresh is left to the mount."""
    def on_event(evt: any, replaying: bool = False) {
        kind = evt.kind;
        if kind == "scan_started" {
            scan_mode: str = evt.data.mode or "replay";
            switched = scan_mode != mode;
            mode = scan_mode;
            if scan_mode != "live" and evt.data.as_of {
                as_of = evt.data.as_of;
            }
            if switched and not replaying {
                reload(scan_mode);
            }
            running = True;
            watching = evt.data.trigger;
            current = "root";
            visited = [];
            skipped = [];
            hot = [];
            feed = [{"id": "s" + str(evt.seq), "icon": "◎", "phase": "start", "message": "Scan started (" + evt.data.trigger + ", " + (evt.data.mode or "replay") + ") as of " + evt.data.as_of + (" · model on" if evt.data.llm else " · rules only"), "type": "root"}];
        } elif kind == "step" {
            d = evt.data;
            n = d.node;
            if not [x for x in nodes if x.id == n.id] {
                nodes = nodes + [GraphNode(id=n.id, ntype=n.type, label=n.label, sub=n.sub or "", status=n.status or "", kind=n.kind or "", done=False)];
            }
            if d.parent and not [e for e in edges if e.src == d.parent and e.dst == n.id] and d.edge != "Notifies" {
                edges = edges + [GraphEdge(src=d.parent, dst=n.id, kind=d.edge)];
            }
            current = n.id;
            if d.phase == "skip" {
                skipped = skipped + [n.id];
            } elif n.id not in visited {
                visited = visited + [n.id];
            }
            if d.parent {
                hot = hot + [d.parent + ">" + n.id];
            }
            feed = [{"id": "e" + str(evt.seq), "icon": PHASE_ICON[d.phase] if d.phase in PHASE_ICON else "·", "phase": d.phase, "message": d.message, "type": n.type}] + feed[:120];
        } elif kind == "scan_done" {
            running = False;
            watching = "";
            feed = [{"id": "d" + str(evt.seq), "icon": "■", "phase": "done", "message": "Scan finished: " + str(evt.data.steps) + " steps, " + str(len(evt.data.alerts)) + " alert(s)" + ((" · " + str(evt.data.fetched) + " new live document(s)" + ((" · " + str(len(evt.data.errors)) + " channel(s) unavailable") if evt.data.errors else "")) if evt.data.mode == "live" else ""), "type": "root"}] + feed;
            if not replaying {
                reload();
            }
        } elif kind == "scan_failed" {
            running = False;
            error = "Scan failed: " + evt.data.error;
        } elif kind == "reset" or kind == "step_done" {
            reload();
        }
    }

    useEffect(
        lambda {
            off = on_live(on_event);
            return lambda { off(); };
        },
        []
    );

    async can with entry {
        # Rebuild the latest walk this tab saw (it may have run while another tab was open).
        for evt in scan_log() {
            on_event(evt, True);
        }
        await reload();
    }

    async def run_scan {
        if running {
            return;
        }
        error = "";
        running = True;
        res = await start_scan(as_of if mode != "live" else "", pace, use_llm, mode);
        if res.status == "busy" {
            error = "A scan is already running; watching it instead.";
        } elif res.status == "failed" {
            error = "The scan failed; see the server log.";
            running = False;
        }
    }

    async def pick_mode(m: str) {
        if running or m == mode {
            return;
        }
        clear_scan_log();
        mode = m;
        if m in DEFAULT_AS_OF {
            as_of = DEFAULT_AS_OF[m];
        }
        current = "";
        visited = [];
        skipped = [];
        hot = [];
        feed = [];
        await reload(m);
    }

    async def reset {
        if running {
            return;
        }
        await reset_demo(mode);
        clear_scan_log();
        current = "";
        visited = [];
        skipped = [];
        hot = [];
        feed = [];
        await reload();
    }

    PREFS["mode"] = mode;
    PREFS["as_of"] = as_of;
    PREFS["pace"] = pace;
    PREFS["use_llm"] = use_llm;

    latest: AlertView | None = snap.alerts[0] if snap and snap.alerts else None;
    topics = snap.topics if snap else [];
    last_sched = [r for r in snap.runs if r.trigger == "schedule"] if snap else [];

    <div className="monitor">
        <section className="hero">
            <div>
                <p className="eyebrow">{"Anthony's real story · 2026 replay" if mode == "replay" else "Live · El Peruano, gob.pe, Congreso"}</p>
                <h1>{"Would Anthony have known in time?" if mode != "live" else "Is anything threatening " + (snap.person.name + "'s" if snap else "your") + " plan?"}</h1>
                <p className="lede">
                    {snap.person.plan if snap else "Loading the watch..."}
                </p>
            </div>
            <div className="hero-side">
                {for t in topics {
                    <div key={"ht-" + t.id} className="hero-watch">
                        <div className={"status-chip st-" + (t.status or "unscanned")}>
                            {(t.status or "unscanned").upper()}
                        </div>
                        <div className="hero-topic">{t.title}</div>
                        <div className="hero-sub">{t.agency}</div>
                    </div>
                }}
                {if snap and not topics {
                    <div className="hero-watch">
                        <div className="hero-topic">{"No active watch" if mode == "live" else "No replay watch"}</div>
                        <div className="hero-sub"><Link to="/watches">Set one up →</Link></div>
                    </div>
                }}
            </div>
        </section>

        <section className="controls panel">
            <div className="control-group">
                <span className="control-label">Mode</span>
                <div className="chips">
                    <button
                        className={"chip" + (" is-on" if mode == "replay" else "")}
                        title="Anthony's real 2026 story: real bills, decree and PRONABEC call, as published on each date"
                        onClick={lambda { pick_mode("replay"); }}
                        disabled={running}
                    >
                        Replay 2026
                    </button>
                    <button
                        className={"chip" + (" is-on" if mode == "live" else "")}
                        title="Fetch current publications from the official channels"
                        onClick={lambda { pick_mode("live"); }}
                        disabled={running}
                    >
                        Live sources
                    </button>
                </div>
                <span className="control-note">
                    {(
                        "Fetches El Peruano, gob.pe and Congreso for " + str(len(topics)) + " active watch(es) as of today · "
                        + (str(snap.live_documents) if snap else "0") + " live document(s) on the graph"
                    ) if mode == "live" else "Replays Anthony's real 2026 story: real Congress bills, an El Peruano decree and PRONABEC's call, as published on the chosen date."}
                </span>
            </div>
            {if mode != "live" {
            <div className="control-group">
                <span className="control-label">Replay as of</span>
                <div className="chips">
                    {if snap {
                        for p in snap.replay {
                            <button
                                key={"rp-" + p.label}
                                className={"chip" + (" is-on" if p.as_of == as_of else "")}
                                title={p.note}
                                onClick={lambda { as_of = p.as_of; }}
                                disabled={running}
                            >
                                {p.label}
                            </button>
                        }
                    }}
                </div>
                <span className="control-note">
                    {[p.note for p in snap.replay if p.as_of == as_of][0] if snap and [p for p in snap.replay if p.as_of == as_of] else ""}
                </span>
            </div>
            }}
            <div className="control-row">
                <label className="control-label" htmlFor="pace">Walker pace</label>
                <input
                    id="pace"
                    type="range"
                    min="0"
                    max="2"
                    step="0.1"
                    value={pace}
                    onChange={lambda (e: ChangeEvent) { pace = float(e.target.value); }}
                />
                <span className="mono">{str(pace)}s / node</span>
                <label className="toggle">
                    <input
                        type="checkbox"
                        checked={use_llm}
                        onChange={lambda (e: ChangeEvent) { use_llm = e.target.checked; }}
                    />
                    <span>by llm {"(" + snap.model + ")" if snap and snap.llm else "(no key: rules)"}</span>
                </label>
                <span className="spacer"></span>
                <button className="btn ghost" onClick={reset} disabled={running} title={"Clear " + mode + " alerts and scan history; watches and documents stay"}>{"Reset replay" if mode != "live" else "Reset live alerts"}</button>
                <button className="btn primary" onClick={run_scan} disabled={running}>
                    {("Walking… (" + watching + ")") if running else "Run the walker"}
                </button>
            </div>
            {if error {
                <div className="error-line">{error}</div>
            }}
        </section>

        <section className="panel graph-panel">
            <div className="panel-head">
                <h2>Live walk</h2>
                <span className="legend">
                    <span className="lg lg-current"></span>current
                    <span className="lg lg-visited"></span>visited
                    <span className="lg lg-skipped"></span>not yet published
                </span>
            </div>
            <WalkerGraph
                nodes={nodes}
                edges={edges}
                current={current}
                visited={visited}
                skipped={skipped}
                hot={hot}
                running={running}
            />
        </section>

        <div className="split">
            <section className="panel feed-panel">
                <div className="panel-head">
                    <h2>Walker steps</h2>
                    <span className="muted">{str(len(feed))} events</span>
                </div>
                {if not feed {
                    <p className="empty">{"Pick a replay date and run the walker. Each node it enters shows up here as it happens." if mode != "live" else "Run the walker to fetch today's publications for every active watch. Each node it enters shows up here as it happens."}</p>
                }}
                <ol className="feed">
                    {for f in feed {
                        <li key={f["id"]} className={"feed-item ph-" + f["phase"] + " ty-" + f["type"]}>
                            <span className="feed-icon">{f["icon"]}</span>
                            <span className="feed-msg">{f["message"]}</span>
                        </li>
                    }}
                </ol>
            </section>

            <aside className="side">
                <section className="panel sched">
                    <div className="panel-head">
                        <h2>Autonomous monitor</h2>
                        <span className="pulse-dot"></span>
                    </div>
                    <p>
                        <code>@schedule(interval=21600)</code> walks every watched topic on its own every six hours, with nobody at the keyboard.
                    </p>
                    {if snap {
                        <dl className="kv">
                            <dt>Next run</dt>
                            <dd>in {hours_until(snap.next_run)} ({utc_hm(snap.next_run)})</dd>
                            <dt>Last autonomous run</dt>
                            <dd>{(ago(last_sched[0].started) + " · " + str(last_sched[0].alerts) + " alert(s)") if last_sched else "not yet since this server started"}</dd>
                            <dt>Scans so far</dt>
                            <dd>{str(len(snap.runs))}</dd>
                            <dt>Scheduled mode</dt>
                            <dd>{snap.monitor_mode}</dd>
                        </dl>
                    }}
                </section>
                {if latest {
                    <AlertCard alert={latest} compact={True} on_change={reload}/>
                } else {
                    <section className="panel empty-alert">
                        <h2>No alert yet</h2>
                        <p className="muted">{"Replay \"Dec 2025\", then \"May 2026\": the call window has passed and Congress asks to fund the beca. Then follow the call to \"Today\"." if mode == "replay" else "A live scan raises an alert when a current publication about a watch carries a threat phrase (rules) or the model judges it a threat. Run one to fetch today's documents."}</p>
                    </section>
                }}
            </aside>
        </div>
    </div>
}
