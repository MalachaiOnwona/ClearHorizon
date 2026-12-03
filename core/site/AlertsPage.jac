import from "react" { useEffect }
import from "@jac/runtime" { Link }
import from core.api { Snapshot, snapshot, mark_alerts_seen }
import from core.site.toast { take_alert_mode }
import from core.site.live { on_live }
import from core.site.AlertCard { AlertCard }
import from core.site.plain {
    LevelBadge,
    ModeSwitch,
    alert_levels,
    level_meaning,
    nice_date,
    nice_time,
    trigger_name
}

def:pub AlertsPage -> JsxElement {
    has snap: Snapshot | None = None,
        mode: str = "replay";

    async def reload(want: str = "") {
        snap = await snapshot(int(Date.now()), want or mode);
    }

    async def pick_mode(m: str) {
        mode = m;
        await reload(m);
    }

    useEffect(
        lambda {
            off = on_live(
                lambda (evt: any) {
                    if evt.kind == "scan_done" {
                        reload();
                        mark_alerts_seen();
                    } elif evt.kind == "reset" {
                        reload();
                    }
                }
            );
            return lambda { off(); };
        },
        []
    );

    async can with entry {
        focus = take_alert_mode();
        if focus {
            mode = focus;
        }
        await reload(focus);
        await mark_alerts_seen();
    }

    alerts = snap.alerts if snap else [];
    <div className="page">
        <div className="page-intro">
            <h1>Alerts</h1>
            <p className="lead">
                When an official document could affect something you track, it appears here with what it means for
                you and what you can do about it. Newest first.
            </p>
        </div>

        <ModeSwitch mode={mode} on_pick={pick_mode}/>

        <section className="card level-key" aria-labelledby="key-title">
            <h2 id="key-title">What the alert levels mean</h2>
            <ul>
                {for lv in alert_levels() {
                    <li key={lv}>
                        <LevelBadge status={lv}/>
                        <span>{level_meaning(lv)}</span>
                    </li>
                }}
            </ul>
        </section>

        {if snap and not alerts {
            <section className="card empty-state">
                <div className="empty-icon" aria-hidden="true">✓</div>
                {if mode == "live" {
                    <div>
                        <h2>No alerts right now</h2>
                        <p>
                            We haven't found anything in the official sources that threatens what you track. That
                            only covers what has been published so far, so keep your list up to date.
                        </p>
                        <p><Link to="/check" className="btn btn-primary">Run a check now</Link></p>
                    </div>
                } else {
                    <div>
                        <h2>The example hasn't been run yet</h2>
                        <p>Run the 2026 example on the "Run a check" page to see the alert it would have raised.</p>
                        <p><Link to="/check" className="btn btn-primary">Go to the example</Link></p>
                    </div>
                }}
            </section>
        }}
        {if not snap {
            <p className="loading">Loading your alerts…</p>
        }}

        <div className="alert-stack">
            {for a in alerts {
                <AlertCard key={a.id} alert={a} on_change={reload}/>
            }}
        </div>

        {if snap and snap.runs {
            <details className="card history">
                <summary>Check history <span className="muted">({str(len(snap.runs))} checks)</span></summary>
                <div className="table-scroll">
                    <table className="history-table">
                        <thead>
                            <tr>
                                <th>When</th>
                                <th>Started by</th>
                                <th>What was checked</th>
                                <th>Alerts</th>
                                <th>Result</th>
                            </tr>
                        </thead>
                        <tbody>
                            {for r in snap.runs {
                                <tr key={r.id}>
                                    <td>{nice_time(r.started)}</td>
                                    <td>{trigger_name(r.trigger)}</td>
                                    <td title={r.error}>
                                        {(
                                            "Real updates · " + str(r.fetched) + " new document(s)"
                                            if r.mode == "live"
                                            else "Example as of " + nice_date(r.as_of)
                                        )}
                                    </td>
                                    <td>{str(r.alerts)}</td>
                                    <td>
                                        {(
                                            ("Reviewed by AI" if r.analyzed_by == "llm" else "Built-in rules")
                                            if r.analyzed_by
                                            else r.status
                                        )}
                                        {" · " + str(r.steps) + " steps"}
                                    </td>
                                </tr>
                            }}
                        </tbody>
                    </table>
                </div>
            </details>
        }}
    </div>
}
