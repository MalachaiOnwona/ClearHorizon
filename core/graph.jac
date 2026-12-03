import time;
import uuid;

"""ClearHorizon's persistent graph.

    Root ─HasUser─▶ User ─Watches─▶ Topic ─MonitoredBy─▶ GovernmentSource ─Published─▶ SourceDocument
                                     │
                                     └─Raised─▶ Alert ─Suggests─▶ ActionableNextStep
                                                  └──Notifies──▶ User

Everything hangs off `root.shared`, the deployment's public commons: the browser,
the phone, the CLI and the autonomous @schedule monitor all read and write the
same graph. (Outside a server `root.shared` is simply `root`.)
"""
# Commons policy. The graph is app-owned public structure that anonymous browsers, the
# phone, the CLI and the scheduler (running as the internal __system__ user) all rebuild,
# so every instance opens WRITE to every caller instead of a grant at each creation site.
node CommonsNode {
    def __jac_access__ -> AccessLevel {
        return AccessLevel.WRITE;
    }
}

edge CommonsEdge: any --> any {
    def __jac_access__ -> AccessLevel {
        return AccessLevel.WRITE;
    }
}

node User(CommonsNode) {
    has id: str = "",
        name: str = "",
        country: str = "",
        profile: str = "",
        plan: str = "",
        plan_deadline: str = "";
}

sem User = "A person whose personal plan depends on public decisions.";
sem User.plan = "What the person is trying to achieve, in their own words.";
sem User.plan_deadline = "When the plan needs the public resource (ISO date).";

node Topic(CommonsNode) {
    has id: str = "",
        title: str = "",
        kind: str = "scholarship",
        jurisdiction: str = "",
        program: str = "",
        agency: str = "",
        keywords: list[str] = [],
        watch_year: int = 0,
        expected_open: str = "",
        status: str = "unscanned",
        last_scanned: float = 0.0,
        last_as_of: str = "",
        description: str = "",
        institutions: list[str] = [],
        sector: str = "",
        gazette_query: str = "",
        also_match: list[str] = [],
        threat_terms: list[str] = [],
        budget_line: str = "",
        origin: str = "seed",
        active: bool = True,
        drafted_by: str = "",
        created: float = 0.0;
}

sem Topic = "A public program, law or budget line the user depends on and wants watched.";
sem Topic.watch_year = "The fiscal year whose funding the user's plan depends on.";
sem Topic.expected_open = "The key date: when the program opens its call, or when the plan needs the resource (ISO date).";
sem Topic.description = "What the person asked to watch, in their own words.";
sem Topic.institutions = "gob.pe institution slugs whose legal norms are read (e.g. pronabec, minedu).";
sem Topic.sector = "The ministry sector as El Peruano names the issuer (e.g. educacion, salud, trabajo).";
sem Topic.gazette_query = "The one precise query for El Peruano's full-text search (an acronym or program name).";
sem Topic.also_match = "Extra words that make a publication relevant, without being searched on their own.";
sem Topic.threat_terms = "Topic-specific phrases that signal a threat in a publication (Spanish, e.g. 'congela remuneraciones').";
sem Topic.origin = "seed: the built-in demo watch with its replay set; user: a watch the person set up.";
sem Topic.active = "False pauses the watch: scans skip it.";

node GovernmentSource(CommonsNode) {
    has id: str = "",
        kind: str = "budget",
        name: str = "",
        publisher: str = "",
        url: str = "",
        cadence: str = "";
}

sem GovernmentSource = "An official channel the monitor reads: state decrees, legislative motions, or the public budget.";
sem GovernmentSource.kind = "decree | motion | budget";

node SourceDocument(CommonsNode) {
    has id: str = "",
        kind: str = "budget",
        ref: str = "",
        title: str = "",
        published: str = "",
        fiscal_year: int = 0,
        line_item: str = "",
        amount_pen: float = -1.0,
        excerpt: str = "",
        url: str = "",
        provenance: str = "replay",
        channel: str = "",
        fetched: float = 0.0;
}

sem SourceDocument = "One official publication: a decree, a legislative motion, or a budget law/bill line.";
sem SourceDocument.amount_pen = "Funding the document allocates to the watched program for new awards, in soles; 0 means the line is absent; -1 means the document carries no amount.";
sem SourceDocument.provenance = "replay: part of the historical replay set (illustrative figures); live: fetched by a source adapter.";
sem SourceDocument.channel = "Where a live document was fetched from: El Peruano, gob.pe or Congreso.";

node Alert(CommonsNode) {
    has id: str = "",
        topic_id: str = "",
        fingerprint: str = "",
        severity: str = "info",
        headline: str = "",
        summary: str = "",
        evidence: list[str] = [],
        source_refs: list[str] = [],
        source_urls: list[str] = [],
        baseline_year: int = 0,
        baseline_amount: float = 0.0,
        current_year: int = 0,
        current_amount: float = 0.0,
        change_pct: float = 0.0,
        lead_days: int = 0,
        as_of: str = "",
        confidence: float = 0.0,
        analyzed_by: str = "rules",
        created: float = 0.0,
        updated: float = 0.0,
        status: str = "new",
        mode: str = "replay",
        plan_seen: str = "",
        seen: bool = True;
}

