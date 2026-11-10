"""Small shared UI pieces (client)."""
import from "@jac/runtime" { Link }

def:pub sev_class(sev: str) -> str {
    if sev == "high" {
        return "bg-red-100 text-red-800 ring-red-200";
    }
    if sev == "medium" {
        return "bg-amber-100 text-amber-800 ring-amber-200";
    }
    return "bg-slate-100 text-slate-700 ring-slate-200";
}

def:pub signal_label(signal: str) -> str {
    labels = {
        "budget_omission": "Funding omitted",
        "budget_cut": "Budget cut",
        "law_authorization_missing": "Budget-law authorization missing",
        "budget_increase": "Budget increase",
        "new_rule": "New rule or resolution",
        "bill_progress": "Bill in Congress"
    };
    return labels[signal] or signal;
}

def:pub fmt_time(ts: float) -> str {
    if not ts {
        return "never";
    }
    d = new(Date, ts * 1000);
    return str(d.toLocaleString());
}

def:pub Badge(text: str, cls: str = "") -> JsxElement {
    <span className={"inline-flex items-center rounded-full px-2 py-0.5 text-xs font-medium ring-1 ring-inset " + cls}>{text}</span>
}

def:pub Card(children: any = None) -> JsxElement {
    <div className="rounded-xl border border-slate-200 bg-white p-5 shadow-sm">{children}</div>
}

def:pub PageTitle(title: str, sub: str = "") -> JsxElement {
    <div className="mb-6">
        <h1 className="text-2xl font-semibold tracking-tight text-slate-900">{title}</h1>
        {sub and <p className="mt-1 text-sm text-slate-500">{sub}</p>}
    </div>
}

def:pub OfficialLink(url: str, label: str = "Official source ↗") -> JsxElement {
    <a href={url} target="_blank" rel="noopener noreferrer" className="inline-flex items-center gap-1 text-sm font-medium text-teal-700 underline decoration-teal-300 underline-offset-2 hover:text-teal-900" data-testid="official-source">{label}</a>
}

def:pub NavLink(to: str, label: str, active: bool) -> JsxElement {
    cls = "bg-teal-50 text-teal-800" if active else "text-slate-600 hover:bg-slate-100 hover:text-slate-900";
    <Link to={to} className={"rounded-lg px-3 py-1.5 text-sm font-medium " + cls}>{label}</Link>
}
