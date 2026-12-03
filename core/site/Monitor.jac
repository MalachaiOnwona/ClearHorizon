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
import from core.site.toast { notify }
import from core.site.WalkerGraph { WalkerGraph }
import from core.site.AlertCard { AlertCard }
import from core.site.plain {
    LevelBadge,
    ModeSwitch,
    ago,
    time_until,
    nice_date,
    plain_text,
    kind_name
}

"""The person's Overview choices, kept outside the component so they survive switching tabs."""
glob PREFS: dict[str, any] = {"mode": "replay", "as_of": "2026-05-15", "pace": 0.7, "use_llm": True};

"""The date the example starts on: the moment the story turns (May 2026)."""
glob DEFAULT_AS_OF: dict[str, str] = {"replay": "2026-05-15"};

"""What one live step means, in plain words. The server's own message stays as the detail."""
def step_title(phase: str, ntype: str, label: str, message: str) -> str {
    if phase == "skip" {
        return "Not published yet on that date: " + label;
    }
    if phase == "clear" {
        return "No threat found in these sources";
    }
    if phase == "deliver" {
        return "Alert sent to you";
    }
    if message.startswith("Budget diff") {
        return "Compared this year's budget with last year's";
    }
    if message.startswith("Text rules") {
        return "Looked for warning words (suspended, repealed, cut, no funding…)";
    }
    if message.startswith("Asking the model") {
        return "Asked AI what this means for your plan";
    }
    if message.startswith("Planning") {
        return "Prepared next steps you can take";
    }
    if message.startswith("Channel unavailable") {
        return "Couldn't reach a source, skipped it";
    }
    if ntype == "root" {
        return "Started the check";
    }
    if ntype == "user" {
        return "Read your plan";
    }
    if ntype == "topic" {
        return "Looking at: " + label;
    }
    if ntype == "source" {
        return ("Searched " + label) if phase == "analyze" else ("Checking " + label);
    }
    if ntype == "document" {
        return "Read: " + label;
    }
    if ntype == "alert" {
        return "Raised an alert" if phase == "create" else "Alert already raised, updated it";
    }
    if ntype == "step" {
        return "Suggested a next step";
    }
    return label or message;
}

def step_tone(phase: str, ntype: str, message: str) -> str {
    if phase == "skip" or message.startswith("Channel unavailable") {
        return "dim";
    }
    if ntype == "alert" {
        return "alert";
    }
    if phase == "clear" or phase == "deliver" {
        return "good";
    }
    return "";
}

