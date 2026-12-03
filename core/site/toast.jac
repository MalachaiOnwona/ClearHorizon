import from "react" { useEffect }

"""Short confirmation messages ("Your plan was updated") that fade out on their own.
Any screen calls `notify(...)`; the one `<Toaster/>` in the Shell shows them."""
glob _toast_listeners: list[any] = [],
     _toast_seq: list[int] = [0],
     TOAST_MS: int = 5000;

"""Show a message for five seconds. tone: "good" (done) or "bad" (it failed)."""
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
                <span className="toast-icon" aria-hidden="true">{"✓" if t["tone"] == "good" else "!"}</span>
                <span className="toast-msg">{t["message"]}</span>
                <button className="toast-close" aria-label="Dismiss" onClick={lambda { dismiss(t["id"]); }}>×</button>
            </div>
        }}
    </div>
}
