import from "react" { useEffect }
import from "@jac/runtime" { Link, Outlet, useLocation }
import from core.site.live { start_live, on_live }
import from core.api { unseen_alerts }
import from core.site.toast { Toaster, notify, set_alert_mode }

glob NAV: list[dict[str, str]] = [
         {"to": "/", "label": "Overview", "icon": "home"},
         {"to": "/plan", "label": "My plan", "icon": "plan"},
         {"to": "/watches", "label": "What I'm tracking", "icon": "track"},
         {"to": "/check", "label": "Run a check", "icon": "check"},
         {"to": "/alerts", "label": "Alerts", "icon": "bell"}
     ];

"""Small line icons for the nav (decorative: the label always sits next to them)."""
def NavIcon(name: str) -> JsxElement {
    <svg className="nav-icon" viewBox="0 0 24 24" aria-hidden="true">
        {if name == "home" {
            <path d="M3 11.5 12 4l9 7.5M5.5 9.8V20h13V9.8M10 20v-5.5h4V20"/>
        } elif name == "plan" {
            <g>
                <path d="M7 3.5h10a1.5 1.5 0 0 1 1.5 1.5v15A1.5 1.5 0 0 1 17 21.5H7A1.5 1.5 0 0 1 5.5 20V5A1.5 1.5 0 0 1 7 3.5Z"/>
                <path d="M9 9h6M9 13h6M9 17h3.5"/>
            </g>
        } elif name == "check" {
            <g>
                <circle cx="12" cy="12" r="9"/>
                <path d="M10 8.5v7l5.5-3.5Z"/>
            </g>
        } elif name == "track" {
            <g>
                <path d="M2.5 12S6 5.5 12 5.5 21.5 12 21.5 12 18 18.5 12 18.5 2.5 12 2.5 12Z"/>
                <circle cx="12" cy="12" r="3"/>
            </g>
        } else {
            <g>
                <path d="M6 16.5V11a6 6 0 0 1 12 0v5.5l1.5 2h-15Z"/>
                <path d="M10 20.5a2 2 0 0 0 4 0"/>
            </g>
        }}
    </svg>
}

"""A sun rising over a horizon line."""
def Logo -> JsxElement {
    <svg className="logo" viewBox="0 0 40 40" aria-hidden="true">
        <rect x="1" y="1" width="38" height="38" rx="11" className="logo-sky"/>
        <path d="M11 25a9 9 0 0 1 18 0Z" className="logo-sun"/>
        <path d="M6 25.5h28" className="logo-line"/>
        <path d="M11 30h18" className="logo-line soft"/>
    </svg>
}

def is_on(path: str, to: str) -> bool {
    return path == to if to == "/" else path.startswith(to);
}

def NavLinks(path: str, cls: str, unseen: int = 0) -> JsxElement {
    <nav className={cls} aria-label="Main">
        {for item in NAV {
            <Link
                key={item["to"]}
                to={item["to"]}
                className={"nav-item" + (" is-on" if is_on(path, item["to"]) else "")}
                aria-current={"page" if is_on(path, item["to"]) else None}
            >
                <span className="nav-icon-wrap">
                    <NavIcon name={item["icon"]}/>
                    {if item["to"] == "/alerts" and unseen > 0 {
                        <span className="nav-badge" aria-label={str(unseen) + " new"}>{str(unseen) if unseen < 10 else "9+"}</span>
                    }}
                </span>
                <span>{item["label"]}</span>
            </Link>
        }}
    </nav>
}

def:pub Shell -> JsxElement {
    has status: str = "connecting",
        unseen: int = 0;

    async def refresh_unseen {
        try {
            unseen = await unseen_alerts(int(Date.now()));
        } except Exception { }
    }

    def announce_new(data: any) {
        fresh: list[str] = data.new_headlines or [];
        if not fresh {
            return;
        }
        set_alert_mode(data.mode or "");
        where = " in the example" if data.mode == "replay" else "";
        if len(fresh) == 1 {
            head = fresh[0] if len(fresh[0]) <= 140 else fresh[0][:137] + "…";
            notify("New alert" + where + ": " + head, "alert");
        } else {
            notify(str(len(fresh)) + " new alerts" + where + ". Open Alerts to see them.", "alert");
        }
    }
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
                    } elif evt.kind == "scan_done" {
                        announce_new(evt.data);
                        refresh_unseen();
                    } elif evt.kind == "alerts_seen" or evt.kind == "reset" or evt.kind == "watches" {
                        refresh_unseen();
                    }
                }
            );
            start_live();
            refresh_unseen();
            return lambda { off(); };
        },
        []
    );

    <div className="app">
        <header className="masthead">
            <div className="masthead-inner">
                <Link to="/" className="wordmark">
                    <Logo/>
                    <span className="wordmark-name">ClearHorizon</span>
                </Link>
                <NavLinks path={path} cls="topnav" unseen={unseen}/>
                <span
                    className={"conn conn-" + status}
                    title={"Updates appear on this page as they happen" if status == "live" else "Trying to reconnect to the server"}
                >
                    <span className="conn-dot" aria-hidden="true"></span>
                    {"Up to date" if status == "live" else ("Connecting…" if status == "connecting" else "Reconnecting…")}
                </span>
            </div>
        </header>
        <main className="main">
            <Outlet/>
        </main>
        <Toaster/>
        <footer className="footer">
            <div className="footer-inner">
                <p>
                    ClearHorizon reads El Peruano (the official gazette), the gob.pe pages of public institutions and
                    the Congress bills list. It only sees what has been published: "no threat found" means nothing
                    was found in these sources, not a guarantee. Suggested next steps are guidance, not legal advice.
                </p>
                <p className="footer-links">
                    <Link to="/mobile">Phone app</Link>
                    <span aria-hidden="true">·</span>
                    <span>The example replays Anthony's real 2026 story; every alert links to its official source.</span>
                </p>
            </div>
        </footer>
        <NavLinks path={path} cls="tabbar" unseen={unseen}/>
    </div>
}