def step_mark(tone: str) -> str {
    if tone == "alert" {
        return "!";
    }
    if tone == "dim" {
        return "–";
    }
    return "✓";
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
            error = "We can't reach the ClearHorizon server right now. Check that it's running, then reload the page.";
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
            feed = [
                {
                    "id": "s" + str(evt.seq),
                    "title": ("Automatic check started" if evt.data.trigger == "schedule" else "Check started"),
                    "detail": (
                        ("Real updates" if scan_mode == "live" else "Example, as published by " + nice_date(evt.data.as_of))
                        + (" · AI double-checks matches" if evt.data.llm else " · built-in rules")
                    ),
                    "tone": "start"
                }
            ];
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
            msg: str = d.message or "";
            tone = step_tone(d.phase, n.type, msg);
            feed = [
                {
                    "id": "e" + str(evt.seq),
                    "title": step_title(d.phase, n.type, n.label or "", msg),
                    "detail": plain_text(msg),
                    "tone": tone
                }
            ] + feed[:120];
        } elif kind == "scan_done" {
            running = False;
            watching = "";
            found = len(evt.data.alerts);
            feed = [
                {
                    "id": "d" + str(evt.seq),
                    "title": (
                        "Finished: " + (str(found) + (" alert" if found == 1 else " alerts") + " raised" if found else "no threat found in these sources")
                    ),
                    "detail": (
                        str(evt.data.steps) + " steps"
                        + (
                            (
                                " · " + str(evt.data.fetched) + " new document(s) collected"
                                + ((" · " + str(len(evt.data.errors)) + " source(s) couldn't be reached") if evt.data.errors and len(evt.data.errors) > 0 else "")
                            )
                            if evt.data.mode == "live"
                            else ""
                        )
                    ),
                    "tone": "alert" if found else "good"
                }
            ] + feed;
            if not replaying {
                reload();
            }
        } elif kind == "scan_failed" {
            running = False;
            error = "The check didn't finish: " + evt.data.error;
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
            error = "A check is already running. You're seeing that one.";
        } elif res.status == "failed" {
            error = "The check failed. Try again in a moment.";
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
        try {
            n = await reset_demo(mode);
        } except Exception {
            n = -2;
        }
        if n == -1 {
            notify("A check is running right now. Clear the results when it finishes.", "bad");
            return;
        } elif n < 0 {
            notify("We couldn't clear the results. Check that the server is running and try again.", "bad");
            return;
        }
        notify("The example results were cleared." if mode == "replay" else "Your alerts were cleared.");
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
    every_h = int(snap.schedule_seconds / 3600) if snap and snap.schedule_seconds else 6;
    point = [p for p in snap.replay if p.as_of == as_of] if snap else [];
    name = snap.person.name if snap and snap.person.name else "";

    <div className="page overview">
        <section className="how-it-works" aria-label="How ClearHorizon works">
            <div className="how-step">
                <span className="how-num">1</span>
                <div>
                    <strong>Tell us what you rely on</strong>
                    <span>A scholarship, a salary, a pension, a program…</span>
                </div>
            </div>
            <div className="how-step">
                <span className="how-num">2</span>
                <div>
                    <strong>We read the official sources</strong>
                    <span>El Peruano, gob.pe and Congress, every {str(every_h)} hours</span>
                </div>
            </div>
            <div className="how-step">
                <span className="how-num">3</span>
                <div>
                    <strong>You get an alert and a to-do list</strong>
                    <span>If something published could hurt your plan</span>
                </div>
            </div>
        </section>

        <ModeSwitch mode={mode} on_pick={pick_mode} disabled={running}/>

        <section className="card status-card">
            {if mode == "replay" {
                <div className="status-intro">
                    <p className="story-tag">Example story</p>
                    <h1>Would {name or "Anthony"} have known in time?</h1>
                    <p className="lead">
                        This replays Anthony's real 2026 story (real Congress bills, an El Peruano decree and PRONABEC's call)
                        as published on each date, so you can see when ClearHorizon would have raised the alarm and how much warning it would have given.
                    </p>
                </div>
            } else {
                <div className="status-intro">
                    <h1>{("Hi " + name + ", here") if name else "Here"}'s what we're keeping an eye on</h1>
                    <p className="lead">We check the official sources for anything that could affect each of these.</p>
                </div>
            }}
            {if snap and snap.person.plan {
                <div className="plan-quote">
                    <span className="plan-label">{(name + "'s plan") if name else "Your plan"}</span>
                    <p>{snap.person.plan}</p>
                    <Link to="/plan" className="plan-edit">Update my plan →</Link>
                </div>
            }}
            {if not snap {
                <p className="loading">Loading…</p>
            }}
            <ul className="tracked-list">
                {for t in topics {
                    <li key={"ht-" + t.id} className={"tracked" + ("" if t.active else " is-paused")}>
                        <LevelBadge status={t.status}/>
                        <div className="tracked-text">
                            <span className="tracked-title">{t.title}</span>
                            <span className="tracked-sub">
                                {kind_name(t.kind)}
                                {(" · " + t.agency) if t.agency else ""}
                                {(" · key date " + nice_date(t.expected_open)) if t.expected_open else ""}
                                {"" if t.active else " · paused"}
                            </span>
                        </div>
                    </li>
                }}
            </ul>
            {if snap and not topics {
                <div className="nothing-yet">
                    <p>
                        <strong>{"You're not tracking anything yet." if mode == "live" else "The example has been removed."}</strong>
                        {" "}Tell us what you depend on and we'll start watching for changes.
                    </p>
                    <Link to="/watches" className="btn btn-primary">Add something to track</Link>
                </div>
            }}
            {if snap and topics and mode == "live" {
                <p className="status-foot"><Link to="/watches">Add or change what you track →</Link></p>
            }}
        </section>

        <section className="card check-card">
            <h2>{"Check for changes" if mode == "live" else "Play the example"}</h2>
            {if mode == "replay" {
                <div className="replay-pick">
                    <p className="step-label">Pick a moment in the story:</p>
                    <div className="date-chips">
                        {if snap {
                            for p in snap.replay {
                                <button
                                    key={"rp-" + p.label}
                                    className={"date-chip" + (" is-on" if p.as_of == as_of else "")}
                                    aria-pressed={p.as_of == as_of}
                                    onClick={lambda { as_of = p.as_of; }}
                                    disabled={running}
                                >
                                    {p.label}
                                </button>
                            }
                        }}
                    </div>
                    {if point {
                        <p className="date-note">{point[0].note}</p>
                    }}
                </div>
            } else {
                <p className="check-explain">
                    Look for new publications about everything you track, right now.
                    {" " + (str(snap.live_documents) + " official documents collected so far.") if snap else ""}
                </p>
            }}
            <div className="check-row">
                <button className="btn btn-primary btn-big" onClick={run_scan} disabled={running}>
                    {(
                        ("Automatic check running…" if watching == "schedule" else "Checking…")
                        if running
                        else (
                            "Check now"
                            if mode == "live"
                            else ("Check as of " + point[0].label if point else "Run the example")
                        )
                    )}
                </button>
                {if snap {
                    <p className="auto-note">
                        <span className="auto-dot" aria-hidden="true"></span>
                        {"We also check " + ("your real updates" if snap.monitor_mode == "live" else "the example") + " automatically every " + str(every_h) + " hours. "}
                        {"Next automatic check " + time_until(snap.next_run) + ". "}
                        {(
                            "Last one " + ago(last_sched[0].started) + ", " + str(last_sched[0].alerts) + " alert(s)."
                            if last_sched
                            else "None yet since the server started."
                        )}
                    </p>
                }}
            </div>
            {if error {
                <div className="notice notice-error" role="alert">{error}</div>
            }}

            <div className="progress" aria-live="polite">
                <h3>{"What we're checking" if running else "What we checked"}</h3>
                {if not feed {
                    <p className="muted">
                        {(
                            "Press the button above. Each source we read and each document we find will appear here as it happens."
                            if mode == "live"
                            else "Pick a date and press the button. Each step appears here as it happens. Tip: try Dec 2025 first, then May 2026."
                        )}
                    </p>
                }}
                <ol className="progress-list">
                    {for f in feed {
                        <li key={f["id"]} className={"progress-item tone-" + f["tone"]}>
                            <span className="progress-mark" aria-hidden="true">{step_mark(f["tone"])}</span>
                            <div>
                                <div className="progress-title">{f["title"]}</div>
                                {if f["detail"] and f["detail"] != f["title"] {
                                    <div className="progress-detail">{f["detail"]}</div>
                                }}
                            </div>
                        </li>
                    }}
                </ol>
            </div>

            <details className="more">
                <summary>Show the map of everything we check</summary>
                <p className="muted small">
                    How the check moves from your plan, to what you track, to each official source and document. The
                    moving dot shows where it is right now.
                </p>
                <div className="map-legend">
                    <span><span className="lg lg-current"></span>checking now</span>
                    <span><span className="lg lg-visited"></span>already read</span>
                    <span><span className="lg lg-skipped"></span>not published yet</span>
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
            </details>

            <details className="more">
                <summary>More options</summary>
                <div className="options">
                    <label className="option">
                        <input
                            type="checkbox"
                            checked={use_llm}
                            onChange={lambda (e: ChangeEvent) { use_llm = e.target.checked; }}
                        />
                        <span>
                            <strong>Use AI to double-check matches and explain them</strong>
                            <span className="option-hint">
                                {(
                                    "Uses " + snap.model + ". Without it, built-in rules decide alone."
                                    if snap and snap.llm
                                    else "AI isn't set up on this server, so built-in rules are used either way."
                                )}
                            </span>
                        </span>
                    </label>
                    <label className="option" htmlFor="pace">
                        <span>
                            <strong>Step-by-step speed</strong>
                            <span className="option-hint">Pause {str(pace)} seconds on each step so you can follow along (0 = as fast as possible).</span>
                        </span>
                    </label>
                    <input
                        id="pace"
                        className="range"
                        type="range"
                        min="0"
                        max="2"
                        step="0.1"
                        value={pace}
                        onChange={lambda (e: ChangeEvent) { pace = float(e.target.value); }}
                    />
                    <div className="option">
                        <span>
                            <strong>{"Clear the example results" if mode == "replay" else "Clear my alerts"}</strong>
                            <span className="option-hint">
                                Removes the {"example's" if mode == "replay" else "real-update"} alerts and check history.
                                What you track and the documents already collected are kept.
                            </span>
                        </span>
                        <button className="btn btn-quiet" onClick={reset} disabled={running}>Clear</button>
                    </div>
                </div>
            </details>
        </section>

        <section className="latest">
            <div className="section-head">
                <h2>Latest alert</h2>
                {if latest {
                    <Link to="/alerts">See all alerts →</Link>
                }}
            </div>
            {if latest {
                <AlertCard alert={latest} compact={True} on_change={reload}/>
            } else {
                <div className="card empty-state">
                    <div className="empty-icon" aria-hidden="true">✓</div>
                    <div>
                        <h3>{"No threats found in the sources we checked" if mode == "live" else "No alert in the example yet"}</h3>
                        <p className="muted">
                            {(
                                "When a new official document about something you track could hurt your plan, the alert shows up here with what you can do."
                                if mode == "live"
                                else "Try \"Dec 2025\", then \"May 2026\": the call window has passed and Congress asks to fund the beca. Then \"Sep 2026\": the call opens with 20 places."
                            )}
                        </p>
                    </div>
                </div>
            }}
        </section>
    </div>
}
