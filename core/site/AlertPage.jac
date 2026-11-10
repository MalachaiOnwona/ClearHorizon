"""One alert: what fired, the evidence, the official document, and (for budget
alerts) the budget lines with the topic's mapped lines highlighted."""
import from "@jac/runtime" { Link }
import from core.api { alert_detail, mark_read, AlertDetail, LineRow }
import from core.site.ui { Badge, Card, OfficialLink, sev_class, signal_label }

def soles(x: float) -> str {
    digits = str(int(x));
    out = "";
    count = 0;
    for i in range(len(digits) - 1, -1, -1) {
        out = digits[i] + out;
        count += 1;
        if count % 3 == 0 and i > 0 {
            out = "," + out;
        }
    }
    return "S/ " + out;
}

def:pub AlertPage(alert_id: str) -> JsxElement {
    has det: AlertDetail | None = None,
        loaded: bool = False;

    async can with entry {
        got: AlertDetail | None = None;
        got = await alert_detail(alert_id);
        det = got;
        loaded = True;
        if got and got.found and not got.alert.read {
            await mark_read(alert_id, True);
        }
    }

    if not loaded {
        return <p className="text-sm text-slate-500">Loading…</p>;
    }
    if not det or not det.found {
        return <Card><p className="text-sm">Alert not found. <Link to="/" className="text-teal-700 underline">Back to alerts</Link></p></Card>;
    }
    a = det.alert;
    <div className="space-y-4">
        <Link to="/" className="text-sm text-slate-500 hover:text-slate-900">← All alerts</Link>
        <Card>
            <div className="flex flex-wrap items-center gap-2">
                <Badge text={a.severity} cls={sev_class(a.severity)}/>
                <Badge text={signal_label(a.signal)} cls="bg-white text-slate-700 ring-slate-200"/>
                {a.funding_risk and <Badge text="funding risk" cls="bg-red-50 text-red-700 ring-red-200"/>}
                {a.replay and <Badge text="historical replay (fixtures)" cls="bg-violet-50 text-violet-700 ring-violet-200"/>}
            </div>
            <h1 className="mt-3 text-xl font-semibold">{a.topic_name}</h1>
            <p className="mt-2 text-slate-800">{a.summary}</p>
            <dl className="mt-4 grid grid-cols-1 gap-x-6 gap-y-2 text-sm sm:grid-cols-2">
                <div><dt className="text-slate-500">Official document</dt><dd>{a.document_title}</dd></div>
                <div><dt className="text-slate-500">Published</dt><dd>{a.published}</dd></div>
                <div><dt className="text-slate-500">Signal and method</dt><dd>{a.signal + " · " + a.method}</dd></div>
                <div><dt className="text-slate-500">Evidence</dt><dd className="break-words">{a.evidence}</dd></div>
                {det.expected_opening and <div><dt className="text-slate-500">Expected next opening</dt><dd>{det.expected_opening} <span className="text-slate-500">({det.opening_note})</span></dd></div>}
                <div><dt className="text-slate-500">Provenance</dt><dd className="break-words text-slate-600">{det.provenance}</dd></div>
            </dl>
            <div className="mt-4"><OfficialLink url={a.source_url} label={"Open the official source ↗ " + a.source_url}/></div>
            <p className="mt-3 text-xs text-slate-500">Suggested next step: read the official source and check the program's own channel before you make plans; this alert is a pointer, not legal advice.</p>
        </Card>
        {det.lines and <Card>
            <h2 className="text-sm font-semibold">Budget lines in this document (PIA, soles)</h2>
            <p className="mt-1 text-xs text-slate-500">Highlighted lines are the ones this topic is mapped to (see BACKTEST_RULES.md).</p>
            <table className="mt-3 w-full text-sm">
                <tbody>
                    {[<tr key={ln.key} className={"border-t border-slate-100 " + ("bg-amber-50 font-medium" if ln.mapped else "")}>
                        <td className="py-1 pr-3 font-mono text-xs text-slate-500">{ln.key}</td>
                        <td className="py-1 pr-3">{ln.name}</td>
                        <td className="py-1 text-right tabular-nums">{soles(ln.pia)}</td>
                    </tr> for ln in det.lines]}
                </tbody>
            </table>
        </Card>}
        {(det.excerpt and not det.lines) and <Card>
            <h2 className="text-sm font-semibold">Excerpt</h2>
            <pre className="mt-2 whitespace-pre-wrap text-xs text-slate-700">{det.excerpt}</pre>
        </Card>}
    </div>
}
