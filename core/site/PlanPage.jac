import from "react" { useEffect }
import from "@jac/runtime" { Link }
import from core.api { WatchesView, PersonView, watches, save_person }
import from core.site.live { on_live }
import from core.site.plain { Field }
import from core.site.toast { notify }

"""My plan: the person's situation, on its own page so it is quick to update. Every
check reads it, and alerts explain what a document means for this plan."""
def PersonForm(person: PersonView, on_saved: any) -> JsxElement {
    has name: str = person.name,
        profile: str = person.profile,
        plan: str = person.plan,
        deadline: str = person.plan_deadline,
        saving: bool = False;

    async def submit {
        saving = True;
        try {
            ok = await save_person(name, profile, plan, deadline);
        } except Exception {
            ok = False;
        }
        saving = False;
        if ok {
            notify("Your plan was updated.");
            on_saved.call(None);
        } else {
            notify("We couldn't save your plan. Check that the server is running and try again.", "bad");
        }
    }

    <section className="card person-form" aria-labelledby="pf-title">
        <h2 id="pf-title">About you</h2>
        <p className="muted">We read every document with your situation in mind, so alerts explain what it means for you.</p>
        <div className="form-grid">
            <Field label="Your name" hint="">
                <input value={name} onChange={lambda (e: ChangeEvent) { name = e.target.value; }}/>
            </Field>
            <Field label="Your plan's deadline" hint="When you need everything in place, for all the things you track.">
                <input type="date" value={deadline} onChange={lambda (e: ChangeEvent) { deadline = e.target.value; }}/>
            </Field>
            <Field label="A little about you" hint="e.g. student in Lima, teacher in Cusco, caring for a grandparent.">
                <textarea rows={2} value={profile} onChange={lambda (e: ChangeEvent) { profile = e.target.value; }}></textarea>
            </Field>
            <Field label="Your plan" hint="What you're trying to achieve and what it depends on.">
                <textarea rows={5} value={plan} onChange={lambda (e: ChangeEvent) { plan = e.target.value; }}></textarea>
            </Field>
        </div>
        <div className="actions">
            <button className="btn btn-primary" onClick={submit} disabled={saving}>{"Saving…" if saving else "Save"}</button>
        </div>
    </section>
}

def:pub PlanPage -> JsxElement {
    has view: WatchesView | None = None,
        loads: int = 0,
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
                    if evt.kind == "watches" {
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

    <div className="page plan">
        <div className="page-intro">
            <h1>My plan</h1>
            <p className="lead">
                What you're trying to achieve and by when. Every check reads it, so alerts and next steps fit your
                situation. Update it whenever your situation changes.
            </p>
        </div>

        {if error {
            <div className="notice notice-error" role="alert">{error}</div>
        }}

        {if view {
            <PersonForm key={"pf-" + str(loads > 0)} person={view.person} on_saved={reload}/>
        } elif not error {
            <p className="loading">Loading…</p>
        }}

        <p className="muted">
            Next: <Link to="/watches">choose what to track for this plan →</Link>
        </p>
    </div>
}
