import from "react" { useEffect }
import from core.api {
    WatchesView,
    WatchView,
    watches,
    draft_watch_from_text,
    save_watch,
    pause_watch,
    remove_watch
}
import from core.site.live { on_live }
import from core.site.plain { LevelBadge, ago, kind_name, nice_date, Field, ConfirmDialog }
import from core.site.toast { notify }

"""The setup screen: say what to track, review what ClearHorizon drafts from it (by AI, or
by the built-in topic rules), and save it. The person's plan has its own page (PlanPage)."""
glob KINDS: list[str] = ["scholarship", "salary", "pension", "benefit", "program", "regulation"],
     EXAMPLES: list[str] = [
         "I am interested in Beca Generación del Bicentenario 2026",
         "I'm a teacher: alert me if Congress plans to reduce my salary",
         "Pensión 65 for my grandmother"
     ];

def split_list(text: str) -> list[str] {
    return [x.strip() for x in text.split(",") if x.strip()];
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
        show_search: bool = not watch.keywords and not watch.gazette_query,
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
            error = "Give it a name first.";
            return;
        }
        if not split_list(keywords) and not gazette_query.strip() {
            error = "Add at least one word to search for (or an El Peruano search term) under \"Where and what we search\".";
            show_search = True;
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
            error = "Something went wrong and it wasn't saved. Please try again.";
            return;
        }
        on_done.call(None, saved.id, saved.title or title);
    }

    <section className="card watch-form" aria-labelledby="wf-title">
        <h2 id="wf-title">{("Edit: " + watch.title) if watch.id else "Check the details"}</h2>
        {if not watch.id {
            <p className="lead small">
                {(
                    "AI filled this in from what you wrote. "
                    if drafted_by == "llm"
                    else ("We filled this in from what you wrote using our built-in topic list. " if drafted_by == "rules" else "")
                )}
                Look it over, fix anything that's wrong, then save. Nothing is tracked until you save.
            </p>
        }}
        {if notes {
            <div className="notice">{notes}</div>
        }}

        <h3 className="form-section">The basics</h3>
        <div className="form-grid">
            <Field label="Name" hint="How it appears in your alerts.">
                <input value={title} placeholder="e.g. My Beca 18 scholarship" onChange={lambda (e: ChangeEvent) { title = e.target.value; }}/>
            </Field>
            <Field label="What kind of thing is it?" hint="Helps us suggest the right next steps.">
                <select value={kind} onChange={lambda (e: ChangeEvent) { kind = e.target.value; }}>
                    {for k in KINDS {
                        <option key={k} value={k}>{kind_name(k)}</option>
                    }}
                </select>
            </Field>
            <Field label="In your own words" hint="What you're worried about. Used to judge whether a document matters to you.">
                <textarea rows={2} value={description} onChange={lambda (e: ChangeEvent) { description = e.target.value; }}></textarea>
            </Field>
            <Field label="Official name" hint="As the government writes it, e.g. the program, law or budget item.">
                <input value={program} onChange={lambda (e: ChangeEvent) { program = e.target.value; }}/>
            </Field>
            <Field label="Government office in charge" hint="e.g. PRONABEC or MINEDU. Named in your next steps.">
                <input value={agency} onChange={lambda (e: ChangeEvent) { agency = e.target.value; }}/>
            </Field>
            <Field label="Key date" hint="When the program should act, e.g. a call opens or a payment is due. Alerts tell you how many days of warning you have.">
                <input type="date" value={expected_open} onChange={lambda (e: ChangeEvent) { expected_open = e.target.value; }}/>
            </Field>
            <Field label="Budget year" hint="The year whose government budget this depends on.">
                <input value={watch_year} inputMode="numeric" placeholder="e.g. 2026" onChange={lambda (e: ChangeEvent) { watch_year = e.target.value; }}/>
            </Field>
        </div>

        <details
            className="more"
            open={show_search}
            onToggle={lambda (e: any) { show_search = e.target.open; }}
        >
            <summary>Where and what we search <span className="muted">(already filled in for you; change only if you know better)</span></summary>
            <div className="form-grid">
                <Field label="Words to search for" hint="Separate with commas. In Spanish, the way official titles write them.">
                    <input value={keywords} onChange={lambda (e: ChangeEvent) { keywords = e.target.value; }}/>
                </Field>
                <Field label="Search term for El Peruano" hint="One precise term for the official gazette, often an abbreviation.">
                    <input value={gazette_query} onChange={lambda (e: ChangeEvent) { gazette_query = e.target.value; }}/>
                </Field>
                <Field label="Also counts if a document mentions" hint="Broader words, separated by commas. Used to recognise relevant documents, not searched.">
                    <input value={also_match} onChange={lambda (e: ChangeEvent) { also_match = e.target.value; }}/>
                </Field>
                <Field label="Government websites to read (gob.pe)" hint="Separate with commas, or tap a name below to add it.">
                    <input value={institutions} onChange={lambda (e: ChangeEvent) { institutions = e.target.value; }}/>
                </Field>
            </div>
            <div className="pick-chips">
                {for line in slugs {
                    <button
                        key={line}
                        className={"pick-chip" + (" is-on" if line.split(":")[0] in split_list(institutions) else "")}
                        title={line}
                        onClick={lambda { add_slug(line.split(":")[0]); }}
                    >
                        {("✓ " if line.split(":")[0] in split_list(institutions) else "+ ") + line.split(":")[0]}
                    </button>
                }}
            </div>
            <div className="form-grid">
                <Field label="Government sector" hint="As El Peruano names the issuer, e.g. educacion, salud. Budget rules from this sector count.">
                    <input value={sector} onChange={lambda (e: ChangeEvent) { sector = e.target.value; }}/>
                </Field>
                <Field label="Extra warning words" hint="Raise an alert when these appear next to your topic. Common ones (suspende, deroga, recorte, sin financiamiento…) are already included.">
                    <input value={threat_terms} onChange={lambda (e: ChangeEvent) { threat_terms = e.target.value; }}/>
                </Field>
                <Field label="Budget item" hint="The specific budget line that pays for it, if you know it.">
                    <input value={budget_line} onChange={lambda (e: ChangeEvent) { budget_line = e.target.value; }}/>
                </Field>
            </div>
        </details>

        {if error {
            <div className="notice notice-error" role="alert">{error}</div>
        }}
        <div className="actions">
            <button className="btn btn-quiet" onClick={lambda { on_done.call(None, ""); }} disabled={saving}>Cancel</button>
            <button className="btn btn-primary" onClick={submit} disabled={saving}>
                {"Saving…" if saving else ("Save changes" if watch.id else "Save and start tracking")}
            </button>
        </div>
    </section>
}

