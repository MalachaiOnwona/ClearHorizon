"""The app frame: top bar with navigation; the sign-in page renders bare."""
import from "@jac/runtime" { Outlet, useLocation, useNavigate, jacLogout }
import from core.site.ui { NavLink }

def is_active(path: str, to: str) -> bool {
    if to == "/" {
        return path == "/" or path.startswith("/alerts");
    }
    return path.startswith(to);
}

def:pub RootLayout -> JsxElement {
    location = useLocation();
    nav = useNavigate();
    if location.pathname.startswith("/login") {
        return <Outlet/>;
    }
    def sign_out {
        jacLogout();
        nav("/login", {"replace": True});
    }
    <div className="min-h-svh bg-slate-50 text-slate-900">
        <header className="border-b border-slate-200 bg-white">
            <div className="mx-auto flex max-w-5xl items-center gap-6 px-4 py-3">
                <div className="flex items-center gap-2">
                    <span className="inline-block h-6 w-6 rounded-md bg-gradient-to-br from-teal-500 to-sky-600"></span>
                    <span className="text-base font-semibold tracking-tight">ClearHorizon</span>
                </div>
                <nav className="flex items-center gap-1">
                    <NavLink to="/" label="Alerts" active={is_active(location.pathname, "/")}/>
                    <NavLink to="/watches" label="Watches" active={is_active(location.pathname, "/watches")}/>
                    <NavLink to="/sources" label="Sources" active={is_active(location.pathname, "/sources")}/>
                </nav>
                <div className="flex-1"></div>
                <button onClick={sign_out} className="text-sm text-slate-500 hover:text-slate-900">Sign out</button>
            </div>
        </header>
        <main className="mx-auto max-w-5xl px-4 py-8">
            <Outlet/>
        </main>
        <footer className="mx-auto max-w-5xl px-4 pb-8 text-xs text-slate-400">
            ClearHorizon watches official Peruvian sources (MEF, El Peruano, Congreso). Every alert links to its official source; check it before you act.
        </footer>
    </div>
}
