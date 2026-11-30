import from core.api { AlertView, StepView, set_step_done }

glob KIND_LABEL: dict[str, str] = {
         "legal": "Legal avenue",
         "advocacy": "Advocacy",
         "backup_funding": "Backup funding",
         "plan": "Plan B"
     };

def:pub soles(x: float) -> str {
    if x >= 1000000 {
        return "S/ " + str(round(x / 1000000, 1)) + "M";
    }
    return "S/ " + str(int(x));
}

def host_of(url: str) -> str {
    parts = url.split("/");
    return parts[2] if len(parts) > 2 else url;
}

def StepRow(step: StepView, on_toggle: any) -> JsxElement {
    has done: bool = step.done;

    async def toggle {
        done = not done;
        await set_step_done(step.id, done);
        if on_toggle {
            on_toggle.call(None);
        }
    }

    <li className={"step-row" + (" is-done" if done else "")}>
        <button className="step-check" onClick={toggle} aria-pressed={done} aria-label="Mark step done">
            {"✓" if done else ""}
        </button>
        <div className="step-body">
            <div className="step-top">
                <span className={"kind-chip k-" + step.kind}>{KIND_LABEL[step.kind] if step.kind in KIND_LABEL else step.kind}</span>
                <span className="step-when">{step.when}</span>
            </div>
            <div className="step-title">{step.title}</div>
            <div className="step-detail">{step.detail}</div>
        </div>
    </li>
}

def:pub AlertCard(alert: AlertView, compact: bool = False, on_change: any = None) -> JsxElement {
    base = max(alert.baseline_amount, 1.0);
    cur_w = str(max(0.0, min(100.0, alert.current_amount / base * 100.0))) + "%";
    <article className={"alert-card sev-" + alert.severity}>
        <header className="alert-head">
            <span className={"sev-pill sev-" + alert.severity}>{alert.severity.upper()}</span>
            <span className="alert-meta">
                as of {alert.as_of}{" · "}{"by llm" if alert.analyzed_by == "llm" else "rules"}{" · "}confidence {str(round(alert.confidence * 100))}%
            </span>
        </header>
        {if alert.topic_title {
            <div className="alert-topic">{alert.topic_title}</div>
        }}
        <h3 className="alert-headline">{alert.headline}</h3>
        {if alert.lead_days > 0 {
            <div className="lead-callout">
                <strong>{str(alert.lead_days)} days</strong> of warning before the key date
            </div>
        }}
        <p className="alert-summary">{alert.summary}</p>
        {if alert.baseline_amount > 0 {
            <div className="budget-bars" aria-label="Budget comparison">
                <div className="bar-row">
                    <span className="bar-label">FY{str(alert.baseline_year)}</span>
                    <span className="bar-track"><span className="bar-fill base" style={{"width": "100%"}}></span></span>
                    <span className="bar-value">{soles(alert.baseline_amount)}</span>
                </div>
                <div className="bar-row">
                    <span className="bar-label">FY{str(alert.current_year)}</span>
                    <span className="bar-track"><span className="bar-fill cur" style={{"width": cur_w}}></span></span>
                    <span className="bar-value">{soles(alert.current_amount)}{" "}<em>({str(alert.change_pct)}%)</em></span>
                </div>
                <div className="bar-note">New-award funding for the program. Replay figures are illustrative.</div>
            </div>
        }}
        {if not compact and alert.evidence {
            <ul className="evidence">
                {for (i, ev) in enumerate(alert.evidence) {
                    <li key={"ev-" + str(i)}>{ev}</li>
                }}
            </ul>
        }}
        {if alert.source_urls {
            <div className="sources">
                <span className="sources-label">Official sources</span>
                {for u in alert.source_urls {
                    <a key={u} href={u} target="_blank" rel="noreferrer">{host_of(u)} ↗</a>
                }}
            </div>
        }}
        {if alert.steps {
            <div className="steps">
                <h4>Actionable next steps</h4>
                <ol className="step-list">
                    {for s in alert.steps {
                        <StepRow key={s.id} step={s} on_toggle={on_change}/>
                    }}
                </ol>
            </div>
        }}
    </article>
}
