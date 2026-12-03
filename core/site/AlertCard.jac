import from core.api { AlertView, StepView, set_step_done }
import from core.site.toast { notify }
import from core.site.plain { LevelBadge, level_meaning, step_kind_name, nice_date, plain_text }

def:pub soles(x: float) -> str {
    if x >= 1000000 {
        return "S/ " + str(round(x / 1000000, 1)) + " million";
    }
    return "S/ " + str(int(x));
}

def host_of(url: str) -> str {
    parts = url.split("/");
    return (parts[2] if len(parts) > 2 else url).replace("www.", "");
}

def sureness(c: float) -> str {
    if c >= 0.8 {
        return "very likely";
    }
    if c >= 0.5 {
        return "likely";
    }
    return "possible";
}

def StepRow(step: StepView, on_toggle: any) -> JsxElement {
    has done: bool = step.done;

    async def toggle {
        done = not done;
        try {
            ok = await set_step_done(step.id, done);
        } except Exception {
            ok = False;
        }
        if not ok {
            done = not done;
            notify("We couldn't update that step. Please try again.", "bad");
            return;
        }
        if on_toggle {
            on_toggle.call(None);
        }
    }

    <li className={"todo" + (" is-done" if done else "")}>
        <button
            className="todo-box"
            onClick={toggle}
            aria-pressed={done}
            aria-label={("Mark as not done: " if done else "Mark as done: ") + step.title}
            title={"Done - click to undo" if done else "Mark as done"}
        >
            {"✓" if done else ""}
        </button>
        <div className="todo-body">
            <div className="todo-title">{step.title}</div>
            <div className="todo-detail">{step.detail}</div>
            <div className="todo-meta">
                <span className="todo-kind">{step_kind_name(step.kind)}</span>
                {if step.when {
                    <span>{" · "}{step.when}</span>
                }}
            </div>
        </div>
    </li>
}

def:pub AlertCard(alert: AlertView, compact: bool = False, on_change: any = None) -> JsxElement {
    base = max(alert.baseline_amount, 1.0);
    cur_w = str(max(0.0, min(100.0, alert.current_amount / base * 100.0))) + "%";
    left = len([s for s in alert.steps if not s.done]);
    <article className={"alert alert-" + alert.severity}>
        <header className="alert-top">
            <LevelBadge status={alert.severity} big={True}/>
            {if alert.topic_title {
                <span className="alert-about">about <strong>{alert.topic_title}</strong></span>
            }}
        </header>
        <h3 className="alert-headline">{alert.headline}</h3>
        <p className="alert-level-note">{level_meaning(alert.severity)}</p>

        {if alert.lead_days > 0 {
            <div className="heads-up-time">
                <span className="big-number">{str(alert.lead_days)}</span>
                <span>days of warning before your key date - time to act before it's too late.</span>
            </div>
        }}

        <section className="alert-part">
            <h4>What this means for you</h4>
            <p>{plain_text(alert.summary)}</p>
            {if alert.baseline_amount > 0 {
                <div className="money" aria-label="Budget comparison">
                    <div className="money-row">
                        <span className="money-year">{str(alert.baseline_year)} budget</span>
                        <span className="money-track"><span className="money-fill before" style={{"width": "100%"}}></span></span>
                        <span className="money-value">{soles(alert.baseline_amount)}</span>
                    </div>
                    <div className="money-row">
                        <span className="money-year">{str(alert.current_year)} budget</span>
                        <span className="money-track"><span className="money-fill after" style={{"width": cur_w}}></span></span>
                        <span className="money-value">
                            {soles(alert.current_amount)}{" "}
                            <em className={"change" + (" down" if alert.change_pct < 0 else "")}>
                                {("" if alert.change_pct < 0 else "+") + str(alert.change_pct) + "%"}
                            </em>
                        </span>
                    </div>
                    <p className="money-note">Money set aside for new awards in the program. Figures in the example are illustrative.</p>
                </div>
            }}
        </section>

        {if alert.steps {
            <section className="alert-part">
                <h4>
                    What you can do
                    <span className="part-count">{(str(left) + " of " + str(len(alert.steps)) + " left") if left else "All done"}</span>
                </h4>
                <ol className="todo-list">
                    {for s in alert.steps {
                        <StepRow key={s.id} step={s} on_toggle={on_change}/>
                    }}
                </ol>
            </section>
        }}

        {if alert.source_urls {
            <section className="alert-part">
                <h4>Read the official documents</h4>
                <div className="doc-links">
                    {for u in alert.source_urls {
                        <a key={u} href={u} target="_blank" rel="noreferrer" className="doc-link">
                            {host_of(u)}{" "}<span aria-hidden="true">↗</span>
                            <span className="sr-only">(opens in a new tab)</span>
                        </a>
                    }}
                </div>
            </section>
        }}

        {if not compact and alert.evidence {
            <details className="why">
                <summary>Why we raised this alert</summary>
                <ul>
                    {for (i, ev) in enumerate(alert.evidence) {
                        <li key={"ev-" + str(i)}>{plain_text(ev)}</li>
                    }}
                </ul>
            </details>
        }}

        <footer className="alert-foot">
            {"Found in a check of " + nice_date(alert.as_of)}
            {" · "}
            {"Read and explained by AI" if alert.analyzed_by == "llm" else "Found by built-in rules"}
            {" · "}
            <span title={"Confidence " + str(round(alert.confidence * 100)) + "%"}>{"Threat is " + sureness(alert.confidence)}</span>
        </footer>
    </article>
}
