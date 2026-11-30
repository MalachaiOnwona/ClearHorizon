import from "react" { useEffect }
import from core.api { Snapshot, snapshot }
import from core.site.live { on_live }
import from core.site.AlertCard { AlertCard }

def when(ts: float) -> str {
    if ts <= 0 {
        return "";
    }
    d = new(Date, ts * 1000);
    return d.toISOString()[0:16].replace("T", " ") + " UTC";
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
                    if evt.kind == "scan_done" or evt.kind == "reset" {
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

    <div className="alerts-page">
        <div className="page-head">
            <h1>Alerts</h1>
            <p className="muted">Every warning the monitor raised, newest first, with the evidence and the official channel behind it.</p>
            <div className="chips">
                <button className={"chip" + (" is-on" if mode == "replay" else "")} onClick={lambda { pick_mode("replay"); }}>Replay alerts</button>
                <button className={"chip" + (" is-on" if mode == "live" else "")} onClick={lambda { pick_mode("live"); }}>Live alerts</button>
            </div>
        </div>
        <div className="alerts-grid">
            <div className="alerts-col">
                {if snap and not snap.alerts {
                    <div className="panel empty">No alerts yet. Run the walker from the Monitor page.</div>
                }}
                {if snap {
                    for a in snap.alerts {
                        <AlertCard key={a.id} alert={a} on_change={reload}/>
                    }
                }}
            </div>
            <aside className="panel runs">
                <h2>Scan history</h2>
                <table className="runs-table">
                    <thead>
                        <tr><th>When</th><th>Trigger</th><th>Mode</th><th>As of</th><th>Steps</th><th>Alerts</th><th>Analysis</th></tr>
                    </thead>
                    <tbody>
                        {if snap {
                            for r in snap.runs {
                                <tr key={r.id}>
                                    <td>{when(r.started)}</td>
                                    <td><span className={"trig tr-" + r.trigger}>{r.trigger}</span></td>
                                    <td title={r.error}>{r.mode + (" (+" + str(r.fetched) + ")" if r.mode == "live" else "")}</td>
                                    <td className="mono">{r.as_of}</td>
                                    <td>{str(r.steps)}</td>
                                    <td>{str(r.alerts)}</td>
                                    <td>{r.analyzed_by or r.status}</td>
                                </tr>
                            }
                        }}
                    </tbody>
                </table>
            </aside>
        </div>
    </div>
}
