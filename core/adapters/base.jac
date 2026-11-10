"""The source adapter interface every ClearHorizon source implements.

An adapter does two things:
  fetch(since, as_of) -> list[RawDoc]   talk to the official source, return raw payloads
  parse(raw)          -> list[ParsedDoc] turn one payload into documents

Rules (see ADAPTERS.md):
  - Never invent or fill in data. If the source fails, raise FetchError; the
    pipeline records the error on the Source and shows it to users.
  - Every document carries the official URL it came from (is_official_url).
  - parse() must be pure: same RawDoc in, same ParsedDoc out (fixtures rely on it).
"""
import json;
import hashlib;
import os;
import time;
import urllib.request;
import urllib.error;
import urllib.parse;
import logging;
import from core.graph { BudgetLine }

glob log = logging.getLogger("clearhorizon.adapters"),
     USER_AGENT: str = "ClearHorizon/0.1 (policy alerts; +https://github.com/)",
     OFFICIAL_DOMAINS: list[str] = [
         "gob.pe",
         "elperuano.pe",
         "mef.gob.pe",
         "mineco.gob.pe",
         "congreso.gob.pe",
         "pronabec.gob.pe"
     ];

"""A source could not be read. The message is shown to users as-is."""
obj FetchError(Exception) {
    has source_key: str = "",
        detail: str = "";

    def postinit {
        Exception.__init__(self, f"{self.source_key}: {self.detail}");
    }
}

"""One payload as it came from the source (or from a recorded fixture)."""
obj RawDoc {
    has source_key: str,
        url: str,
        body: str,
        content_type: str = "text/plain",
        fetched_at: float = 0.0,
        available_on: str = "",
        meta: dict[str, str] = {},
        fixture: bool = False,
        provenance: str = "";
}

sem RawDoc.available_on = "ISO date the content became public at the source (YYYY-MM-DD).";
sem RawDoc.provenance = "Where the bytes came from: live fetch, or the fixture file, its retrieval time and sha256.";

"""One document an adapter produced from a RawDoc."""
obj ParsedDoc {
    has source_key: str,
        kind: str,
        url: str,
        title: str,
        published: str,
        body: str = "",
        year: int = 0,
        lines: list[BudgetLine] = [],
        fixture: bool = False,
        provenance: str = "";

    """Content-addressed id: same source, URL and content -> same id."""
    def doc_id -> str {
        h = hashlib.sha256();
        h.update(self.source_key.encode("utf-8"));
        h.update(b"\n");
        h.update(self.url.encode("utf-8"));
        h.update(b"\n");
        h.update(self.title.encode("utf-8"));
        h.update(b"\n");
        h.update(self.body.encode("utf-8"));
        for ln in self.lines {
            h.update(f"\n{ln.key}={ln.pia}".encode("utf-8"));
        }
        return h.hexdigest()[:32];
    }
}

"""The interface. Subclass it, override fetch and parse, add it to REGISTRY."""
obj SourceAdapter {
    has key: str = "",
        kind: str = "",
        name: str = "",
        url: str = "";

    def fetch(since: str, as_of: str) -> list[RawDoc] abst;

    def parse(raw: RawDoc) -> list[ParsedDoc] abst;
}

sem SourceAdapter.key = "Stable id, e.g. 'mef-budget'. Used on Source nodes and fixtures.";
sem SourceAdapter.url = "Official landing page of the source, shown on the Sources page.";

def is_official_url(url: str) -> bool {
    try {
        parts = urllib.parse.urlparse(url);
    } except Exception {
        return False;
    }
    host = (parts.hostname or "").lower();
    if parts.scheme not in ("http", "https") or not host {
        return False;
    }
    for d in OFFICIAL_DOMAINS {
        if host == d or host.endswith("." + d) {
            return True;
        }
    }
    return False;
}

def sha256_text(text: str) -> str {
    return hashlib.sha256(text.encode("utf-8")).hexdigest();
}

def today_iso -> str {
    return time.strftime("%Y-%m-%d", time.gmtime());
}

