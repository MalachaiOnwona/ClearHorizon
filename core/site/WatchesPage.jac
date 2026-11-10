"""Choose the topics to watch."""
import from "@jac/runtime" { Link }
import from core.api { list_topics, set_watch, TopicView }
import from core.site.ui { Card, PageTitle }

def:pub WatchesPage -> JsxElement {
    has topics: list[TopicView] = [],
        loaded: bool = False,
        busy: str = "";

    async can with entry {
        topics = await list_topics();
        loaded = True;
    }

    async def toggle(key: str, on: bool) {
        busy = key;
        topics = await set_watch(key, on);
        busy = "";
    }

    <div>
        <PageTitle title="Watches" sub="Topics you want alerts for. A new watch immediately receives the signals already found."/>
        {(not loaded) and <p className="text-sm text-slate-500">Loading…</p>}
        <div className="space-y-3">
            {[<Card key={t.key}>
                <div className="flex items-start gap-4">
                    <div className="flex-1">
                        <h2 className="font-semibold">{t.name}</h2>
                        <p className="mt-1 text-sm text-slate-600">{t.description}</p>
                        {t.expected_opening and <p className="mt-2 text-xs text-slate-500">{"Expected next opening: " + t.expected_opening + " (" + t.opening_note + ")"}</p>}
                        <p className="mt-1 text-xs text-slate-400">{str(t.signals) + " signals found so far"}</p>
                    </div>
                    <button
                        data-testid={"watch-" + t.key}
                        disabled={busy == t.key}
                        onClick={lambda { toggle(t.key, not t.watched); }}
                        className={("rounded-lg px-4 py-2 text-sm font-medium " + ("border border-slate-300 bg-white text-slate-700 hover:bg-slate-50" if t.watched else "bg-teal-600 text-white hover:bg-teal-700"))}
                    >
                        {"Watching ✓" if t.watched else "Watch"}
                    </button>
                </div>
            </Card> for t in topics]}
        </div>
        <p className="mt-6 text-sm text-slate-600">Next: <Link to="/" className="text-teal-700 underline">go to Alerts</Link> and check sources now.</p>
    </div>
}
