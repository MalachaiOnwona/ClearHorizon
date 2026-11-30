import from "react" { useEffect }
import from "@jac/runtime" { Link, Outlet, useLocation }
import from core.site.live { start_live, on_live }

glob NAV: list[dict[str, str]] = [
         {"to": "/", "label": "Monitor"},
         {"to": "/watches", "label": "Watches"},
         {"to": "/alerts", "label": "Alerts"},
         {"to": "/mobile", "label": "Mobile"}
     ];

def Mark -> JsxElement {
    <svg className="mark" viewBox="0 0 32 32" aria-hidden="true">
        <circle cx="16" cy="16" r="14" className="mark-ring"/>
        <path d="M4 19 H28" className="mark-horizon"/>
        <circle cx="16" cy="19" r="5" className="mark-sun"/>
    </svg>
}

def:pub Shell -> JsxElement {
    has status: str = "connecting";
    loc = useLocation();
    path = loc["pathname"] or "/";

    useEffect(
        lambda {
            off = on_live(
                lambda (evt: any) {
                    if evt.kind == "status" {
                        status = evt.status;
                    } elif evt.kind == "hello" {
                        status = "live";
                    }
                }
            );
            start_live();
            return lambda { off(); };
        },
        []
    );

    <div className="shell">
        <header className="topbar">
            <Link to="/" className="brand">
                <Mark/>
                <span className="brand-name">ClearHorizon</span>
                <span className="brand-tag">civic early warning</span>
            </Link>
            <nav className="nav">
                {for item in NAV {
                    <Link
                        key={item["to"]}
                        to={item["to"]}
                        className={"nav-link" + (" is-active" if path == item["to"] else "")}
                    >
                        {item["label"]}
                    </Link>
                }}
            </nav>
            <span className={"live-pill lp-" + status}>
                <span className="live-dot"></span>
                {"live" if status == "live" else status}
            </span>
        </header>
        <main className="content">
            <Outlet/>
        </main>
        <footer className="foot">
            ClearHorizon · live watches over El Peruano, gob.pe and Congreso, plus a replay of the Anthony case. Budget figures in the replay set are illustrative and every alert links to the official portal it came from.
        </footer>
    </div>
}
