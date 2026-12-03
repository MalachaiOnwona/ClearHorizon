"""Plain-language wording shared by every web screen: what a risk level means, how a
watch type reads, and friendly dates. Presentation only - it reads the values the API
already sends (severity, status, kind) and never changes them."""
glob LEVELS: dict[str, dict[str, str]] = {
         "critical": {
             "label": "Act now",
             "icon": "!",
             "tone": "act",
             "meaning": "Something published puts your plan at real risk, for example the money is gone or the program is cancelled. Start the next steps soon."
         },
         "warning": {
             "label": "Take a look",
             "icon": "▲",
             "tone": "look",
             "meaning": "An official document could hurt your plan, for example a big budget cut or a suspension. Read it and decide whether to act."
         },
         "watch": {
             "label": "Heads up",
             "icon": "i",
             "tone": "heads",
             "meaning": "A change was published that touches what you track. Probably fine, but worth knowing about."
         },
         "clear": {
             "label": "No threat found",
             "icon": "✓",
             "tone": "ok",
             "meaning": "We read the official sources and found nothing that threatens your plan."
         },
         "none": {
             "label": "No threat found",
             "icon": "✓",
             "tone": "ok",
             "meaning": "We read the official sources and found nothing that threatens your plan."
         },
         "unscanned": {
             "label": "Not checked yet",
             "icon": "…",
             "tone": "idle",
             "meaning": "We haven't checked this yet. It's included in the next check."
         }
     },
     KIND_NAMES: dict[str, str] = {
         "scholarship": "Scholarship",
         "salary": "Salary or pay",
         "pension": "Pension",
         "benefit": "Benefit or subsidy",
         "program": "Government program",
         "regulation": "Law or rule"
     },
     STEP_KINDS: dict[str, str] = {
         "legal": "Your rights",
         "advocacy": "Speak up",
         "backup_funding": "Backup money",
         "plan": "Plan B"
     };

def level_of(status: str) -> dict[str, str] {
    key = status or "unscanned";
    return LEVELS[key] if key in LEVELS else LEVELS["unscanned"];
}

"""Plain label for a risk level or watch status: critical -> Act now."""
def:pub level_label(status: str) -> str {
    return level_of(status)["label"];
}

def:pub level_icon(status: str) -> str {
    return level_of(status)["icon"];
}

"""CSS tone suffix for a status: act | look | heads | ok | idle."""
def:pub level_tone(status: str) -> str {
    return level_of(status)["tone"];
}

def:pub level_meaning(status: str) -> str {
    return level_of(status)["meaning"];
}

"""The three alert levels, most serious first, for the 'what does an alert mean' key."""
def:pub alert_levels -> list[str] {
    return ["critical", "warning", "watch"];
}

def:pub kind_name(kind: str) -> str {
    return KIND_NAMES[kind] if kind in KIND_NAMES else (kind or "Something else");
}

def:pub step_kind_name(kind: str) -> str {
    return STEP_KINDS[kind] if kind in STEP_KINDS else kind.replace("_", " ");
}

"""Badge showing what a status means, in words and with an icon (never colour alone)."""
def:pub LevelBadge(status: str, big: bool = False) -> JsxElement {
    <span className={"level level-" + level_tone(status) + (" level-big" if big else "")}>
        <span className="level-icon" aria-hidden="true">{level_icon(status)}</span>
        {level_label(status)}
    </span>
}

"""'3 hours ago' style time; `never` text when 0."""
def:pub ago(ts: float, never: str = "never") -> str {
    if ts <= 0 {
        return never;
    }
    s = int(Date.now() / 1000 - ts);
    if s < 60 {
        return "just now";
    }
    if s < 3600 {
        m = int(s / 60);
        return str(m) + (" minute ago" if m == 1 else " minutes ago");
    }
    if s < 86400 {
        h = int(s / 3600);
        return str(h) + (" hour ago" if h == 1 else " hours ago");
    }
    d = int(s / 86400);
    return str(d) + (" day ago" if d == 1 else " days ago");
}

"""'in 3 h 12 min' until a future timestamp."""
def:pub time_until(ts: float) -> str {
    left = int(max(0.0, ts - Date.now() / 1000));
    h = int(left / 3600);
    m = int((left - h * 3600) / 60);
    if h <= 0 {
        return "in " + str(m) + " min";
    }
    return "in " + str(h) + " h " + str(m) + " min";
}