def WatchCard(w: WatchView, on_edit: any, on_change: any) -> JsxElement {
    has busy: bool = False,
        confirming: bool = False;

    async def toggle {
        busy = True;
        resume = not w.active;
        try {
            ok = await pause_watch(w.id, resume);
        } except Exception {
            ok = False;
        }
        busy = False;
        if ok {
            notify(("\"" + w.title + "\" is being checked again.") if resume else ("\"" + w.title + "\" is paused. We won't check it until you resume it."));
        } else {
            notify("We couldn't " + ("resume" if resume else "pause") + " \"" + w.title + "\". Please try again.", "bad");
        }
        on_change.call(None);
    }

    async def remove {
        busy = True;
        try {
            n = await remove_watch(w.id);
        } except Exception {
            n = 0;
        }
        busy = False;
        confirming = False;
        if n > 0 {
            notify("\"" + w.title + "\" was removed.");
        } elif n < 0 {
            notify("A check is running right now. Try again when it finishes.", "bad");
        } else {
            notify("We couldn't remove \"" + w.title + "\". Please try again.", "bad");
        }
        on_change.call(None);
    }

    reads = ["El Peruano" + (" (searching \"" + w.gazette_query + "\")" if w.gazette_query else "")] + ["gob.pe/" + i for i in w.institutions] + ["Congress bills"];
    <article className={"card tracked-card" + ("" if w.active else " is-paused")}>
        <header className="tracked-head">
            <LevelBadge status={w.status}/>
            <span className="tag">{kind_name(w.kind)}</span>
            {if w.origin == "seed" {
                <span className="tag tag-example" title="Used by the 2026 example. It can be paused but not deleted.">Example</span>
            }}
            {if not w.active {
                <span className="tag tag-paused">Paused</span>
            }}
        </header>
        <h3 className="tracked-name">{w.title}</h3>
        {if w.description {
            <p className="tracked-quote">“{w.description}”</p>
        }}
        <dl className="facts">
            <div>
                <dt>Office in charge</dt>
                <dd>{w.agency or "Not set"}</dd>
            </div>
            <div>
                <dt>Key date</dt>
                <dd>{(nice_date(w.expected_open) if w.expected_open else "Not set") + (" · budget year " + str(w.watch_year) if w.watch_year else "")}</dd>
            </div>
            <div className="wide">
                <dt>We search for</dt>
                <dd>
                    <span className="word-list">
                        {for k in w.keywords {
                            <span key={"k-" + k} className="word">{k}</span>
                        }}
                    </span>
                </dd>
            </div>
            <div className="wide">
                <dt>We read</dt>
                <dd>{", ".join(reads)}</dd>
            </div>
            <div className="wide">
                <dt>So far</dt>
                <dd>
                    {str(w.live_documents) + " document(s) found · " + str(w.alerts) + " alert(s) · last checked " + ago(w.last_scanned)}
                    {"" if w.active else " · not being checked while paused"}
                </dd>
            </div>
        </dl>
        <div className="actions start">
            <button className="btn btn-quiet" onClick={lambda { on_edit.call(None, w); }} disabled={busy}>Edit</button>
            <button className="btn btn-quiet" onClick={toggle} disabled={busy}>{"Pause tracking" if w.active else "Resume tracking"}</button>
            {if w.origin != "seed" {
                <button className="btn btn-quiet btn-danger" onClick={lambda { confirming = True; }} disabled={busy}>Delete</button>
            }}
        </div>
        {if confirming {
            <ConfirmDialog
                title={"Stop tracking \"" + w.title + "\"?"}
                message="Its documents and alerts will be deleted too. This can't be undone."
                confirm_label="Yes, delete it"
                on_confirm={remove}
                on_cancel={lambda { confirming = False; }}
                busy={busy}
            />
        }}
    </article>
}

