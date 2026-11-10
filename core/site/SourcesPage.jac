"""Source health: last run, documents, and any errors exactly as the source returned them."""
import from core.api { sources_status, SourceView }
import from core.site.ui { Badge, Card, PageTitle, OfficialLink, fmt_time }

def status_cls(status: str) -> str {
    if status == "ok" {
        return "bg-emerald-50 text-emerald-700 ring-emerald-200";
    }
    if status == "error" {
        return "bg-red-50 text-red-700 ring-red-200";
    }
    return "bg-slate-100 text-slate-600 ring-slate-200";
}

def:pub SourcesPage -> JsxElement {
    has sources: list[SourceView] = [],
        loaded: bool = False;

    async can with entry {
        sources = await sources_status();
        loaded = True;
    }

    <div>
        <PageTitle title="Sources" sub="What ClearHorizon reads, and whether the last read worked. Failures are shown here and never filled in with guesses."/>
        {(not loaded) and <p className="text-sm text-slate-500">Loading…</p>}
        <div className="space-y-3">
            {[<Card key={s.key}>
                <div className="flex flex-wrap items-center gap-2">
                    <h2 className="font-semibold">{s.name}</h2>
                    <Badge text={s.status} cls={status_cls(s.status)}/>
                    <span className="ml-auto text-xs text-slate-400">{str(s.documents) + " documents"}</span>
                </div>
                <div className="mt-1"><OfficialLink url={s.url} label={s.url}/></div>
                <p className="mt-2 text-xs text-slate-500">{"Last run " + fmt_time(s.last_run) + " · last success " + fmt_time(s.last_ok)}</p>
                {s.last_error and <p className="mt-2 rounded-lg bg-red-50 p-2 text-sm text-red-800" data-testid="source-error">{s.last_error}</p>}
                {s.runs and <details className="mt-2 text-xs text-slate-600">
                    <summary className="cursor-pointer">Recent runs</summary>
                    <ul className="mt-1 space-y-1">
                        {[<li key={str(r.ts)}>{fmt_time(r.ts) + " · " + ("ok" if r.ok else "error") + " · " + str(r.fetched) + " fetched, " + str(r.added) + " new" + ((" · " + r.error) if r.error else "")}</li> for r in s.runs]}
                    </ul>
                </details>}
            </Card> for s in sources]}
        </div>
    </div>
}
