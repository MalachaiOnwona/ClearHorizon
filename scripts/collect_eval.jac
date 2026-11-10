"""Collect candidate eval documents from El Peruano (official gazette).

Scans the day listings of a date range and keeps:
  - every norm whose summary or issuing entity mentions a scholarship/education
    term (candidates for relevant labels and for near misses), with full text;
  - a deterministic sample of other norms (clear negatives).
Each candidate is written to eval/candidates/<op>.json with its official URL,
retrieval time and sha256. Labels are added by hand in eval/labels.csv.

    jac run scripts/collect_eval.jac 2025-11-01 2026-04-30 100

The last argument k keeps a deterministic 1-in-k sample of the other norms as
negatives. eval/candidates/_scan_log.json records every day/edition scanned;
re-running skips the ones already scanned ok and retries failed ones.
"""
import sys;
import os;
import json;
import time;
import from datetime { date, timedelta }
import from core.env { PROJECT_DIR }
import from core.adapters.elperuano { ElPeruanoAdapter }
import from core.adapters.base { sha256_text }
import from core.pipeline.diff { normalize }

glob TERMS: list[str] = ["beca", "pronabec", "bicentenario", "credito educativo", "ministerio de educacion"];

def interesting(hit: dict[str, any]) -> bool {
    text = normalize(str(hit.get("sumilla") or "") + " " + str(hit.get("distributor") or ""));
    return any([t in text for t in TERMS]);
}

def write(out_dir: str, ad: ElPeruanoAdapter, hit: dict[str, any], text: str, why: str) {
    op = str(hit.get("op"));
    edition = str(hit.get("_pub") or "NL");
    raw = {"date": "", "hits": [hit], "details": ({op: text} if text else {})};
    body = json.dumps(raw, ensure_ascii=False, sort_keys=True);
    rec = {
        "FIXTURE": "EVAL DOCUMENT: recorded snapshot of an official El Peruano norm, collected by scripts/collect_eval.jac. Not live data.",
        "source_key": "elperuano",
        "url": f"https://busquedas.elperuano.pe/dispositivo/{edition}/{op}",
        "retrieved_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "sha256": sha256_text(body),
        "available_on": "",
        "content_type": "application/json; kind=gazette_day",
        "meta": {"kind": "gazette_day", "id": op, "selected_because": why},
        "body": body
    };
    with open(os.path.join(out_dir, op + ".json"), "w", encoding="utf-8") as fh {
        json.dump(rec, fh, ensure_ascii=False, indent=1);
    }
}

"""Deterministic 1-in-k sample of other norms by their id (stable across reruns)."""
def sampled(op: str, k: int) -> bool {
    import hashlib;
    return k > 0 and int(hashlib.sha256(op.encode("utf-8")).hexdigest()[:8], 16) % k == 0;
}

with entry:__main__ {
    start = date.fromisoformat(sys.argv[1]);
    end = date.fromisoformat(sys.argv[2]);
    k = int(sys.argv[3]) if len(sys.argv) > 3 else 100;
    out_dir = os.path.join(PROJECT_DIR, "eval", "candidates");
    os.makedirs(out_dir, exist_ok=True);
    log_path = os.path.join(out_dir, "_scan_log.json");
    scan: dict[str, str] = {};
    if os.path.isfile(log_path) {
        with open(log_path, "r", encoding="utf-8") as fh {
            scan = json.load(fh);
        }
    }
    ad = ElPeruanoAdapter();
    kept = 0;
    neg = 0;
    seen = 0;
    d = start;
    while d <= end {
        for edition in ["NL", "EX"] {
            key = f"{d.isoformat()} {edition}";
            if scan.get(key, "").startswith("ok") {
                continue;
            }
            try {
                hits = ad.list_day(d.isoformat(), edition);
            } except Exception as e {
                scan[key] = "failed: " + str(e)[:200];
                print(key + " FAILED: " + str(e)[:160]);
                time.sleep(5);
                continue;
            }
            for h in hits {
                seen += 1;
                op = str(h.get("op"));
                why = "term match" if interesting(h) else ("random sample" if sampled(op, k) else "");
                if not why {
                    continue;
                }
                try {
                    text = ad.detail_text(edition, op);
                } except Exception {
                    text = "";
                }
                write(out_dir, ad, h, text, why);
                if why == "term match" {
                    kept += 1;
                } else {
                    neg += 1;
                }
                time.sleep(0.3);
            }
            scan[key] = f"ok {len(hits)} norms";
            with open(log_path, "w", encoding="utf-8") as fh {
                json.dump(scan, fh, indent=1, sort_keys=True);
            }
            time.sleep(0.5);
        }
        d = d + timedelta(days=1);
    }
    failed = sorted([k2 for (k2, v) in scan.items() if v.startswith("failed")]);
    print(f"kept {kept} term matches and {neg} random negatives from {seen} norms; failed days: {failed}");
}