sem Alert = "An early warning that a public decision threatens the user's plan.";
sem Alert.plan_seen = "The plan, plan deadline, watch concern and key date the alert's next steps were written for; a change to any of them on a later scan rewrites the steps.";
sem Alert.seen = "False until the person opens the Alerts page after the alert was created (drives the unread badge).";
sem Alert.mode = "replay: raised from the historical replay set; live: raised from documents fetched from the official channels.";

node ActionableNextStep(CommonsNode) {
    has id: str = "",
        kind: str = "plan",
        title: str = "",
        detail: str = "",
        when: str = "",
        link: str = "",
        order: int = 0,
        done: bool = False;
}

sem ActionableNextStep = "A concrete thing the user can do about an alert: a legal avenue, advocacy, a backup funding channel, or a change of plan.";

node ScanRun(CommonsNode) {
    has id: str = "",
        trigger: str = "manual",
        as_of: str = "",
        started: float = 0.0,
        finished: float = 0.0,
        steps: int = 0,
        documents: int = 0,
        alerts: int = 0,
        analyzed_by: str = "",
        status: str = "running",
        error: str = "",
        mode: str = "replay",
        fetched: int = 0;
}

edge HasUser(CommonsEdge): Root --> User {}

edge Watches(CommonsEdge): User --> Topic {
    has since: str = "",
        why: str = "";
}

edge MonitoredBy(CommonsEdge): Topic --> GovernmentSource {}

edge Published(CommonsEdge): GovernmentSource --> SourceDocument {}

edge Raised(CommonsEdge): Topic --> Alert {}

edge Suggests(CommonsEdge): Alert --> ActionableNextStep {}

edge Notifies(CommonsEdge): Alert --> User {}

edge Ran(CommonsEdge): Root --> ScanRun {}

sem Watches = "The user depends on this topic; changes to it can derail their plan.";
sem MonitoredBy = "Official channel that publishes decisions about the topic.";
sem Published = "A publication that appeared on the source.";
sem Raised = "An alert the monitor raised about the topic.";
sem Suggests = "A next step the alert recommends.";
sem Notifies = "The person the alert is delivered to.";

def new_id(prefix: str) -> str {
    return prefix + "-" + uuid.uuid4().hex[:8];
}

def now -> float {
    return time.time();
}

"""The public commons every client and the scheduler share."""
def commons -> Root {
    return root.shared;
}

def users -> list[User] {
    return [commons()->:HasUser:->][?:User];
}

def find_user(user_id: str) -> User | None {
    found = [commons()->:HasUser:->][?:User, id == user_id];
    return found[0] if found else None;
}

def user_topics(u: User) -> list[Topic] {
    return [u->:Watches:->][?:Topic];
}

def all_topics -> list[Topic] {
    return [commons()->:HasUser:->->:Watches:->][?:Topic];
}

def topic_sources(t: Topic) -> list[GovernmentSource] {
    return [t->:MonitoredBy:->][?:GovernmentSource];
}

def source_documents(s: GovernmentSource) -> list[SourceDocument] {
    docs = [s->:Published:->][?:SourceDocument];
    return sorted(docs, key=lambda (d: SourceDocument) -> str { return d.published; });
}

def topic_alerts(t: Topic) -> list[Alert] {
    found = [t->:Raised:->][?:Alert];
    return sorted(found, key=lambda (a: Alert) -> float { return 0 - a.updated; });
}

def all_alerts -> list[Alert] {
    found = [commons()->:HasUser:->->:Watches:->->:Raised:->][?:Alert];
    return sorted(found, key=lambda (a: Alert) -> float { return 0 - a.updated; });
}

def find_alert(alert_id: str) -> Alert | None {
    found = [commons()->:HasUser:->->:Watches:->->:Raised:->][?:Alert, id == alert_id];
    return found[0] if found else None;
}

def alert_steps(a: Alert) -> list[ActionableNextStep] {
    found = [a->:Suggests:->][?:ActionableNextStep];
    return sorted(found, key=lambda (s: ActionableNextStep) -> int { return s.order; });
}

def alert_topic(a: Alert) -> Topic | None {
    found = [a<-:Raised:<-][?:Topic];
    return found[0] if found else None;
}

def find_step(step_id: str) -> ActionableNextStep | None {
    found = [commons()->:HasUser:->->:Watches:->->:Raised:->->:Suggests:->][?:ActionableNextStep, id == step_id];
    return found[0] if found else None;
}

def scan_runs(limit: int = 20) -> list[ScanRun] {
    found = [commons()->:Ran:->][?:ScanRun];
    return sorted(found, key=lambda (r: ScanRun) -> float { return 0 - r.started; })[:limit];
}
