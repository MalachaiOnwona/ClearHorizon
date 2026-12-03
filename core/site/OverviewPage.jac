import from "react" { useEffect }
import from "@jac/runtime" { Link }
import from core.api { Snapshot, WatchesView, snapshot, watches, unseen_alerts }
import from core.site.live { on_live }
import from core.site.Monitor { PREFS }
import from core.site.plain { ago, time_until }

"""The home page: what ClearHorizon does in three steps, and a small dashboard of what
the person has (things tracked, alerts, last and next check). The checks themselves live
on the "Run a check" page (Monitor)."""
def Stat(value: str, label: str, sub: str, to: str, cta: str, tone: str = "") -> JsxElement {
    <Link to={to} className={"card stat" + ((" stat-" + tone) if tone else "")}>
        <span className="stat-value">{value}</span>
        <span className="stat-label">{label}</span>
        <span className="stat-sub">{sub}</span>
        <span className="stat-cta">{cta} →</span>
    </Link>
}

def:pub OverviewPage -> JsxElement {
    has live: Snapshot | None = None,
        example: Snapshot | None = None,
        view: WatchesView | None = None,
        unseen: int = 0,
        error: str = "";

    async def reload {
        try {
            nonce = int(Date.now());
            view = await watches(nonce);
            live = await snapshot(nonce, "live");
            example = await snapshot(nonce, "replay");
            unseen = await unseen_alerts(nonce);
        } except Exception {
            error = "We can't reach the ClearHorizon server right now. Check that it's running, then reload the page.";
        }
    }

    useEffect(
        lambda {
            off = on_live(
                lambda (evt: any) {
                    if evt.kind in ["scan_done", "reset", "watches", "alerts_seen", "step_done"] {
                        reload();
                    }
                }
            );
            return lambda { off(); };
        },
        []
    );

    async can with entry {
        await reload();
    }

    def open_example {
        PREFS["mode"] = "replay";
    }

    def open_live {
        PREFS["mode"] = "live";
    }

    mine = [w for w in view.watches if w.origin != "seed"] if view else [];
    active = [w for w in mine if w.active];
    live_alerts = live.alerts if live else [];
    example_alerts = example.alerts if example else [];
    serious = [a for a in live_alerts if a.severity in ["critical", "warning"]];
    runs = (live.runs if live else []) + (example.runs if example else []);
    last = max([r.finished or r.started for r in runs]) if runs else 0.0;
    every_h = int(live.schedule_seconds / 3600) if live and live.schedule_seconds else 6;
    next_run = live.next_run if live else 0.0;
    auto_on = live is not None and live.monitor_mode == "live" and next_run > 0;
    full_name = view.person.name if view else "";
    name = full_name.split(" ")[0] if full_name else "";
    plan = view.person.plan if view else "";

    <div className="page home">
        <div className="page-intro">
            <h1>{("Hi " + name + ", here's") if name else "Here's"} where things stand</h1>
            <p className="lead">
                ClearHorizon watches what the Peruvian government publishes and tells you, in time, when a decision
                could affect your plan, and what you can do about it.
            </p>
        </div>

        {if error {
            <div className="notice notice-error" role="alert">{error}</div>
        }}

        <section className="stats" aria-label="Your summary">
            <Stat
                value={str(len(active))}
                label={"thing" + ("" if len(active) == 1 else "s") + " being tracked"}
                sub={(str(len(mine) - len(active)) + " paused") if len(mine) > len(active) else ("Nothing yet" if len(mine) == 0 else "All active")}
                to="/watches"
                cta="What I'm tracking"
            />
            <Stat
                value={str(len(live_alerts))}
                label={"alert" + ("" if len(live_alerts) == 1 else "s") + " on real updates"}
                sub={(str(unseen) + " new since you last looked") if unseen > 0 else ((str(len(serious)) + " need action") if len(serious) > 0 else "Nothing urgent")}
                to="/alerts"
                cta="See alerts"
                tone={"warn" if unseen > 0 or len(serious) > 0 else ""}
            />
            <Stat
                value={ago(last) if last else "never"}
                label="last check"
                sub={("Next automatic check in " + time_until(next_run)) if auto_on else "Automatic checks are off"}
                to="/check"
                cta="Run a check"
            />
        </section>

        {if plan {
            <section className="card plan-quote home-plan">
                <span className="plan-label">{(full_name + "'s plan") if full_name else "Your plan"}</span>
                <p>{plan}</p>
                <Link to="/plan" className="plan-edit">Update my plan →</Link>
            </section>
        }}

        <section aria-labelledby="how-title">
            <h2 id="how-title" className="home-h2">How it works</h2>
            <ol className="how-cards">
                <li className="card how-card">
                    <span className="how-num">1</span>
                    <strong>Tell us your plan and what you rely on</strong>
                    <span className="muted">A scholarship, a salary, a pension, a program… and the date you need it by.</span>
                    <div className="how-actions">
                        <Link to="/plan" className="btn btn-quiet">Go to My plan</Link>
                        <Link to="/watches" className="btn btn-quiet">Go to What I'm tracking</Link>
                    </div>
                </li>
                <li className="card how-card">
                    <span className="how-num">2</span>
                    <strong>We read the official sources</strong>
                    <span className="muted">El Peruano, gob.pe and Congress, automatically every {str(every_h)} hours, or whenever you ask.</span>
                    <div className="how-actions">
                        <Link to="/check" className="btn btn-quiet" onClick={open_live}>Run a check now</Link>
                    </div>
                </li>
                <li className="card how-card">
                    <span className="how-num">3</span>
                    <strong>You get an alert and a to-do list</strong>
                    <span className="muted">If something published could hurt your plan: what it means for you and the next steps.</span>
                    <div className="how-actions">
                        <Link to="/alerts" className="btn btn-quiet">Go to Alerts</Link>
                    </div>
                </li>
            </ol>
        </section>

        <section className="card home-example">
            <div>
                <p className="story-tag">Example story</p>
                <h2>Would {full_name or "Anthony"} have known in time?</h2>
                <p className="muted">
                    Replay Anthony's real 2026 scholarship story, date by date, and see when ClearHorizon would have
                    raised the alarm. {str(len(example_alerts)) + " example alert" + ("" if len(example_alerts) == 1 else "s") + " so far."}
                </p>
            </div>
            <Link to="/check" className="btn btn-primary" onClick={open_example}>Play the example</Link>
        </section>
    </div>
}
