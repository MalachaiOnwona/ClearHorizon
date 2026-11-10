"""Alerts feed: newest first, each linking to its official source."""
import from "@jac/runtime" { Link }
import from core.api { list_alerts, check_now, replay_case, server_info, AlertView, RunSummary, ServerInfo }
import from core.site.ui { Badge, Card, PageTitle, OfficialLink, sev_class, signal_label }

def:pub AlertRow(a: AlertView) -> JsxElement {
    <li className={"rounded-xl border bg-white p-4 shadow-sm " + ("border-slate-200" if a.read else "border-teal-300")} data-testid="alert">
        <div className="flex flex-wrap items-center gap-2">
            <Badge text={a.severity} cls={sev_class(a.severity)}/>
            <Badge text={signal_label(a.signal)} cls="bg-white text-slate-700 ring-slate-200"/>
            {a.funding_risk and <Badge text="funding risk" cls="bg-red-50 text-red-700 ring-red-200"/>}
            {a.replay and <Badge text="historical replay (fixtures)" cls="bg-violet-50 text-violet-700 ring-violet-200"/>}
            <span className="ml-auto text-xs text-slate-400">{"published " + a.published if a.published else ""}</span>
        </div>
        <Link to={"/alerts/" + a.id} className="mt-2 block text-base font-semibold text-slate-900 hover:text-teal-800">{a.topic_name}</Link>
        <p className="mt-1 text-sm text-slate-700">{a.summary}</p>
        <div className="mt-3 flex flex-wrap items-center gap-4">
            <OfficialLink url={a.source_url}/>
            <span className="truncate text-xs text-slate-400" title={a.document_title}>{a.document_title}</span>
        </div>
    </li>
}

def:pub AlertsPage -> JsxElement {
    has alerts: list[AlertView] = [],
        loaded: bool = False,
        busy: str = "",
        result: RunSummary | None = None,
        info: ServerInfo | None = None,
        error: str = "";

    async def load {
        try {
            alerts = await list_alerts();
        } except Exception as e {
            error = "Could not load alerts: " + str(e);
        }
        loaded = True;
    }

    async can with entry {
        await load();
        try {
            info = await server_info();
        } except Exception {
            info = None;
        }
    }

    async def run_check {
        busy = "check";
        error = "";
        try {
            result = await check_now();
        } except Exception as e {
            error = "Check failed: " + str(e);
        }
        busy = "";
        await load();
    }

    async def run_replay {
        busy = "replay";
        error = "";
        try {
            result = await replay_case();
        } except Exception as e {
            error = "Replay failed: " + str(e);
        }
        busy = "";
        await load();
    }

    <div>
        <PageTitle title="Alerts" sub="Changes in official sources that affect the topics you watch."/>
        <Card>
            <div className="flex flex-wrap items-center gap-3">
                <button onClick={run_check} disabled={busy != ""} className="rounded-lg bg-teal-600 px-4 py-2 text-sm font-medium text-white hover:bg-teal-700 disabled:opacity-60" data-testid="check-now">
                    {"Checking sources…" if busy == "check" else "Check sources now"}
                </button>
                <button onClick={run_replay} disabled={busy != ""} className="rounded-lg border border-violet-300 bg-violet-50 px-4 py-2 text-sm font-medium text-violet-800 hover:bg-violet-100 disabled:opacity-60" data-testid="replay">
                    {"Replaying…" if busy == "replay" else "Replay the 2026 scholarship case"}
                </button>
                <span className="text-xs text-slate-500">
                    {("Sources are checked automatically " + info.schedule + ". Classifier: " + (("model " + info.model) if info.llm else "keywords (no model)") + ".") if info else ""}
                </span>
            </div>
            {result and <div className="mt-3 text-sm text-slate-600" data-testid="run-result">
                {f"{result.fetched} payloads fetched, {result.new_documents} new documents, {result.signals} topic signals, {result.alerts} new alerts."}
                {result.errors and <ul className="mt-2 list-disc pl-5 text-red-700">{[<li key={e}>{e}</li> for e in result.errors]}</ul>}
            </div>}
            {error and <p className="mt-3 text-sm text-red-600" role="alert">{error}</p>}
        </Card>
        <div className="mt-6">
            {(not loaded) and <p className="text-sm text-slate-500">Loading…</p>}
            {(loaded and not alerts) and <Card>
                <p className="text-sm text-slate-600">No alerts yet. Pick topics on the <Link to="/watches" className="text-teal-700 underline">Watches</Link> page, then check sources now, or replay the recorded 2026 scholarship case to see what an alert looks like.</p>
            </Card>}
            <ul className="space-y-3">
                {[<AlertRow key={a.id} a={a}/> for a in alerts]}
            </ul>
        </div>
    </div>
}
