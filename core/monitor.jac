import os;
import time;
import datetime;
import threading;
import logging;
import from core.graph {
    User,
    Topic,
    GovernmentSource,
    SourceDocument,
    Alert,
    ActionableNextStep,
    ScanRun,
    HasUser,
    Watches,
    MonitoredBy,
    Published,
    Raised,
    Suggests,
    Notifies,
    Ran,
    new_id,
    now,
    commons,
    users,
    find_user,
    all_topics,
    topic_alerts,
    alert_steps,
    alert_topic,
    topic_sources,
    source_documents
}
import from core.analysis {
    DocBrief,
    RiskLevel,
    WatchDraft,
    assess,
    budget_delta,
    draft_watch,
    llm_ready,
    next_steps,
    normalize_draft,
    risk_name,
    signal_line,
    soles,
    step_kind_name,
    text_signals
}
import from core.live { emit }
import from core.replay { USER_SEED, TOPIC_SEED, SOURCE_SEED, DOCUMENT_SEED, URL_EL_PERUANO, URL_CONGRESO, URL_MEF_CONSULTA }
import from core.adapters { fetch_live }

"""The monitoring agent: seeding, the HorizonScan walker, and the @schedule that runs it.

One scan is one walk of the commons graph:

    Root ─▶ User ─▶ Topic ─(SourceSweep)─▶ GovernmentSource ─▶ SourceDocument ...
                     │  analyse: budget_delta (rules) + assess_budget_impact (by llm)
                     └─▶ Alert ─▶ ActionableNextStep ... ─▶ User (deliver)

Every node the walker enters is announced on the live bus (`emit("step", ...)`), paced
so a person can follow it, and every open screen animates the walker as it moves.
"""
glob log: any = logging.getLogger("clearhorizon.monitor"),
     _scan_lock: any = threading.Lock(),
     _running: list[str] = [""],
     _running_mode: list[str] = [""],
     SCHEDULE_SECONDS: int = 21600,
     MODES: list[str] = ["replay", "live"],
     LIVE_READ_LIMIT: int = 8;

"""`replay` reads the historical reconstruction in core/replay.jac (documents with
provenance "replay"); `live` fetches current publications from the official channels
(core/adapters.py) and reads only those (provenance "live"). The two sets share the
graph but a scan never mixes them, and alerts carry the mode they were raised in."""
def scan_mode(mode: str) -> str {
    return mode if mode in MODES else "replay";
}

"""What the six-hourly monitor runs: CLEARHORIZON_MONITOR_MODE = live (default) | replay | off."""
def monitor_mode -> str {
    m = os.environ.get("CLEARHORIZON_MONITOR_MODE", "live").strip().lower();
    return m if m in MODES or m == "off" else "live";
}

def today_iso -> str {
    return datetime.date.today().isoformat();
}

def days_between(a: str, b: str) -> int {
    try {
        return (datetime.date.fromisoformat(b) - datetime.date.fromisoformat(a)).days;
    } except Exception {
        return 0;
    }
}

"""Node payload the screens draw: id, type, label, a subtitle, and status."""
def node_view(n: any) -> dict[str, any] {
    if isinstance(n, User) {
        return {"id": n.id, "type": "user", "label": n.name, "sub": n.country};
    }
    if isinstance(n, Topic) {
        return {"id": n.id, "type": "topic", "label": n.title, "sub": n.agency, "status": n.status};
    }
    if isinstance(n, GovernmentSource) {
        return {"id": n.id, "type": "source", "label": n.name, "sub": n.publisher, "kind": n.kind};
    }
    if isinstance(n, SourceDocument) {
        return {"id": n.id, "type": "document", "label": n.ref, "sub": n.published, "kind": n.kind};
    }
    if isinstance(n, Alert) {
        return {"id": n.id, "type": "alert", "label": n.severity.upper() + " alert", "sub": n.as_of, "status": n.severity};
    }
    if isinstance(n, ActionableNextStep) {
        return {"id": n.id, "type": "step", "label": n.title, "sub": n.kind, "done": n.done};
    }
    return {"id": "root", "type": "root", "label": "ClearHorizon", "sub": "system core"};
}

"""The 2024-25 reconstruction that earlier versions seeded (removed: the replay is now
Anthony's real 2026 story)."""
glob LEGACY_TOPIC_ID: str = "t-bgb-2025";

