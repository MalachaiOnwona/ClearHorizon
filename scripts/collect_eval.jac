"""Collect candidate eval documents from El Peruano (official gazette).

Scans the day listings of a date range and keeps:
  - every norm whose summary or issuing entity mentions a scholarship/education
    term (candidates for relevant labels and for near misses), with full text;
  - a seeded random sample of other norms (clear negatives).
Each candidate is written to eval/candidates/<op>.json with its official URL,
retrieval time and sha256. Labels are added by hand in eval/labels.csv.

    jac run scripts/collect_eval.jac 2025-11-15 2026-03-15 6

The last argument is the number of random negatives to keep per 30 days.
"""
import sys;
import os;
import json;
import time;
import random;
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

with entry:__main__ {
    start = date.fromisoformat(sys.argv[1]);
    end = date.fromisoformat(sys.argv[2]);
    per30 = int(sys.argv[3]) if len(sys.argv) > 3 else 6;
    out_dir = os.path.join(PROJECT_DIR, "eval", "candidates");
    os.makedirs(out_dir, exist_ok=True);
    rng = random.Random(20261110);
    ad = ElPeruanoAdapter();
    others: list[dict[str, any]] = [];
    kept = 0;
    d = start;
    while d <= end {
        for edition in ["NL", "EX"] {
            try {
                hits = ad.list_day(d.isoformat(), edition);
            } except Exception as e {
                print(f"{d} {edition}: {e}");
                hits = [];
            }
            for h in hits {
                if interesting(h) {
                    try {
                        text = ad.detail_text(edition, str(h.get("op")));
                    } except Exception {
                        text = "";
                    }
                    write(out_dir, ad, h, text, "term match");
                    kept += 1;
                } else {
                    others.append(h);
                }
            }
        }
        d = d + timedelta(days=1);
    }
    n_neg = max(1, int(per30 * ((end - start).days + 1) / 30));
    for h in rng.sample(others, min(n_neg, len(others))) {
        edition = str(h.get("_pub") or "NL");
        try {
            text = ad.detail_text(edition, str(h.get("op")));
        } except Exception {
            text = "";
        }
        write(out_dir, ad, h, text, "random sample");
    }
    print(f"kept {kept} term matches and {min(n_neg, len(others))} random negatives from {len(others) + kept} norms");
}
