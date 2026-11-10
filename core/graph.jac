"""ClearHorizon's graph.

Shared (on root.shared, filled by the pipeline):
    Hub -> Source -[Published]-> Document -[About]-> Topic <- Hub

Per user (on each user's own root):
    root -> User -> Watch -[WatchesTopic]-> Topic (shared)
                    Watch -[Raised]-> Alert -[CausedBy]-> Document (shared)

Shared archetypes open themselves with __jac_access__ so a signed-in user's
"check now" can record a run and every user can read documents and topics.
Alerts stay private: the pipeline grants each one to its owner only."""
import time;

"""One fetch attempt of a source, kept for the Sources page."""
obj SourceRun {
    has ts: float = 0.0,
        ok: bool = True,
        fetched: int = 0,
        added: int = 0,
        error: str = "";
}

"""One budget line item (MEF PIA) of a budget snapshot document."""
obj BudgetLine {
    has key: str = "",
        name: str = "",
        level: str = "activity",
        pia: float = 0.0;
}

sem BudgetLine.key = "Line identity: codes from executing unit down, joined by '/', e.g. '117-1438/3000885/5004963'.";
sem BudgetLine.pia = "Presupuesto Institucional de Apertura in soles.";

node Hub {
    has name: str = "clearhorizon",
        created: float = 0.0;

    def __jac_access__ -> AccessLevel {
        return AccessLevel.WRITE;
    }
}

node Source {
    has key: str = "",
        kind: str = "",
        name: str = "",
        url: str = "",
        status: str = "never",
        last_run: float = 0.0,
        last_ok: float = 0.0,
        last_error: str = "",
        runs: list[SourceRun] = [];

    def __jac_access__ -> AccessLevel {
        return AccessLevel.WRITE;
    }
}

node Topic {
    has key: str = "",
        name: str = "",
        description: str = "",
        keywords: list[str] = [],
        law_terms: list[str] = [],
        budget_lines: list[str] = [],
        expected_opening: str = "",
        opening_note: str = "";

    def __jac_access__ -> AccessLevel {
        return AccessLevel.WRITE;
    }
}

node Document {
    has id: str = "",
        source_key: str = "",
        kind: str = "",
        url: str = "",
        title: str = "",
        published: str = "",
        year: int = 0,
        fetched_at: float = 0.0,
        body: str = "",
        lines: list[BudgetLine] = [],
        fixture: bool = False,
        provenance: str = "",
        classified: bool = False;

    def __jac_access__ -> AccessLevel {
        return AccessLevel.WRITE;
    }
}

sem Document.kind = "budget_pia | budget_law | gazette_norm | bill";
sem Document.url = "The official source URL. Every alert links here.";
sem Document.fixture = "True when the document was replayed from a recorded fixture, never fetched live.";

node User {
    has email: str = "",
        name: str = "",
        created: float = 0.0;
}

node Watch {
    has topic_key: str = "",
        created: float = 0.0,
        active: bool = True;
}

node Alert {
    has id: str = "",
        topic_key: str = "",
        topic_name: str = "",
        signal: str = "",
        severity: str = "medium",
        funding_risk: bool = False,
        title: str = "",
        summary: str = "",
        evidence: str = "",
        method: str = "rule",
        source_url: str = "",
        source_name: str = "",
        document_id: str = "",
        document_title: str = "",
        published: str = "",
        created: float = 0.0,
        read: bool = False,
        replay: bool = False;
}

edge HasSource: Hub --> Source {
    def __jac_access__ -> AccessLevel {
        return AccessLevel.WRITE;
    }
}

edge HasTopic: Hub --> Topic {
    def __jac_access__ -> AccessLevel {
        return AccessLevel.WRITE;
    }
}

edge Published: Source --> Document {
    def __jac_access__ -> AccessLevel {
        return AccessLevel.WRITE;
    }
}

"""Why a document matters to a topic: the signal that fired and its evidence."""
edge About: Document --> Topic {
    has signal: str = "",
        severity: str = "low",
        funding_risk: bool = False,
        summary: str = "",
        evidence: str = "",
        method: str = "rule",
        confidence: float = 1.0,
        created: float = 0.0;

    def __jac_access__ -> AccessLevel {
        return AccessLevel.WRITE;
    }
}

edge Owns: Root --> User {}

edge Follows: User --> Watch {}

edge WatchesTopic: Watch --> Topic {}

edge Raised: Watch --> Alert {}

edge CausedBy: Alert --> Document {
    def __jac_access__ -> AccessLevel {
        return AccessLevel.READ;
    }
}

"""Signals whose alerts mean "the money for this may not be there"."""
glob FUNDING_RISK: list[str] = ["budget_omission", "budget_cut", "law_authorization_missing"];

def now -> float {
    return time.time();
}

def is_funding_risk(signal: str) -> bool {
    return signal in FUNDING_RISK;
}