"""Delete the 2024-25 demo watch from a graph stored by an earlier version: its alerts and
next steps, its sources and their documents, the watch itself, and the scan runs of the
old replay. Runs once: afterwards the watch is gone. Returns how many nodes it removed."""
def remove_legacy_replay -> int {
    old = [t for t in all_topics() if t.id == LEGACY_TOPIC_ID];
    if not old {
        return 0;
    }
    removed = 0;
    for t in old {
        for a in topic_alerts(t) {
            for st in alert_steps(a) {
                del st;
                removed += 1;
            }
            del a;
            removed += 1;
        }
        for src in topic_sources(t) {
            for d in source_documents(src) {
                del d;
                removed += 1;
            }
            del src;
            removed += 1;
        }
        del t;
        removed += 1;
    }
    for r in [commons()->:Ran:->][?:ScanRun] {
        if r.mode == "replay" or r.mode == "replay2026" {
            del r;
            removed += 1;
        }
    }
    log.info("removed the 2024-25 replay watch (%d nodes)", removed);
    return removed;
}

"""Delete what the short-lived `replay2026` mode left behind (alerts, their next steps and
scan runs): that replay is now the `replay` mode, and its old alerts would never show."""
def remove_replay2026_leftovers -> int {
    removed = 0;
    for t in all_topics() {
        for a in topic_alerts(t) {
            if a.mode == "replay2026" {
                for st in alert_steps(a) {
                    del st;
                    removed += 1;
                }
                del a;
                removed += 1;
            }
        }
    }
    for r in [commons()->:Ran:->][?:ScanRun] {
        if r.mode == "replay2026" {
            del r;
            removed += 1;
        }
    }
    if removed {
        log.info("removed %d leftover replay2026 node(s)", removed);
    }
    return removed;
}

"""Attach the replay set (sources and their documents, provenance "replay") to a topic."""
def seed_replay_documents(t: Topic) {
    by_id: dict[str, GovernmentSource] = {};
    for s in SOURCE_SEED {
        src = GovernmentSource(
            id=s["id"],
            kind=s["kind"],
            name=s["name"],
            publisher=s["publisher"],
            url=s["url"],
            cadence=s["cadence"]
        );
        t +>:MonitoredBy:+> src;
        by_id[s["id"]] = src;
    }
    for d in DOCUMENT_SEED {
        doc = SourceDocument(
            id=d["id"],
            kind=d["kind"],
            ref=d["ref"],
            title=d["title"],
            published=d["published"],
            fiscal_year=int(d["fiscal_year"]),
            line_item=d["line_item"],
            amount_pen=float(d["amount_pen"]),
            excerpt=d["excerpt"],
            url=d["url"],
            provenance="replay"
        );
        by_id[d["source"]] +>:Published:+> doc;
    }
}

"""Give the person the replay watch, Anthony's real 2026 story, if they lack it (else bring
it in step with core/replay.jac). It is paused so live scans never walk it; only replay
scans do."""
def ensure_replay_watch(u: User) -> bool {
    have = [t for t in all_topics() if t.id == TOPIC_SEED["id"]];
    if have {
        sync_replay_watch(have[0]);
        return False;
    }
    spec = TOPIC_SEED;
    t = Topic(
        id=spec["id"],
        title=spec["title"],
        kind=spec["kind"],
        jurisdiction=spec["jurisdiction"],
        program=spec["program"],
        agency=spec["agency"],
        keywords=list(spec["keywords"]),
        watch_year=int(spec["watch_year"]),
        expected_open=spec["expected_open"],
        origin="seed",
        active=False,
        description=spec["description"],
        institutions=list(spec["institutions"]),
        sector=spec["sector"],
        gazette_query=spec["gazette_query"],
        also_match=list(spec["also_match"]),
        threat_terms=list(spec["threat_terms"]),
        budget_line=spec["budget_line"],
        created=now()
    );
    u +>:Watches:+> t;
    seed_replay_documents(t);
    return True;
}

"""Keep a stored replay watch in step with core/replay.jac: the topic's profile and each
document's text, adding documents that are new there. Alerts and the person's edits to
their own plan are left alone."""
def sync_replay_watch(t: Topic) {
    spec = TOPIC_SEED;
    t.expected_open = spec["expected_open"];
    t.description = spec["description"];
    t.threat_terms = list(spec["threat_terms"]);
    t.keywords = list(spec["keywords"]);
    t.also_match = list(spec["also_match"]);
    srcs = {s.id: s for s in topic_sources(t)};
    for d in DOCUMENT_SEED {
        src = srcs.get(d["source"]);
        if src is None {
            continue;
        }
        found = [x for x in source_documents(src) if x.id == d["id"]];
        if found {
            x = found[0];
            x.ref = d["ref"];
            x.title = d["title"];
            x.published = d["published"];
            x.excerpt = d["excerpt"];
            x.url = d["url"];
        } else {
            src +>:Published:+> SourceDocument(
                id=d["id"],
                kind=d["kind"],
                ref=d["ref"],
                title=d["title"],
                published=d["published"],
                fiscal_year=int(d["fiscal_year"]),
                line_item=d["line_item"],
                amount_pen=float(d["amount_pen"]),
                excerpt=d["excerpt"],
                url=d["url"],
                provenance="replay"
            );
        }
    }
}