"""A YYYY-MM-DD date as '5 Sep 2024' (unchanged if it doesn't parse)."""
def:pub nice_date(iso: str) -> str {
    if not iso or len(iso) < 10 {
        return iso or "";
    }
    d = new(Date, iso[0:10] + "T12:00:00Z");
    if isNaN(d.getTime()) {
        return iso;
    }
    return d.toLocaleDateString("en-GB", {"day": "numeric", "month": "short", "year": "numeric", "timeZone": "UTC"});
}

"""A timestamp (seconds) as '5 Sep 2024, 14:03'."""
def:pub nice_time(ts: float) -> str {
    if ts <= 0 {
        return "";
    }
    d = new(Date, ts * 1000);
    return d.toLocaleString("en-GB", {"day": "numeric", "month": "short", "year": "numeric", "hour": "2-digit", "minute": "2-digit"});
}

"""Developer words in server-written text, swapped for plain ones."""
def:pub plain_text(s: str) -> str {
    if not s {
        return "";
    }
    out = s.replace("(by llm)", "(AI)").replace("by llm", "by AI").replace(" llm", " AI").replace("FY", "");
    for prefix in ["Budget diff: ", "Text rules: ", "Next step: "] {
        if out.startswith(prefix) {
            out = out[len(prefix):];
        }
    }
    return out;
}

"""The switch between the person's real updates (live) and Anthony's 2026 example story (replay)."""
def:pub ModeSwitch(mode: str, on_pick: any, disabled: bool = False) -> JsxElement {
    <div className="mode-switch" role="group" aria-label="Show real updates or the example">
        <button
            className={"mode-opt" + (" is-on" if mode == "live" else "")}
            aria-pressed={mode == "live"}
            disabled={disabled}
            onClick={lambda { on_pick.call(None, "live"); }}
        >
            <span className="mode-title">My real updates</span>
            <span className="mode-sub">Today's official publications</span>
        </button>
        <button
            className={"mode-opt" + (" is-on" if mode == "replay" else "")}
            aria-pressed={mode == "replay"}
            disabled={disabled}
            onClick={lambda { on_pick.call(None, "replay"); }}
        >
            <span className="mode-title">Example from 2026</span>
            <span className="mode-sub">A real scholarship call that came late, replayed</span>
        </button>
    </div>
}

"""Who started a check, in plain words."""
def:pub trigger_name(trigger: str) -> str {
    if trigger == "schedule" {
        return "Automatic";
    }
    if trigger == "manual" {
        return "You";
    }
    return trigger.capitalize() if trigger else "";
}

"""A labelled form field with an optional hint under it."""
def:pub Field(label: str, hint: str, children: any) -> JsxElement {
    <label className="field">
        <span className="field-label">{label}</span>
        {children}
        {if hint {
            <span className="field-hint">{hint}</span>
        }}
    </label>
}

"""A styled yes/no question in a dialog, for actions that can't be undone."""
def:pub ConfirmDialog(
    title: str,
    message: str,
    confirm_label: str,
    on_confirm: any,
    on_cancel: any,
    busy: bool = False
) -> JsxElement {
    <div
        className="modal-backdrop confirm-backdrop"
        onClick={lambda (e: any) { if e.target == e.currentTarget and not busy { on_cancel.call(None); } }}
        onKeyDown={lambda (e: any) { if e.key == "Escape" and not busy { on_cancel.call(None); } }}
    >
        <div className="modal confirm" role="alertdialog" aria-modal="true" aria-labelledby="confirm-title" aria-describedby="confirm-msg">
            <section className="card confirm-card">
                <div className="confirm-icon" aria-hidden="true">!</div>
                <h2 id="confirm-title">{title}</h2>
                <p id="confirm-msg" className="muted">{message}</p>
                <div className="actions">
                    <button className="btn btn-quiet" autoFocus={True} onClick={lambda { on_cancel.call(None); }} disabled={busy}>Cancel</button>
                    <button className="btn btn-danger-solid" onClick={lambda { on_confirm.call(None); }} disabled={busy}>
                        {"Working…" if busy else confirm_label}
                    </button>
                </div>
            </section>
        </div>
    </div>
}
