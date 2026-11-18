import argparse;
import sys;
import from core.env { load_env }
import from core.graph { all_alerts, all_topics, alert_steps, scan_runs, topic_sources, source_documents, Published }
import from core.analysis { llm_ready }
import from core.live { tap }
import from core.monitor { ensure_seed, reset_replay, run_scan, fetch_new_documents, purge_live_documents }
import from core.replay { REPLAY_POINTS }

"""ClearHorizon from a terminal: the same HorizonScan walker, in-process, on the local graph
(.jac/data). Each step the walker takes is printed as it happens."""
glob PROG: str = "clearhorizon",
     ESC: str = chr(27),
     ICON: dict[str, str] = {
         "root": "◎",
         "user": "☺",
         "topic": "◆",
         "source": "▣",
         "document": "▤",
         "alert": "⚠",
         "step": "➜"
     };

def paint(code: str, text: str) -> str {
    if not sys.stdout.isatty() {
        return text;
    }
    return ESC + "[" + code + "m" + text + ESC + "[0m";
}

def print_step(evt: dict[str, any]) {
    kind = evt["kind"];
    d = evt["data"];
    if kind == "step" {
        nd = d["node"];
        phase = d["phase"];
        icon = ICON.get(nd["type"], "·");
        tone = {"skip": "2", "analyze": "36", "create": "33", "deliver": "32", "clear": "32"}.get(phase, "0");
        if nd["type"] == "alert" and phase == "create" {
            tone = "1;31";
        }
        print("  " + icon + " " + paint(tone, d["message"]));
    } elif kind == "scan_done" {
        print(paint("1", "  scan " + d["run"] + " finished: " + str(d["steps"]) + " steps, " + str(len(d["alerts"])) + " alert(s), analysis by " + d["analyzed_by"]));
    } elif kind == "scan_failed" {
        print(paint("31", "  scan failed: " + d["error"]));
    }
}

"""Fetch every source's live documents into the graph now, without a scan, and show
what came in: the quickest way to check the adapters against the real channels."""
def live_fetch -> int {
    total_new = 0;
    total_found = 0;
    failures = 0;
    for t in all_topics() {
        print(paint("1", "◆ " + t.title) + "  keywords: " + ", ".join(t.keywords));
        for src in topic_sources(t) {
            print("  " + paint("1", "▣ " + src.name) + " (" + src.publisher + ")");
            rep = fetch_new_documents(src, "", t.keywords);
            for d in rep.docs {
                src +>:Published:+> d;
            }
            new_ids = [d.id for d in rep.docs];
            total_new += len(rep.docs);
            total_found += rep.found;
            for d in [x for x in source_documents(src) if x.provenance == "live"] {
                tag = paint("32", "new ") if d.id in new_ids else paint("2", "seen");
                print("    " + tag + " " + d.published + "  " + d.ref[:64] + paint("2", "  [" + d.channel + "]"));
                print("         " + paint("2", d.title[:110]));
                print("         " + paint("2", d.url));
            }
            for e in rep.errors {
                failures += 1;
                print("    " + paint("33", "! " + e));
            }
        }
    }
    print(
        paint("1", "live fetch: " + str(total_found) + " matching, " + str(total_new) + " new document(s) attached")
        + (", " + str(failures) + " channel error(s)" if failures else "")
    );
    return 0 if total_found > 0 or failures == 0 else 1;
}

"""List the documents on the graph for one provenance (replay | live)."""
def show_docs(provenance: str) -> int {
    n = 0;
    for t in all_topics() {
        for src in topic_sources(t) {
            docs = [d for d in source_documents(src) if d.provenance == provenance];
            if not docs {
                continue;
            }
            print(paint("1", "▣ " + src.name) + "  " + str(len(docs)) + " " + provenance + " document(s)");
            for d in docs {
                n += 1;
                print("    " + d.published + "  " + d.ref[:64] + ("  [" + d.channel + "]" if d.channel else ""));
                print("         " + paint("2", d.url));
            }
        }
    }
    if not n {
        print("No " + provenance + " documents on the graph." + (" Run `jac run cli -- fetch`." if provenance == "live" else ""));
    }
    return 0;
}

def show_alerts -> int {
    alerts = all_alerts();
    if not alerts {
        print("No alerts. Run `jac run cli -- scan --as-of 2024-09-05`.");
        return 0;
    }
    for a in alerts {
        print(paint("1;31" if a.severity == "critical" else "1;33", a.severity.upper()) + "  " + paint("2", "[" + a.mode + "]") + "  " + paint("1", a.headline));
        print("  as of " + a.as_of + " | " + str(a.lead_days) + " days before the call was due to open | " + a.analyzed_by);
        print("  " + a.summary);
        for e in a.evidence {
            print("   - " + e);
        }
        for u in a.source_urls {
            print("   source: " + u);
        }
        for s in alert_steps(a) {
            print("   [" + ("x" if s.done else " ") + "] " + s.title + " (" + s.kind + ", " + s.when + ")");
        }
        print("");
    }
    return 0;
}

def main(argv: list[str]) -> int {
    parser = argparse.ArgumentParser(
        prog=PROG,
        description="Early-warning civic monitor. Replays the Anthony case, or reads the live official channels, through the HorizonScan walker."
    );
    sub = parser.add_subparsers(dest="command", metavar="<command>", required=True);
    scan = sub.add_parser("scan", help="walk the graph once and print every step");
    scan.add_argument("--as-of", dest="as_of", `default="", help="replay date (YYYY-MM-DD); default today");
    scan.add_argument("--pace", `type=float, `default=0.0, help="pause per node, seconds");
    scan.add_argument("--no-llm", dest="no_llm", action="store_true", help="rules only, no model calls");
    scan.add_argument("--mode", choices=["replay", "live"], `default="replay", help="replay the 2024-25 case, or fetch and read the live official channels");
    sub.add_parser("fetch", help="fetch live documents from El Peruano, gob.pe and Congreso into the graph (no scan)");
    docs = sub.add_parser("docs", help="list the documents on the graph");
    docs.add_argument("--live", action="store_true", help="live documents instead of the replay set");
    sub.add_parser("alerts", help="list alerts and their next steps");
    reset = sub.add_parser("reset", help="clear alerts and scan history for a fresh replay");
    reset.add_argument("--live-docs", dest="live_docs", action="store_true", help="also delete every fetched live document");
    sub.add_parser("replay", help="list the replay dates");
    ns = parser.parse_args(argv);
    ensure_seed();
    if ns.command == "scan" {
        tap(print_step);
        print(paint("1", "ClearHorizon scan") + "  " + ns.mode + "  as of " + (ns.as_of or "today") + "  model: " + ("on" if llm_ready() and not ns.no_llm else "off (rules)"));
        rid = run_scan("cli", ns.as_of, ns.pace, not ns.no_llm, ns.mode);
        return 0 if rid else 1;
    }
    if ns.command == "alerts" {
        return show_alerts();
    }
    if ns.command == "fetch" {
        return live_fetch();
    }
    if ns.command == "docs" {
        return show_docs("live" if ns.live else "replay");
    }
    if ns.command == "reset" {
        print("removed " + str(reset_replay()) + " alerts, steps and runs");
        if ns.live_docs {
            print("removed " + str(purge_live_documents()) + " live documents");
        }
        return 0;
    }
    if ns.command == "replay" {
        for p in REPLAY_POINTS {
            print((p["as_of"] or "today").ljust(12) + p["label"].ljust(10) + p["note"]);
        }
        return 0;
    }
    return 2;
}

with entry:__main__ {
    load_env();
    sys.exit(main(sys.argv[1:]));
}