"""Build the person and the replay watch on the commons the first time anything looks at
it; on a graph from an earlier version, swap the 2024-25 watch for the 2026 one."""
def ensure_seed -> bool {
    if users() {
        remove_legacy_replay();
        remove_replay2026_leftovers();
        ensure_replay_watch(users()[0]);
        return False;
    }
    c = commons();
    u = User(
        id=USER_SEED["id"],
        name=USER_SEED["name"],
        country=USER_SEED["country"],
        profile=USER_SEED["profile"],
        plan=USER_SEED["plan"],
        plan_deadline=USER_SEED["plan_deadline"]
    );
    c +>:HasUser:+> u;
    ensure_replay_watch(u);
    return True;
}

"""Drop the alerts, next steps and scan runs of `mode` (replay | live; '' = both) and mark
the topics that mode scans unscanned. Watches and fetched documents stay."""
def reset_replay(mode: str = "") -> int {
    removed = 0;
    for t in all_topics() {
        for a in topic_alerts(t) {
            if mode and a.mode != mode {
                continue;
            }
            for s in alert_steps(a) {
                del s;
                removed += 1;
            }
            del a;
            removed += 1;
        }
        if not mode or scans_topic(t, mode) {
            t.status = "unscanned";
            t.last_scanned = 0.0;
            t.last_as_of = "";
        }
    }
    for r in [commons()->:Ran:->][?:ScanRun] {
        if mode and r.mode != mode {
            continue;
        }
        del r;
        removed += 1;
    }
    return removed;
}

"""Which topics a scan in `mode` walks: replay walks the replay watch (Anthony's 2026
story, the only one with a replay set); live walks every active watch."""
def scans_topic(t: Topic, mode: str) -> bool {
    if mode == "live" {
        return t.active;
    }
    return t.id == TOPIC_SEED["id"];
}

def scanned_topics(mode: str) -> list[Topic] {
    return [t for t in all_topics() if scans_topic(t, scan_mode(mode))];
}

"""What the live adapters search for this watch (core/adapters.py WatchProfile)."""
def profile_of(t: Topic) -> dict[str, any] {
    return {
        "keywords": list(t.keywords),
        "also_match": list(t.also_match),
        "gazette_query": t.gazette_query,
        "institutions": list(t.institutions),
        "sector": t.sector
    };
}

"""Every word that makes a publication 'about' this watch, for the text rules."""
def topic_terms(t: Topic) -> list[str] {
    terms = [k for k in t.keywords if k.strip()] + [k for k in t.also_match if k.strip()];
    if t.gazette_query {
        terms.append(t.gazette_query);
    }
    return terms;
}

# ------------------------------------------------------------------ watches (topics)

def source_specs(t: Topic) -> list[dict[str, str]] {
    insts = ", ".join(["gob.pe/" + i for i in t.institutions]);
    return [
        {
            "kind": "budget",
            "name": "Public budget",
            "publisher": "Congreso (budget bills) · MEF · El Peruano",
            "url": URL_MEF_CONSULTA,
            "cadence": "Budget bill by 30 Aug, law by December, credits and transfers all year"
        },
        {
            "kind": "decree",
            "name": "Official decrees and norms",
            "publisher": "El Peruano" + (" · " + insts if insts else ""),
            "url": URL_EL_PERUANO,
            "cadence": "Daily"
        },
        {
            "kind": "motion",
            "name": "Legislative motions",
            "publisher": "Congreso de la República",
            "url": URL_CONGRESO,
            "cadence": "Weekly sessions"
        }
    ];
}

"""Attach the three official channels to a watch the person set up (or refresh their
labels after an edit). The demo watch keeps the sources it was seeded with."""
def ensure_sources(t: Topic) {
    have = topic_sources(t);
    for spec in source_specs(t) {
        found = [s for s in have if s.kind == spec["kind"]];
        if found {
            if t.origin != "seed" {
                found[0].publisher = spec["publisher"];
            }
            continue;
        }
        src = GovernmentSource(
            id=t.id + "-" + spec["kind"],
            kind=spec["kind"],
            name=spec["name"],
            publisher=spec["publisher"],
            url=spec["url"],
            cadence=spec["cadence"]
        );
        t +>:MonitoredBy:+> src;
    }
}

