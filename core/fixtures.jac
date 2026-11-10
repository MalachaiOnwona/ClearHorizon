"""Record fixtures: run a real adapter's fetch() once and write each payload to a
JSON file stamped FIXTURE, with the official URL, the retrieval time and the
sha256 of what was retrieved. Fixtures are never written by hand."""
import os;
import re;
import json;
import time;
import from core.adapters.base { SourceAdapter, RawDoc, sha256_text }

glob BANNER: str = "FIXTURE: recorded snapshot of an official source, for tests and backtests. Not live data. Produced by `jac run cli record`; do not edit by hand.";

def fixture_name(raw: RawDoc) -> str {
    kind = raw.meta.get("kind", "doc");
    year = raw.meta.get("year", "");
    ident = raw.meta.get("id", "") or raw.meta.get("scope", "") or raw.meta.get("law", "") or sha256_text(raw.url)[:10];
    name = "-".join([p for p in [kind, year, ident] if p]);
    return re.sub(r"[^A-Za-z0-9._-]+", "_", name) + ".json";
}

def write_fixture(raw: RawDoc, out_dir: str, note: str = "") -> str {
    os.makedirs(out_dir, exist_ok=True);
    path = os.path.join(out_dir, fixture_name(raw));
    rec: dict[str, any] = {
        "FIXTURE": BANNER,
        "note": note,
        "source_key": raw.source_key,
        "url": raw.url,
        "retrieved_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(raw.fetched_at or time.time())),
        "sha256": sha256_text(raw.body),
        "available_on": raw.available_on,
        "content_type": raw.content_type,
        "meta": raw.meta,
        "body": raw.body
    };
    with open(path, "w", encoding="utf-8") as fh {
        json.dump(rec, fh, ensure_ascii=False, indent=1);
        fh.write("\n");
    }
    return path;
}

"""Fetch from the live source and write one fixture per payload. Partial-failure
records are not written: they are reported to the caller instead."""
def record(adapter: SourceAdapter, as_of: str, out_dir: str, note: str = "") -> tuple[list[str], list[str]] {
    written: list[str] = [];
    errors: list[str] = [];
    for raw in adapter.fetch("", as_of) {
        if raw.meta.get("kind", "") == "error" {
            errors.append(raw.body);
            continue;
        }
        written.append(write_fixture(raw, out_dir, note));
    }
    return (written, errors);
}