"""GET a URL and return the decoded body. Raises FetchError on any failure."""
def http_get(source_key: str, url: str, timeout: int = 60, encoding: str = "utf-8") -> str {
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT, "Accept": "*/*"});
    try {
        with urllib.request.urlopen(req, timeout=timeout) as resp {
            data = resp.read();
            ctype = str(resp.headers.get("Content-Type", ""));
        }
    } except urllib.error.HTTPError as e {
        raise FetchError(source_key=source_key, detail=f"HTTP {e.code} from {url}");
    } except Exception as e {
        raise FetchError(source_key=source_key, detail=f"{type(e).__name__} fetching {url}: {str(e)[:200]}");
    }
    enc = encoding;
    if "charset=" in ctype {
        enc = ctype.split("charset=")[-1].split(";")[0].strip() or encoding;
    }
    return data.decode(enc, errors="replace");
}

"""GET a URL and return raw bytes. Raises FetchError on any failure."""
def http_get_bytes(source_key: str, url: str, timeout: int = 120) -> bytes {
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT, "Accept": "*/*"});
    try {
        with urllib.request.urlopen(req, timeout=timeout) as resp {
            return resp.read();
        }
    } except urllib.error.HTTPError as e {
        raise FetchError(source_key=source_key, detail=f"HTTP {e.code} from {url}");
    } except Exception as e {
        raise FetchError(source_key=source_key, detail=f"{type(e).__name__} fetching {url}: {str(e)[:200]}");
    }
}

"""Read one fixture file into a RawDoc. Fixture files are JSON with a FIXTURE
banner, the official URL, retrieval time and the sha256 of what was retrieved."""
def load_fixture(path: str) -> RawDoc {
    with open(path, "r", encoding="utf-8") as fh {
        rec: dict[str, any] = json.load(fh);
    }
    if not str(rec.get("FIXTURE", "")) {
        raise ValueError(f"{path}: not a fixture file (no FIXTURE banner)");
    }
    url = str(rec.get("url", ""));
    if not is_official_url(url) {
        raise ValueError(f"{path}: fixture url is not an official source: {url}");
    }
    meta: dict[str, str] = {};
    for (k, v) in (rec.get("meta") or {}).items() {
        meta[str(k)] = str(v);
    }
    prov = f"FIXTURE {os.path.basename(path)} · retrieved {rec.get('retrieved_at', '?')} · sha256 {str(rec.get('sha256', '?'))[:16]}";
    return RawDoc(
        source_key=str(rec.get("source_key", "")),
        url=url,
        body=str(rec.get("body", "")),
        content_type=str(rec.get("content_type", "text/plain")),
        fetched_at=0.0,
        available_on=str(rec.get("available_on", "")),
        meta=meta,
        fixture=True,
        provenance=prov
    );
}

"""Replays recorded fixtures through a real adapter's parse(), releasing each
payload once the simulated clock (as_of) reaches its available_on date."""
obj FixtureAdapter(SourceAdapter) {
    has inner: SourceAdapter | None = None,
        paths: list[str] = [],
        delivered: list[str] = [];

    override def fetch(since: str, as_of: str) -> list[RawDoc] {
        out: list[RawDoc] = [];
        for p in sorted(self.paths) {
            if p in self.delivered {
                continue;
            }
            raw = load_fixture(p);
            if raw.source_key != self.key {
                continue;
            }
            if as_of and raw.available_on and raw.available_on > as_of {
                continue;
            }
            self.delivered.append(p);
            out.append(raw);
        }
        return out;
    }

    override def parse(raw: RawDoc) -> list[ParsedDoc] {
        if self.inner is None {
            return [];
        }
        return self.inner.parse(raw);
    }
}

"""Every fixture file (*.json) under a directory, recursively."""
def fixture_paths(directory: str) -> list[str] {
    out: list[str] = [];
    for (dirpath, _dirs, files) in os.walk(directory) {
        for f in files {
            if f.endswith(".json") {
                out.append(os.path.join(dirpath, f));
            }
        }
    }
    return sorted(out);
}