def apply_draft(t: Topic, d: WatchDraft) {
    t.title = d.title;
    t.kind = d.kind;
    t.jurisdiction = d.jurisdiction;
    t.program = d.program;
    t.agency = d.agency;
    t.keywords = list(d.keywords);
    t.watch_year = d.watch_year;
    t.expected_open = d.expected_open;
    t.description = d.description;
    t.institutions = list(d.institutions);
    t.sector = d.sector;
    t.gazette_query = d.gazette_query;
    t.also_match = list(d.also_match);
    t.threat_terms = list(d.threat_terms);
    t.budget_line = d.budget_line;
}

def find_topic(topic_id: str) -> Topic | None {
    found = [t for t in all_topics() if t.id == topic_id];
    return found[0] if found else None;
}

def the_user -> User | None {
    ensure_seed();
    us = users();
    return us[0] if us else None;
}

"""Save a new watch for the (single) user, with its three official channels."""
def create_watch(d: WatchDraft, drafted_by: str = "form") -> Topic | None {
    u = the_user();
    if u is None {
        return None;
    }
    d = normalize_draft(d, today_iso());
    t = Topic(id=new_id("t"), origin="user", active=True, drafted_by=drafted_by, created=now());
    apply_draft(t, d);
    u +>:Watches:+> t;
    ensure_sources(t);
    return t;
}

"""Change a watch's profile. Its alerts stay; the next scan reads with the new profile."""
def update_watch(topic_id: str, d: WatchDraft) -> Topic | None {
    t = find_topic(topic_id);
    if t is None {
        return None;
    }
    origin = t.origin;
    apply_draft(t, normalize_draft(d, today_iso()));
    t.origin = origin;
    ensure_sources(t);
    return t;
}

def set_watch_active(topic_id: str, active: bool) -> bool {
    t = find_topic(topic_id);
    if t is None {
        return False;
    }
    t.active = active;
    return True;
}

"""Remove a watch the person set up, with its sources, documents, alerts and steps.
The demo watch can only be paused: replay mode depends on it."""
def delete_watch(topic_id: str) -> int {
    t = find_topic(topic_id);
    if t is None or t.origin == "seed" {
        return -1;
    }
    removed = 0;
    for a in topic_alerts(t) {
        for st in alert_steps(a) {
            del st;
            removed += 1;
        }
        del a;
        removed += 1;
    }
    for src in topic_sources(t) {
        for d in [src->:Published:->][?:SourceDocument] {
            del d;
            removed += 1;
        }
        del src;
        removed += 1;
    }
    del t;
    return removed + 1;
}

"""Change the person's plan (the single user's)."""
def update_person(name: str, profile: str, plan: str, plan_deadline: str) -> bool {
    u = the_user();
    if u is None {
        return False;
    }
    u.name = name.strip() or u.name;
    u.profile = profile.strip();
    u.plan = plan.strip();
    u.plan_deadline = plan_deadline.strip()[:10];
    return True;
}

"""Draft a watch from what the person typed (by llm, or the offline concept rules)."""
def draft_watch_for(request: str, use_llm: bool) -> tuple[WatchDraft, str] {
    u = the_user();
    person = (u.name + " - " + u.profile) if u else "";
    plan = u.plan if u else "";
    return draft_watch(request, person, plan, today_iso(), use_llm);
}

def scan_running -> str {
    return _running[0];
}

"""The mode (replay | live) of the scan in progress, or '' when idle."""
def scan_running_mode -> str {
    return _running_mode[0];
}

"""Drop every document a live adapter fetched, so the next live scan pulls them fresh."""
def purge_live_documents -> int {
    removed = 0;
    for t in all_topics() {
        for s in topic_sources(t) {
            for d in [s->:Published:->][?:SourceDocument, provenance == "live"] {
                del d;
                removed += 1;
            }
        }
    }
    return removed;
}

obj FetchReport {
    has docs: list[SourceDocument] = [],
        found: int = 0,
        errors: list[str] = [],
        queried: list[str] = [];
}

sem FetchReport.docs = "Live documents not yet on the graph, ready to attach under the source.";
sem FetchReport.found = "Matching documents the channels returned, new or already known.";

