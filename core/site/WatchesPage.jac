import from "react" { useEffect }
import from "@jac/runtime" { Link }
import from core.api {
    WatchesView,
    WatchView,
    PersonView,
    watches,
    draft_watch_from_text,
    save_watch,
    pause_watch,
    remove_watch,
    save_person
}
import from core.site.live { on_live }

"""The setup screen: say what to watch, review the profile ClearHorizon drafts from it
(by llm, or by the offline concept rules), save it, and keep the person's plan current."""
glob KINDS: list[str] = ["scholarship", "salary", "pension", "benefit", "program", "regulation"],
     EXAMPLES: list[str] = [
         "I am interested in Beca Generación del Bicentenario 2026",
         "I'm a teacher: alert me if Congress plans to reduce my salary",
         "Pensión 65 for my grandmother"
     ];

def split_list(text: str) -> list[str] {
    return [x.strip() for x in text.split(",") if x.strip()];
}

def ago(ts: float) -> str {
    if ts <= 0 {
        return "never";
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

def Field(label: str, hint: str, children: any) -> JsxElement {
    <label className="field">
        <span className="field-label">{label}</span>
        {children}
        {if hint {
            <span className="field-hint">{hint}</span>
        }}
    </label>
}

"""The full watch profile, editable. `watch.id` empty = a new watch."""
def WatchForm(watch: WatchView, drafted_by: str, notes: str, slugs: list[str], on_done: any) -> JsxElement {
    has title: str = watch.title,
        kind: str = watch.kind or "program",
        description: str = watch.description,
        program: str = watch.program,
        agency: str = watch.agency,
        institutions: str = ", ".join(watch.institutions),
        sector: str = watch.sector,
        keywords: str = ", ".join(watch.keywords),
        also_match: str = ", ".join(watch.also_match),
        gazette_query: str = watch.gazette_query,
        threat_terms: str = ", ".join(watch.threat_terms),
        budget_line: str = watch.budget_line,
        watch_year: str = str(watch.watch_year or ""),
        expected_open: str = watch.expected_open,
        saving: bool = False,
        error: str = "";

    def add_slug(slug: str) {
        have = split_list(institutions);
        if slug not in have {
            institutions = ", ".join(have + [slug]);
        }
    }

    async def submit {
        if not title.strip() {
            error = "Give the watch a title.";
            return;
        }
        if not split_list(keywords) and not gazette_query.strip() {
            error = "Add at least one keyword or a gazette query: that is what the sources are searched for.";
            return;
        }
        saving = True;
        error = "";
        year = int(watch_year) if watch_year.strip() else 0;
        saved = await save_watch(
            watch.id,
            title,
            kind,
            description,
            program,
            agency,
            split_list(institutions),
            sector,
            split_list(keywords),
            split_list(also_match),
            gazette_query,
            split_list(threat_terms),
            budget_line,
            year,
            expected_open,
            drafted_by or "form"
        );
        saving = False;
        if not saved.id {
            error = "The server could not save the watch.";
            return;
        }
        on_done.call(None, saved.id);
    }

    <section className="panel watch-form">
        <div className="panel-head">
            <h2>{"Edit watch" if watch.id else "Review the new watch"}</h2>
            {if drafted_by and not watch.id {
                <span className={"by-chip by-" + drafted_by}>{"drafted by llm" if drafted_by == "llm" else ("drafted by rules" if drafted_by == "rules" else "by hand")}</span>
            }}
        </div>
        {if notes {
            <p className="form-note">{notes}</p>
        }}
        <div className="form-grid">
            <Field label="Title" hint="">
                <input value={title} onChange={lambda (e: ChangeEvent) { title = e.target.value; }}/>
            </Field>
            <Field label="Kind" hint="Shapes the offline next steps.">
                <select value={kind} onChange={lambda (e: ChangeEvent) { kind = e.target.value; }}>
                    {for k in KINDS {
                        <option key={k} value={k}>{k}</option>
                    }}
                </select>
            </Field>
            <Field label="What you asked to watch" hint="Given to the model as your concern.">
                <textarea rows={2} value={description} onChange={lambda (e: ChangeEvent) { description = e.target.value; }}></textarea>
            </Field>
            <Field label="Program, law or budget line" hint="Official name, as the government writes it.">
                <input value={program} onChange={lambda (e: ChangeEvent) { program = e.target.value; }}/>
            </Field>
            <Field label="Responsible agency" hint="Named in the next steps (information requests, complaints).">
                <input value={agency} onChange={lambda (e: ChangeEvent) { agency = e.target.value; }}/>
            </Field>
            <Field label="Key date" hint="When this program should act: a call opens, a payment is due, a law takes effect (YYYY-MM-DD). Alerts count the days of warning to it.">
                <input value={expected_open} placeholder="2027-04-30" onChange={lambda (e: ChangeEvent) { expected_open = e.target.value; }}/>
            </Field>
            <Field label="Fiscal year" hint="The budget year your plan depends on.">
                <input value={watch_year} inputMode="numeric" onChange={lambda (e: ChangeEvent) { watch_year = e.target.value; }}/>
            </Field>
        </div>

        <h3 className="form-section">Where and what to search</h3>
        <div className="form-grid">
            <Field label="Keywords (searched)" hint="Comma-separated, in Spanish, as official titles write them. Each one is searched in Congreso and gob.pe.">
                <input value={keywords} onChange={lambda (e: ChangeEvent) { keywords = e.target.value; }}/>
            </Field>
            <Field label="El Peruano query" hint="One precise term for the gazette's full-text search, usually an acronym.">
                <input value={gazette_query} onChange={lambda (e: ChangeEvent) { gazette_query = e.target.value; }}/>
            </Field>
            <Field label="Also relevant if it mentions" hint="Broader words that make a publication count, without being searched.">
                <input value={also_match} onChange={lambda (e: ChangeEvent) { also_match = e.target.value; }}/>
            </Field>
            <Field label="gob.pe institutions" hint="Their legal norms pages are read. Click to add:">
                <input value={institutions} onChange={lambda (e: ChangeEvent) { institutions = e.target.value; }}/>
            </Field>
        </div>
        <div className="slug-chips">
            {for line in slugs {
                <button
                    key={line}
                    className={"chip small" + (" is-on" if line.split(":")[0] in split_list(institutions) else "")}
                    title={line}
                    onClick={lambda { add_slug(line.split(":")[0]); }}
                >
                    {line.split(":")[0]}
                </button>
            }}
        </div>
        <div className="form-grid">
            <Field label="Sector (El Peruano issuer)" hint="e.g. educacion, salud, trabajo y promocion del empleo. Budget norms from this sector count.">
                <input value={sector} onChange={lambda (e: ChangeEvent) { sector = e.target.value; }}/>
            </Field>
            <Field label="Threat phrases" hint="Extra phrases that raise a WARNING when a publication about the topic contains them (the built-in list covers suspende, deroga, recorte, sin financiamiento...).">
                <input value={threat_terms} onChange={lambda (e: ChangeEvent) { threat_terms = e.target.value; }}/>
            </Field>
            <Field label="Budget line" hint="The line whose funding matters, if any.">
                <input value={budget_line} onChange={lambda (e: ChangeEvent) { budget_line = e.target.value; }}/>
            </Field>
        </div>
        {if error {
            <div className="error-line">{error}</div>
        }}
        <div className="form-actions">
            <button className="btn ghost" onClick={lambda { on_done.call(None, ""); }} disabled={saving}>Cancel</button>
            <button className="btn primary" onClick={submit} disabled={saving}>{"Saving…" if saving else ("Save changes" if watch.id else "Save and start watching")}</button>
        </div>
    </section>
}

def PersonForm(person: PersonView, on_saved: any) -> JsxElement {
    has name: str = person.name,
        profile: str = person.profile,
        plan: str = person.plan,
        deadline: str = person.plan_deadline,
        saved: bool = False;

    async def submit {
        await save_person(name, profile, plan, deadline);
        saved = True;
        on_saved.call(None);
    }

    <section className="panel person-form">
        <div className="panel-head">
            <h2>My plan</h2>
            {if saved {
                <span className="muted">saved</span>
            }}
        </div>
        <p className="muted small-text">Every alert is judged against this plan.</p>
        <Field label="Name" hint="">
            <input value={name} onChange={lambda (e: ChangeEvent) { name = e.target.value; saved = False; }}/>
        </Field>
        <Field label="About you" hint="">
            <textarea rows={2} value={profile} onChange={lambda (e: ChangeEvent) { profile = e.target.value; saved = False; }}></textarea>
        </Field>
        <Field label="Your plan" hint="What you are trying to achieve and what it depends on.">
            <textarea rows={4} value={plan} onChange={lambda (e: ChangeEvent) { plan = e.target.value; saved = False; }}></textarea>
        </Field>
        <Field label="Plan deadline" hint="When you personally need it, for all your watches (YYYY-MM-DD).">
            <input value={deadline} onChange={lambda (e: ChangeEvent) { deadline = e.target.value; saved = False; }}/>
        </Field>
        <div className="form-actions">
            <button className="btn primary" onClick={submit}>Save plan</button>
        </div>
    </section>
}

def WatchCard(w: WatchView, on_edit: any, on_change: any) -> JsxElement {
    has busy: bool = False;

    async def toggle {
        busy = True;
        await pause_watch(w.id, not w.active);
        busy = False;
        on_change.call(None);
    }

    async def remove {
        if not window.confirm("Delete \"" + w.title + "\" with its documents and alerts?") {
            return;
        }
        busy = True;
        await remove_watch(w.id);
        busy = False;
        on_change.call(None);
    }

    reads = ["El Peruano" + (" (" + w.gazette_query + ")" if w.gazette_query else "")] + ["gob.pe/" + i for i in w.institutions] + ["Congreso"];
    <article className={"panel watch-card" + ("" if w.active else " is-paused")}>
        <header className="watch-head">
            <span className={"status-chip st-" + (w.status or "unscanned")}>{(w.status or "unscanned").upper()}</span>
            <span className="kind-tag">{w.kind}</span>
            {if w.origin == "seed" {
                <span className="kind-tag demo">demo · replay set</span>
            }}
            {if not w.active {
                <span className="kind-tag paused">paused</span>
            }}
        </header>
        <h3 className="watch-title">{w.title}</h3>
        {if w.description {
            <p className="watch-desc">“{w.description}”</p>
        }}
        <dl className="kv">
            <dt>Agency</dt>
            <dd>{w.agency or "—"}</dd>
            <dt>Searches for</dt>
            <dd>
                <span className="tag-row">
                    {for k in w.keywords {
                        <span key={"k-" + k} className="tag">{k}</span>
                    }}
                </span>
            </dd>
            <dt>Reads</dt>
            <dd>{", ".join(reads)}</dd>
            <dt>Key date</dt>
            <dd>{(w.expected_open or "not set") + " · FY" + str(w.watch_year)}</dd>
            <dt>Activity</dt>
            <dd>{str(w.live_documents) + " live document(s) · " + str(w.alerts) + " alert(s) · scanned " + ago(w.last_scanned)}</dd>
        </dl>
        <div className="form-actions">
            <button className="btn ghost" onClick={lambda { on_edit.call(None, w); }} disabled={busy}>Edit</button>
            <button className="btn ghost" onClick={toggle} disabled={busy}>{"Pause" if w.active else "Resume"}</button>
            {if w.origin != "seed" {
                <button className="btn ghost danger" onClick={remove} disabled={busy}>Delete</button>
            }}
        </div>
    </article>
}

def:pub WatchesPage -> JsxElement {
    has view: WatchesView | None = None,
        loads: int = 0,
        request: str = "",
        use_llm: bool = True,
        drafting: bool = False,
        editing: WatchView | None = None,
        edit_key: int = 0,
        edit_author: str = "",
        edit_notes: str = "",
        flash: str = "",
        error: str = "";

    async def reload {
        try {
            view = await watches(int(Date.now()));
            loads = loads + 1;
        } except Exception {
            error = "Cannot reach the ClearHorizon server.";
        }
    }

    useEffect(
        lambda {
            off = on_live(
                lambda (evt: any) {
                    if evt.kind == "watches" or evt.kind == "scan_done" or evt.kind == "reset" {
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

    async def draft {
        if not request.strip() or drafting {
            return;
        }
        drafting = True;
        error = "";
        flash = "";
        res = await draft_watch_from_text(request, use_llm);
        drafting = False;
        if not res.watch.title and not res.watch.keywords {
            error = res.notes or "Could not draft a watch from that.";
            return;
        }
        editing = res.watch;
        edit_author = res.drafted_by;
        edit_notes = res.notes;
        edit_key = edit_key + 1;
    }

    def by_hand {
        editing = WatchView(description=request, kind="program");
        edit_author = "form";
        edit_notes = "";
        edit_key = edit_key + 1;
    }

    def edit(w: WatchView) {
        editing = w;
        edit_author = "";
        edit_notes = "";
        edit_key = edit_key + 1;
        flash = "";
    }

    async def done(saved_id: str) {
        was_new = editing is not None and not editing.id;
        editing = None;
        if saved_id {
            flash = "Watch saved. Run a live scan from the Monitor page to fetch its sources now; the autonomous monitor also picks it up every six hours." if was_new else "Watch updated.";
            request = "";
        }
        await reload();
    }

    slugs: list[str] = view.institutions if view else [];
    <div className="watches-page">
        <div className="page-head">
            <h1>Your watches</h1>
            <p className="muted">Say what you depend on. ClearHorizon works out where it is published (El Peruano, gob.pe, Congreso), watches it, and alerts you when something threatens your plan.</p>
        </div>
        <div className="watches-grid">
            <div className="watches-col">
                <section className="panel new-watch">
                    <div className="panel-head">
                        <h2>New watch</h2>
                    </div>
                    <textarea
                        className="ask"
                        rows={2}
                        placeholder="e.g. Beca Generación del Bicentenario 2027, or: will Congress cut teachers' salaries?"
                        value={request}
                        onChange={lambda (e: ChangeEvent) { request = e.target.value; }}
                    ></textarea>
                    <div className="chips">
                        {for ex in EXAMPLES {
                            <button key={ex} className="chip small" onClick={lambda { request = ex; }}>{ex}</button>
                        }}
                    </div>
                    <div className="control-row">
                        <label className="toggle">
                            <input type="checkbox" checked={use_llm} onChange={lambda (e: ChangeEvent) { use_llm = e.target.checked; }}/>
                            <span>draft by llm {"(" + view.model + ")" if view and view.llm else "(no key: keyword rules)"}</span>
                        </label>
                        <span className="spacer"></span>
                        <button className="btn ghost" onClick={by_hand}>Fill in by hand</button>
                        <button className="btn primary" onClick={draft} disabled={drafting or not request.strip()}>{"Drafting…" if drafting else "Draft the watch"}</button>
                    </div>
                    {if error {
                        <div className="error-line">{error}</div>
                    }}
                    {if flash {
                        <div className="flash-line">{flash}{" "}<Link to="/">Go to Monitor →</Link></div>
                    }}
                </section>

                {if editing {
                    <WatchForm
                        key={"wf-" + str(edit_key)}
                        watch={editing}
                        drafted_by={edit_author}
                        notes={edit_notes}
                        slugs={slugs}
                        on_done={done}
                    />
                }}

                {if view {
                    for w in view.watches {
                        <WatchCard key={w.id} w={w} on_edit={edit} on_change={reload}/>
                    }
                }}
            </div>
            <aside className="side">
                {if view {
                    <PersonForm key={"pf-" + str(loads > 0)} person={view.person} on_saved={reload}/>
                }}
                <section className="panel how">
                    <h2>What needs a model</h2>
                    <ul className="how-list">
                        <li><strong>Drafting a watch</strong> from free text: by llm, or offline by a small catalog of concepts (scholarship, teachers, salaries, pensions, health…). Either way you review it.</li>
                        <li><strong>Fetching</strong>, de-duplication and the six-hour schedule: plain code.</li>
                        <li><strong>Alerts</strong>: budget figures and threat phrases (suspende, deroga, recorte, sin financiamiento…) are rules; the model, when on, confirms or dismisses them and explains the impact on your plan.</li>
                        <li><strong>Next steps</strong>: a vetted Peru template (Ley 27806 request, the right Congress committee, Defensoría), or written by the model.</li>
                    </ul>
                </section>
            </aside>
        </div>
    </div>
}
