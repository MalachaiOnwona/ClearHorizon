import from "react" { useEffect }

"""Short confirmation messages ("Your plan was updated") that fade out on their own.
Any screen calls `notify(...)`; the one `<Toaster/>` in the Shell shows them."""
glob _toast_listeners: list[any] = [],
     _toast_seq: list[int] = [0],
     _alert_mode: list[str] = [""],
     TOAST_MS: int = 5000;

"""Remember which list (replay | live) the newest alert is in, so the Alerts page opens on it."""
def:pub set_alert_mode(mode: str) {
    _alert_mode[0] = mode;
}

"""The list the newest alert is in ("" if none), read once by the Alerts page."""
def:pub take_alert_mode -> str {
    m = _alert_mode[0];
    _alert_mode[0] = "";
    return m;
}

"""Show a message for five seconds. tone: "good" (done), "bad" (it failed) or "alert" (a new alert)."""
def:pub notify(message: str, tone: str = "good") {
    _toast_seq[0] = _toast_seq[0] + 1;
    item = {"id": _toast_seq[0], "message": message, "tone": tone};
    for fn in list(_toast_listeners) {
        try {
            fn(item);
        } except Exception { }
    }
}

def:pub Toaster -> JsxElement {
    has items: list[any] = [];

    def dismiss(id: int) {
        items = [t for t in items if t["id"] != id];
    }

    useEffect(
        lambda {
            def on_toast(item: any) {
                items = items + [item];
                setTimeout(lambda { dismiss(item["id"]); }, TOAST_MS);
            }
            _toast_listeners.append(on_toast);
            return lambda {
                if on_toast in _toast_listeners {
                    _toast_listeners.remove(on_toast);
                }
            };
        },
        []
    );

    <div className="toaster" role="status" aria-live="polite">
        {for t in items {
            <div key={t["id"]} className={"toast toast-" + t["tone"]}>
                <span className="toast-icon" aria-hidden="true">
                    {(
                        <svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round">
                            <path d="M6 16.5V11a6 6 0 0 1 12 0v5.5l1.5 2h-15Z"/>
                            <path d="M10 20.5a2 2 0 0 0 4 0"/>
                        </svg>
                    ) if t["tone"] == "alert" else ("✓" if t["tone"] == "good" else "!")}
                </span>
                <span className="toast-msg">{t["message"]}</span>
                <button className="toast-close" aria-label="Dismiss" onClick={lambda { dismiss(t["id"]); }}>×</button>
            </div>
        }}
    </div>
}