"""Ids and URLs of every live document already published under any source of the
topics `src` serves: the same norm reached through two channels or two scans is one node."""
def known_live_documents(src: GovernmentSource) -> set[str] {
    seen: set[str] = set();
    topics = [src<-:MonitoredBy:<-][?:Topic];
    sources: list[GovernmentSource] = [src];
    for t in topics {
        for s in topic_sources(t) {
            if s not in sources {
                sources.append(s);
            }
        }
    }
    for s in sources {
        for d in [s->:Published:->][?:SourceDocument, provenance == "live"] {
            seen.add(d.id);
            if d.url {
                seen.add(d.url);
            }
        }
    }
    return seen;
}

"""Live source adapter hook. Pulls current publications for `src` from the official
channels (El Peruano, gob.pe for PRONABEC/MEF, Congreso: see core/adapters.py) that match
the topic's watch keywords, and returns the ones not already on the graph as
SourceDocuments (provenance "live"); the walker attaches them before reading.
Never raises: unreachable channels come back in `errors`."""
def fetch_new_documents(src: GovernmentSource, as_of: str, profile: dict[str, any]) -> FetchReport {
    out = FetchReport();
    topics = [src<-:MonitoredBy:<-][?:Topic];
    scope = topics[0].id if topics else src.id;
    try {
        res = fetch_live(src.kind, profile, as_of);
    } except Exception as e {
        log.exception("live fetch failed for %s", src.id);
        out.errors.append(src.name + ": " + str(e));
        return out;
    }
    out.errors = list(res.errors);
    out.queried = list(res.queried);
    out.found = len(res.docs);
    known = known_live_documents(src);
    for d in res.docs {
        # node ids are per watch: two watches can hold the same publication
        nid = scope + "-" + d["id"];
        if nid in known or d["id"] in known or d["url"] in known {
            continue;
        }
        known.add(nid);
        known.add(d["url"]);
        out.docs.append(
            SourceDocument(
                id=nid,
                kind=d["kind"],
                ref=d["ref"],
                title=d["title"],
                published=d["published"],
                fiscal_year=int(d["fiscal_year"]),
                line_item=d["line_item"],
                amount_pen=float(d["amount_pen"]),
                excerpt=d["excerpt"],
                url=d["url"],
                provenance="live",
                channel=d["channel"],
                fetched=now()
            )
        );
    }
    return out;
}

"""The documents a scan in `mode` reads under `src`: every replay document (the walker
shows the ones not yet published on `as_of` as skipped), or the newest live ones."""
def documents_for(src: GovernmentSource, mode: str, as_of: str) -> list[SourceDocument] {
    docs = source_documents(src);
    if mode != "live" {
        return [d for d in docs if d.provenance != "live"];
    }
    live = [d for d in docs if d.provenance == "live" and (not as_of or d.published <= as_of)];
    return live[-LIVE_READ_LIMIT:];
}

"""Visits a topic's official sources and reads what each had published by `as_of`."""
walker:priv SourceSweep {
    has as_of: str = "",
        pace: float = 0.5,
        mode: str = "replay",
        run_id: str = "",
        topic_id: str = "",
        profile: dict[str, any] = {},
        read: list[DocBrief] = [],
        refs: list[str] = [],
        urls: list[str] = [],
        fetched: int = 0,
        errors: list[str] = [],
        steps: int = 0;

    def announce(n: any, phase: str, message: str, parent: str, via: str) {
        self.steps += 1;
        emit(
            "step",
            {
                "run": self.run_id,
                "phase": phase,
                "node": node_view(n),
                "parent": parent,
                "edge": via,
                "message": message
            }
        );
        if self.pace > 0 {
            time.sleep(self.pace);
        }
    }

    can at_topic with Topic entry {
        self.topic_id = here.id;
        self.profile = profile_of(here);
        visit [here->:MonitoredBy:->];
    }

    can at_source with GovernmentSource entry {
        self.announce(
            here,
            "enter",
            "Reading " + here.name.lower() + " (" + here.publisher + ")" + (" - live" if self.mode == "live" else ""),
            self.topic_id,
            "MonitoredBy"
        );
        if self.mode == "live" {
            try {
                rep = fetch_new_documents(here, self.as_of, self.profile);
                for d in rep.docs {
                    here +>:Published:+> d;
                }
                self.fetched += len(rep.docs);
                self.announce(
                    here,
                    "analyze",
                    "Fetched " + str(rep.found) + " matching publication(s) from the official channels, "
                    + str(len(rep.docs)) + " new",
                    self.topic_id,
                    "MonitoredBy"
                );
                for e in rep.errors {
                    self.errors.append(e);
                    self.announce(here, "analyze", "Channel unavailable, skipped: " + e, self.topic_id, "MonitoredBy");
                }
            } except Exception as e {
                log.exception("live sweep failed at %s", here.id);
                self.errors.append(here.name + ": " + str(e));
            }
        }
        visit :0: documents_for(here, self.mode, self.as_of);
    }

    can at_document with SourceDocument entry {
        src = [here<-:Published:<-][?:GovernmentSource];
        parent = src[0].id if src else "";
        if (here.provenance == "live") != (self.mode == "live") {
            return;
        }
        if self.as_of and here.published > self.as_of {
            self.announce(
                here, "skip", here.ref + " - not yet published on " + self.as_of, parent, "Published"
            );
            return;
        }
        self.read.append(
            DocBrief(
                ref=here.ref,
                title=here.title,
                provenance=here.provenance,
                kind=here.kind,
                published=here.published,
                fiscal_year=here.fiscal_year,
                line_item=here.line_item,
                amount_pen=here.amount_pen,
                excerpt=here.excerpt
            )
        );
        self.refs.append(here.ref);
        self.urls.append(here.url);
        figure = (
            " - FY" + str(here.fiscal_year) + " new awards " + soles(here.amount_pen)
            if here.amount_pen >= 0
            else ""
        );
        about = (" - " + here.title[:90] + ("…" if len(here.title) > 90 else "")) if here.provenance == "live" else "";
        self.announce(here, "read", here.ref + " (" + here.published + ")" + figure + about, parent, "Published");
    }
}

