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
    alert_topic
}
import from core.analysis {
    DocBrief,
    RiskLevel,
    assess,
    budget_delta,
    llm_ready,
    next_steps,
    risk_name,
    soles,
    step_kind_name
}
import from core.live { emit }
import from core.replay { USER_SEED, TOPIC_SEED, SOURCE_SEED, DOCUMENT_SEED }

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
     SCHEDULE_SECONDS: int = 21600;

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

"""Build the Anthony-case graph on the commons the first time anything looks at it."""
def ensure_seed -> bool {
    if users() {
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
    t = Topic(
        id=TOPIC_SEED["id"],
        title=TOPIC_SEED["title"],
        kind=TOPIC_SEED["kind"],
        jurisdiction=TOPIC_SEED["jurisdiction"],
        program=TOPIC_SEED["program"],
        agency=TOPIC_SEED["agency"],
        keywords=list(TOPIC_SEED["keywords"]),
        watch_year=int(TOPIC_SEED["watch_year"]),
        expected_open=TOPIC_SEED["expected_open"]
    );
    u +>:Watches:+> t;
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
    return True;
}

"""Drop every alert, next step and scan run, and mark the topics unscanned: a fresh replay."""
def reset_replay -> int {
    removed = 0;
    for t in all_topics() {
        for a in topic_alerts(t) {
            for s in alert_steps(a) {
                del s;
                removed += 1;
            }
            del a;
            removed += 1;
        }
        t.status = "unscanned";
        t.last_scanned = 0.0;
        t.last_as_of = "";
    }
    for r in [commons()->:Ran:->][?:ScanRun] {
        del r;
        removed += 1;
    }
    return removed;
}

def scan_running -> str {
    return _running[0];
}

"""Hook for live source adapters (El Peruano, MEF, Congreso scrapers). V1 replays the
historical set, so there is nothing new to fetch; a real adapter returns fresh
SourceDocuments for `src` and the walker attaches them before reading."""
def fetch_new_documents(src: GovernmentSource, as_of: str) -> list[SourceDocument] {
    return [];
}

"""Visits a topic's official sources and reads what each had published by `as_of`."""
walker:priv SourceSweep {
    has as_of: str = "",
        pace: float = 0.5,
        run_id: str = "",
        topic_id: str = "",
        read: list[DocBrief] = [],
        refs: list[str] = [],
        urls: list[str] = [],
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
        visit [here->:MonitoredBy:->];
    }

    can at_source with GovernmentSource entry {
        fresh = fetch_new_documents(here, self.as_of);
        for d in fresh {
            here +>:Published:+> d;
        }
        self.announce(
            here,
            "enter",
            "Reading " + here.name.lower() + " (" + here.publisher + ")",
            self.topic_id,
            "MonitoredBy"
        );
        visit :0: [here->:Published:->];
    }

    can at_document with SourceDocument entry {
        src = [here<-:Published:<-][?:GovernmentSource];
        parent = src[0].id if src else "";
        if self.as_of and here.published > self.as_of {
            self.announce(
                here, "skip", here.ref + " - not yet published on " + self.as_of, parent, "Published"
            );
            return;
        }
        self.read.append(
            DocBrief(
                ref=here.ref,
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
        self.announce(here, "read", here.ref + " (" + here.published + ")" + figure, parent, "Published");
    }
}

"""One monitoring pass over every user's watched topics."""
walker:priv HorizonScan {
    has trigger: str = "manual",
        as_of: str = "",
        pace: float = 0.6,
        use_llm: bool = True,
        run_id: str = "",
        steps: int = 0,
        documents: int = 0,
        raised: list[str] = [],
        analyzed_by: str = "",
        seen: list[str] = [],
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
            id=new_id("run"), trigger=self.trigger, as_of=self.as_of, started=now()
        );
        here +>:Ran:+> run;
        self.run_id = run.id;
        emit(
            "scan_started",
            {"run": run.id, "trigger": self.trigger, "as_of": self.as_of, "llm": self.use_llm and llm_ready()}
        );
        self.announce(
            here, "enter", "Scan " + run.id + " started (" + self.trigger + ") as of " + self.as_of
        );
        visit [here->:HasUser:->];
    }

    can at_user with User entry {
        if here.id in self.seen {
            # second arrival: the walker came back over Notifies to deliver the alert
            self.announce(
                here,
                "deliver",
                "Delivered " + str(len(self.raised)) + " alert(s) to " + here.name,
                self.raised[-1] if self.raised else "",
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
        visit [here->:Watches:->];
    }

    can at_topic with Topic entry {
        self.announce(here, "enter", "Topic: " + here.title + " (FY" + str(here.watch_year) + ")", self.user_id, "Watches");
        sweep = here spawn SourceSweep(as_of=self.as_of, pace=self.pace, run_id=self.run_id);
        self.steps += sweep.steps;
        self.documents += len(sweep.read);

        delta = budget_delta(here.watch_year, sweep.read);
        self.announce(
            here,
            "analyze",
            (
                "Budget diff: FY" + str(delta.baseline_year) + " " + soles(delta.baseline_amount) + " -> FY"
                + str(delta.current_year) + " " + soles(delta.current_amount) + " (" + str(delta.change_pct) + "%)"
                if delta.has_current
                else "Budget diff: no FY" + str(here.watch_year) + " budget published yet"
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
            self.use_llm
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
        fingerprint = here.id + ":" + level + ":" + (delta.current_ref or "-");
        existing = [a for a in topic_alerts(here) if a.fingerprint == fingerprint];
        if existing {
            alert = existing[0];
            alert.updated = now();
            alert.as_of = self.as_of;
            self.announce(alert, "enter", "Alert already raised for this evidence; refreshing it", here.id, "Raised");
        } else {
            refs = [r for r in assessment.cited_refs if r in sweep.refs] or assessment.cited_refs;
            urls: list[str] = [];
            for (i, r) in enumerate(sweep.refs) {
                if r in refs and sweep.urls[i] not in urls {
                    urls.append(sweep.urls[i]);
                }
            }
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
                updated=now()
            );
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
                self.use_llm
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
            r.status = "done";
        }
        emit(
            "scan_done",
            {
                "run": self.run_id,
                "trigger": self.trigger,
                "as_of": self.as_of,
                "alerts": self.raised,
                "steps": self.steps,
                "analyzed_by": self.analyzed_by or "rules"
            }
        );
    }
}

"""Run one scan on the commons. One at a time: a second request while a scan runs returns ''."""
def run_scan(trigger: str, as_of: str, pace: float, use_llm: bool = True) -> str {
    if not _scan_lock.acquire(blocking=False) {
        return "";
    }
    try {
        _running[0] = trigger;
        ensure_seed();
        w = commons() spawn HorizonScan(
            trigger=trigger, as_of=as_of, pace=max(0.0, min(pace, 3.0)), use_llm=use_llm
        );
        return w.run_id;
    } except Exception as e {
        log.exception("scan failed");
        emit("scan_failed", {"trigger": trigger, "error": str(e)});
        return "";
    } finally {
        _running[0] = "";
        _scan_lock.release();
    }
}

"""Seconds until the next six-hourly tick (ticks land on multiples of the interval since the epoch, UTC)."""
def next_tick -> float {
    t = time.time();
    return (int(t / SCHEDULE_SECONDS) + 1) * SCHEDULE_SECONDS;
}

"""The autonomous monitor: every six hours the server walks every watched topic on its own,
with no one at the keyboard. Open screens watch it happen like any other scan."""
@schedule(trigger=ScheduleTrigger.STATIC, interval=21600)
walker:priv AutonomousMonitor {
    can run with Root entry {
        log.info("autonomous monitor tick");
        run_scan("schedule", "", 0.35, True);
    }
}