def:pub WatchesPage -> JsxElement {
    has view: WatchesView | None = None,
        loads: int = 0,
        request: str = "",
        use_llm: bool = True,
        drafting: bool = False,
        creating: bool = False,
        editing: WatchView | None = None,
        edit_key: int = 0,
        edit_author: str = "",
        edit_notes: str = "",
        error: str = "";

    async def reload {
        try {
            view = await watches(int(Date.now()));
            loads = loads + 1;
        } except Exception {
            error = "We can't reach the ClearHorizon server right now. Check that it's running, then reload the page.";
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
        res = await draft_watch_from_text(request, use_llm);
        drafting = False;
        if not res.watch.title and not res.watch.keywords {
            error = res.notes or "We couldn't work out what to track from that. Try naming the program or law, or fill it in yourself.";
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
    }

    def open_new {
        creating = True;
        editing = None;
        request = "";
        error = "";
    }

    def close_dialog {
        if drafting {
            return;
        }
        creating = False;
        editing = None;
        error = "";
    }

    async def done(saved_id: str, name: str = "") {
        was_new = editing is not None and not editing.id;
        editing = None;
        creating = False;
        if saved_id {
            notify(
                ("New tracking created: \"" + name + "\". It's included in the next check.")
                if was_new
                else ("Your changes to \"" + name + "\" were saved.")
            );
            request = "";
        }
        await reload();
    }

    slugs: list[str] = view.institutions if view else [];
    items = view.watches if view else [];
    <div className="page tracking">
        <div className="page-intro">
            <h1>What I'm tracking</h1>
            <p className="lead">
                Tell us what you depend on. We find where the government publishes news about it, keep checking, and
                alert you if something could put it at risk.
            </p>
        </div>

        {if view and not items {
            <section className="card empty-state tracking-empty">
                <div className="empty-icon" aria-hidden="true">＋</div>
                <div>
                    <h2>You're not tracking anything yet</h2>
                    <p className="muted">Add a scholarship, a salary, a pension or a program you depend on. It takes a minute.</p>
                </div>
                <button className="btn btn-primary" onClick={open_new}>Track something new</button>
            </section>
        } elif view {
            <div className="section-head">
                <h2>{"You're tracking " + str(len(items)) + (" thing" if len(items) == 1 else " things")}</h2>
                <button className="btn btn-primary" onClick={open_new}>＋ Track something new</button>
            </div>
            <div className="tracked-grid">
                {for w in items {
                    <WatchCard key={w.id} w={w} on_edit={edit} on_change={reload}/>
                }}
            </div>
        } elif error {
            <div className="notice notice-error" role="alert">{error}</div>
        } else {
            <p className="loading">Loading…</p>
        }}

        {if creating or editing {
            <div
                className="modal-backdrop"
                onClick={lambda (e: any) { if e.target == e.currentTarget { close_dialog(); } }}
                onKeyDown={lambda (e: any) { if e.key == "Escape" { close_dialog(); } }}
            >
                <div className="modal" role="dialog" aria-modal="true" aria-label={("Edit " + editing.title) if editing and editing.id else "Track something new"}>
                    <button className="modal-close" aria-label="Close" onClick={close_dialog} disabled={drafting}>×</button>
                    {if editing {
                        <WatchForm
                            key={"wf-" + str(edit_key)}
                            watch={editing}
                            drafted_by={edit_author}
                            notes={edit_notes}
                            slugs={slugs}
                            on_done={done}
                        />
                    } else {
                        <section className="card ask-card" aria-labelledby="ask-title">
                            <h2 id="ask-title"><label htmlFor="ask">What do you want to keep an eye on?</label></h2>
                            <p className="muted">Write it the way you'd say it. Name the program, law or benefit if you know it.</p>
                            <textarea
                                id="ask"
                                className="ask"
                                rows={3}
                                autoFocus={True}
                                placeholder="e.g. My daughter is applying for Beca 18 next year"
                                value={request}
                                onChange={lambda (e: ChangeEvent) { request = e.target.value; }}
                            ></textarea>
                            <div className="suggestions">
                                <span className="muted">Or try:</span>
                                {for ex in EXAMPLES {
                                    <button key={ex} className="suggestion" onClick={lambda { request = ex; }}>{ex}</button>
                                }}
                            </div>
                            <label className="option">
                                <input type="checkbox" checked={use_llm} onChange={lambda (e: ChangeEvent) { use_llm = e.target.checked; }}/>
                                <span>
                                    <strong>Let AI set it up</strong>
                                    <span className="option-hint">
                                        {(
                                            "Best for unusual topics. Without it we use our built-in list of common topics (scholarships, teachers, pensions, health…)."
                                            if view and view.llm
                                            else "AI isn't set up on this server, so we'll use our built-in list of common topics (scholarships, teachers, pensions, health…)."
                                        )}
                                    </span>
                                </span>
                            </label>
                            <div className="actions">
                                <button className="btn btn-quiet" onClick={by_hand} disabled={drafting}>I'll fill it in myself</button>
                                <button className="btn btn-primary" onClick={draft} disabled={drafting or not request.strip()}>
                                    {"Setting it up…" if drafting else "Set it up for me"}
                                </button>
                            </div>
                            <p className="muted small">You'll see and can change all the details before anything is saved.</p>
                            {if error {
                                <div className="notice notice-error" role="alert">{error}</div>
                            }}
                        </section>
                    }}
                </div>
            </div>
        }}

        <details className="card how-decide">
            <summary>How does ClearHorizon decide what's a threat?</summary>
            <ul>
                <li><strong>Setting up what you track:</strong> AI reads what you wrote, or we match it against a built-in list of common topics. Either way, you check it before it's saved.</li>
                <li><strong>Collecting documents:</strong> plain, predictable code reads the official sources every few hours and skips anything already seen.</li>
                <li><strong>Raising alerts:</strong> fixed rules look at budget figures and warning words (suspende, deroga, recorte, sin financiamiento…). When AI is on, it double-checks those matches to avoid false alarms and explains what they mean for you. AI can never lower a budget-cut alert.</li>
                <li><strong>Next steps:</strong> a checked template for Peru (a public information request under Ley 27806, the right Congress committee, the Ombudsman's office), or steps tailored by AI.</li>
            </ul>
        </details>
    </div>
}