"""One monitoring pass over the watched topics: in replay mode the demo watch, in live
mode every active watch."""
walker:priv HorizonScan {
    has trigger: str = "manual",
        as_of: str = "",
        pace: float = 0.6,
        use_llm: bool = True,
        mode: str = "replay",
        run_id: str = "",
        steps: int = 0,
        documents: int = 0,
        fetched: int = 0,
        errors: list[str] = [],
        raised: list[str] = [],
        created_alerts: list[str] = [],
        created_headlines: list[str] = [],
        analyzed_by: str = "",
        seen: list[str] = [],
        delivered: int = 0,
        person: str = "",
        plan: str = "",
        plan_deadline: str = "",
        user_id: str = "";

    def announce(n: any, phase: str, message: str, parent: str = "", via: str = "") {
        self.steps += 1;
        emit(
            "step",
            {
                "run": self.run_id,
                "phase": phase,
                "node": node_view(n),
                "parent": parent,
                "edge": via,
                "message": message
            }
        );
        if self.pace > 0 {
            time.sleep(self.pace);
        }
    }

    can start with Root entry {
        if not self.as_of {
            self.as_of = today_iso();
        }
        run = ScanRun(
            id=new_id("run"), trigger=self.trigger, as_of=self.as_of, started=now(), mode=self.mode
        );
        here +>:Ran:+> run;
        self.run_id = run.id;
        emit(
            "scan_started",
            {"run": run.id, "trigger": self.trigger, "as_of": self.as_of, "mode": self.mode, "llm": self.use_llm and llm_ready()}
        );
        self.announce(
            here, "enter", "Scan " + run.id + " started (" + self.trigger + ", " + self.mode + ") as of " + self.as_of
        );
        visit [here->:HasUser:->];
    }

    can at_user with User entry {
        if here.id in self.seen {
            # a later arrival: the walker came back over Notifies to deliver an alert
            self.delivered += 1;
            self.announce(
                here,
                "deliver",
                "Delivered alert " + str(self.delivered) + " of " + str(len(self.raised)) + " to " + here.name,
                self.raised[self.delivered - 1] if len(self.raised) >= self.delivered else "",
                "Notifies"
            );
            return;
        }
        self.seen.append(here.id);
        self.person = here.name + " - " + here.profile;
        self.plan = here.plan;
        self.plan_deadline = here.plan_deadline;
        self.user_id = here.id;
        self.announce(here, "enter", "Reading " + here.name + "'s plan: " + here.plan[:90] + "...", "root", "HasUser");
        visit [t for t in [here->:Watches:->][?:Topic] if scans_topic(t, self.mode)];
    }

    can at_topic with Topic entry {
        self.announce(here, "enter", "Topic: " + here.title + " (FY" + str(here.watch_year) + ")", self.user_id, "Watches");
        sweep = here spawn SourceSweep(as_of=self.as_of, pace=self.pace, mode=self.mode, run_id=self.run_id);
        self.steps += sweep.steps;
        self.documents += len(sweep.read);
        self.fetched += sweep.fetched;
        self.errors.extend(sweep.errors);

        delta = budget_delta(here.watch_year, sweep.read);
        self.announce(
            here,
            "analyze",
            (
                "Budget diff: FY" + str(delta.baseline_year) + " " + soles(delta.baseline_amount) + " -> FY"
                + str(delta.current_year) + " " + soles(delta.current_amount) + " (" + str(delta.change_pct) + "%)"
                if delta.has_current
                else (
                    "Budget diff: the documents carry no extracted figures; " + str(len(sweep.read)) + " publication(s) go to the analysis as text"
                )
            ),
            self.user_id,
            "Watches"
        );
        # the replay set is real publications summarised as text, read like live documents
        signals = text_signals(sweep.read, topic_terms(here), list(here.threat_terms), True);
        self.announce(
            here,
            "analyze",
            (
                "Text rules: " + str(len(signals)) + " publication(s) name the topic with a threat phrase - top: "
                + signal_line(signals[0])[:150]
                if signals
                else "Text rules: no publication about the topic contains a threat phrase"
            ),
            self.user_id,
            "Watches"
        );
        if self.use_llm and llm_ready() {
            self.announce(here, "analyze", "Asking the model what this means for " + self.person.split(" - ")[0] + "'s plan (by llm)", self.user_id, "Watches");
        }
        (assessment, author) = assess(
            self.person,
            self.plan,
            self.plan_deadline,
            here.title,
            here.watch_year,
            here.expected_open,
            self.as_of,
            delta,
            sweep.read,
            self.use_llm,
            here.description or here.title,
            signals
        );
        self.analyzed_by = author if not self.analyzed_by or author == "llm" else self.analyzed_by;
        level = risk_name(assessment.risk);
        here.status = level if level != "none" else "clear";
        here.last_scanned = now();
        here.last_as_of = self.as_of;
        if assessment.risk == RiskLevel.NONE {
            self.announce(here, "clear", "No threat to the plan as of " + self.as_of + " (" + author + ")", self.user_id, "Watches");
            return;
        }
        # same evidence -> same alert: the budget line, else the strongest rule signal
        evidence_key = delta.current_ref or (signals[0].ref if signals else "-");
        if self.mode == "replay" {
            # one alert per replay date, so each moment of the story gets its own next steps
            evidence_key = evidence_key + "@" + self.as_of;
        }
        fingerprint = ("live:" if self.mode == "live" else "") + here.id + ":" + level + ":" + evidence_key;
        existing = [a for a in topic_alerts(here) if a.fingerprint == fingerprint and a.mode == self.mode];
        # what the next steps were written for: the plan and this watch's concern and dates
        context = self.plan + " | " + self.plan_deadline + " | " + (here.description or here.title) + " | " + here.expected_open;
        # the cited documents and their links, in the same order (refs[i] <-> urls[i])
        refs = [r for r in assessment.cited_refs if r in sweep.refs] or assessment.cited_refs;
        urls: list[str] = [];
        for r in refs {
            if r in sweep.refs {
                u_ = sweep.urls[sweep.refs.index(r)];
                if u_ not in urls {
                    urls.append(u_);
                }
            }
        }
        if existing {
            alert = existing[0];
            alert.updated = now();
            alert.as_of = self.as_of;
            # same evidence, fresh judgment: keep the alert but take the new analysis, unless
            # a rules-only scan would overwrite text the model wrote
            refresh = author == "llm" or alert.analyzed_by != "llm";
            if refresh {
                alert.headline = assessment.headline;
                alert.summary = assessment.summary;
                alert.evidence = assessment.evidence;
                alert.source_refs = refs;
                alert.source_urls = urls;
                alert.confidence = assessment.confidence;
                alert.analyzed_by = author;
            }
            # the plan changed since the next steps were written: write them again
            if refresh and alert.plan_seen != context {
                for st in alert_steps(alert) {
                    del st;
                }
                alert.plan_seen = context;
                self.announce(alert, "enter", "Alert already raised for this evidence; next steps rewritten for the changed plan or watch", here.id, "Raised");
            } else {
                self.announce(alert, "enter", "Alert already raised for this evidence; updated with the new analysis", here.id, "Raised");
            }
        } else {
            alert = Alert(
                id=new_id("alert"),
                topic_id=here.id,
                fingerprint=fingerprint,
                severity=level,
                headline=assessment.headline,
                summary=assessment.summary,
                evidence=assessment.evidence,
                source_refs=refs,
                source_urls=urls,
                baseline_year=delta.baseline_year,
                baseline_amount=delta.baseline_amount,
                current_year=delta.current_year,
                current_amount=delta.current_amount,
                change_pct=delta.change_pct,
                lead_days=days_between(self.as_of, here.expected_open),
                as_of=self.as_of,
                confidence=assessment.confidence,
                analyzed_by=author,
                created=now(),
                updated=now(),
                mode=self.mode,
                plan_seen=context,
                seen=False
            );
            self.created_alerts.append(alert.id);
            self.created_headlines.append(alert.headline);
            here +>:Raised:+> alert;
            u = find_user(self.user_id);
            if u {
                alert +>:Notifies:+> u;
            }
            self.announce(alert, "create", level.upper() + ": " + assessment.headline, here.id, "Raised");
        }
        self.raised.append(alert.id);
        visit [alert];
    }

    can at_alert with Alert entry {
        topic = alert_topic(here);
        if not alert_steps(here) and topic {
            (drafts, author) = next_steps(
                self.person,
                self.plan,
                self.plan_deadline,
                topic.jurisdiction,
                topic.title,
                topic.agency,
                here.headline,
                here.summary,
                self.as_of,
                self.use_llm,
                topic.kind,
                topic.sector,
                topic.origin,
                topic.description or topic.title
            );
            self.announce(here, "analyze", "Planning actionable next steps (" + author + ")", topic.id, "Raised");
            for (i, d) in enumerate(drafts) {
                s = ActionableNextStep(
                    id=new_id("step"),
                    kind=step_kind_name(d.kind),
                    title=d.title,
                    detail=d.detail,
                    when=d.when,
                    order=i
                );
                here +>:Suggests:+> s;
            }
        }
        visit [here->:Suggests:->];
        visit [here->:Notifies:->];
    }

    can at_step with ActionableNextStep entry {
        parent = [here<-:Suggests:<-][?:Alert];
        self.announce(here, "create", "Next step: " + here.title + " (" + here.when + ")", parent[0].id if parent else "", "Suggests");
    }

    can finish with Root exit {
        runs = [here->:Ran:->][?:ScanRun, id == self.run_id];
        if runs {
            r = runs[0];
            r.finished = now();
            r.steps = self.steps;
            r.documents = self.documents;
            r.alerts = len(self.raised);
            r.analyzed_by = self.analyzed_by or "rules";
            r.fetched = self.fetched;
            r.error = "; ".join(self.errors)[:1000];
            r.status = "done";
        }
        emit(
            "scan_done",
            {
                "run": self.run_id,
                "trigger": self.trigger,
                "as_of": self.as_of,
                "mode": self.mode,
                "alerts": self.raised,
                "new_alerts": self.created_alerts,
                "new_headlines": self.created_headlines,
                "fetched": self.fetched,
                "errors": self.errors,
                "steps": self.steps,
                "analyzed_by": self.analyzed_by or "rules"
            }
        );
    }
}

