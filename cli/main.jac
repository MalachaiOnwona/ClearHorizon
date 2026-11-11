import argparse;
import sys;
import from core.env { load_env }
import from core.graph { all_alerts, alert_steps, scan_runs }
import from core.analysis { llm_ready }
import from core.live { tap }
import from core.monitor { ensure_seed, reset_replay, run_scan }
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

def show_alerts -> int {
    alerts = all_alerts();
    if not alerts {
        print("No alerts. Run `jac run cli -- scan --as-of 2024-09-05`.");
        return 0;
    }
    for a in alerts {
        print(paint("1;31" if a.severity == "critical" else "1;33", a.severity.upper()) + "  " + paint("1", a.headline));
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
        description="Early-warning civic monitor. Replays the Anthony case through the HorizonScan walker."
    );
    sub = parser.add_subparsers(dest="command", metavar="<command>", required=True);
    scan = sub.add_parser("scan", help="walk the graph once and print every step");
    scan.add_argument("--as-of", dest="as_of", `default="", help="replay date (YYYY-MM-DD); default today");
    scan.add_argument("--pace", `type=float, `default=0.0, help="pause per node, seconds");
    scan.add_argument("--no-llm", dest="no_llm", action="store_true", help="rules only, no model calls");
    sub.add_parser("alerts", help="list alerts and their next steps");
    sub.add_parser("reset", help="clear alerts and scan history for a fresh replay");
    sub.add_parser("replay", help="list the replay dates");
    ns = parser.parse_args(argv);
    ensure_seed();
    if ns.command == "scan" {
        tap(print_step);
        print(paint("1", "ClearHorizon scan") + "  as of " + (ns.as_of or "today") + "  model: " + ("on" if llm_ready() and not ns.no_llm else "off (rules)"));
        rid = run_scan("cli", ns.as_of, ns.pace, not ns.no_llm);
        return 0 if rid else 1;
    }
    if ns.command == "alerts" {
        return show_alerts();
    }
    if ns.command == "reset" {
        print("removed " + str(reset_replay()) + " alerts, steps and runs");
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