"""Run one scan on the commons in `mode` (replay | live). One at a time: a second request
while a scan runs returns ''."""
def run_scan(trigger: str, as_of: str, pace: float, use_llm: bool = True, mode: str = "replay") -> str {
    if not _scan_lock.acquire(blocking=False) {
        return "";
    }
    try {
        _running[0] = trigger;
        _running_mode[0] = scan_mode(mode);
        ensure_seed();
        w = commons() spawn HorizonScan(
            trigger=trigger,
            as_of=as_of,
            pace=max(0.0, min(pace, 3.0)),
            use_llm=use_llm,
            mode=scan_mode(mode)
        );
        return w.run_id;
    } except Exception as e {
        log.exception("scan failed");
        emit("scan_failed", {"trigger": trigger, "error": str(e)});
        return "";
    } finally {
        _running[0] = "";
        _running_mode[0] = "";
        _scan_lock.release();
    }
}

"""Seconds until the next six-hourly tick (ticks land on multiples of the interval since the epoch, UTC)."""
def next_tick -> float {
    t = time.time();
    return (int(t / SCHEDULE_SECONDS) + 1) * SCHEDULE_SECONDS;
}

"""The autonomous monitor: every six hours the server walks every watched topic on its own,
with no one at the keyboard, in CLEARHORIZON_MONITOR_MODE (live by default: it fetches
the official channels). Open screens watch it happen like any other scan."""
@schedule(trigger=ScheduleTrigger.STATIC, interval=21600)
walker:priv AutonomousMonitor {
    can run with Root entry {
        mode = monitor_mode();
        log.info("autonomous monitor tick (%s)", mode);
        if mode == "off" {
            return;
        }
        try {
            run_scan("schedule", "", 0.35, True, mode);
        } except Exception {
            log.exception("autonomous monitor tick failed");
        }
    }
}

