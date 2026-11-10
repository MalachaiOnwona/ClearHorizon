"""ClearHorizon command line: `jac run cli <command>`."""
import argparse;
import sys;
import json;
import os;
import from core.env { PROJECT_DIR }
import from core.adapters.registry { all_adapters }
import from core.fixtures { record }
import from core.backtest { run_backtest, format_result, result_dict }
import from cli.commands.common { EXIT_OK, EXIT_FAILURE, EXIT_USAGE, bold, dim, green, red, warn }
import from cli.commands.server { DEFAULT_SERVER, run_login, run_alerts }
import from cli.commands.local { run_check, run_smoke }
import from core.topics { TOPICS }
import from core.eval { run_eval, format_report, read_labels, planned_llm_calls, EVAL_DIR }
import from core.env { llm_ready, model_name }

glob PROG: str = "clearhorizon";

obj Invocation {
    has command: str = "",
        target: str = "",
        as_of: str = "",
        out: str = "",
        cycle: str = "",
        server: str = DEFAULT_SERVER,
        email: str = "",
        register: bool = False,
        unread: bool = False,
        topic: str = "",
        llm: bool = False,
        yes: bool = False,
        as_json: bool = False;
}

def build_parser -> argparse.ArgumentParser {
    parser = argparse.ArgumentParser(
        prog=PROG,
        description="Alerts for Peruvian budget and policy changes. Commands run in-process on this machine."
    );
    parser.add_argument("--json", dest="as_json", action="store_true", help="machine-readable output");
    parser.add_argument("--server", `default=DEFAULT_SERVER, help="server API for login/alerts (default $CLEARHORIZON_URL or http://localhost:8001)");
    commands = parser.add_subparsers(dest="command", metavar="<command>", required=True);
    bt = commands.add_parser("backtest", help="replay recorded official documents and check the scholarship case (BACKTEST_RULES.md)");
    bt.add_argument("--cycle", `default="", help="fy2026 or fy2025-control (default: both)");
    rec = commands.add_parser("record", help="fetch a live source once and save what it returns as fixtures");
    rec.add_argument("target", help="source key, e.g. mef-budget");
    rec.add_argument("--as-of", dest="as_of", `default="", help="simulated date YYYY-MM-DD (default: today)");
    rec.add_argument("--out", `default="", help="output directory (default: fixtures/<source>)");
    commands.add_parser("sources", help="list the sources and their adapters");
    commands.add_parser("topics", help="list the topics you can watch");
    ck = commands.add_parser("check", help="fetch every live source once, in this process, and print the topic signals found");
    ck.add_argument("--topic", `default="", help="only show signals for this topic key");
    lg = commands.add_parser("login", help="sign in to a running server (saves a token for `alerts`)");
    lg.add_argument("--email", `default="", help="account email (prompted when omitted)");
    lg.add_argument("--register", action="store_true", help="create the account first");
    al = commands.add_parser("alerts", help="your alerts from the running server, each with its official source URL");
    al.add_argument("--unread", action="store_true", help="only unread alerts");
    ev = commands.add_parser("eval", help="accuracy of the document classifier on eval/labels.csv (verified rows only)");
    ev.add_argument("--llm", action="store_true", help="use the model classifier (costs API calls; needs --yes)");
    ev.add_argument("--yes", action="store_true", help="confirm the API calls for --llm");
    commands.add_parser("smoke-llm", help="ONE real model call on a recorded bill (cached afterwards); prints API usage");
    return parser;
}

def parse_args(argv: list[str]) -> Invocation {
    ns = build_parser().parse_args(argv);
    return Invocation(
        command=str(getattr(ns, "command", "") or ""),
        target=str(getattr(ns, "target", "") or ""),
        as_of=str(getattr(ns, "as_of", "") or ""),
        out=str(getattr(ns, "out", "") or ""),
        cycle=str(getattr(ns, "cycle", "") or ""),
        server=str(getattr(ns, "server", DEFAULT_SERVER) or DEFAULT_SERVER),
        email=str(getattr(ns, "email", "") or ""),
        register=bool(getattr(ns, "register", False)),
        unread=bool(getattr(ns, "unread", False)),
        topic=str(getattr(ns, "topic", "") or ""),
        llm=bool(getattr(ns, "llm", False)),
        yes=bool(getattr(ns, "yes", False)),
        as_json=bool(getattr(ns, "as_json", False))
    );
}

def run_backtest_cmd(inv: Invocation) -> int {
    results = run_backtest(inv.cycle);
    if not results {
        warn(red(f"{PROG}: no backtest cycle '{inv.cycle}'"));
        return EXIT_USAGE;
    }
    if inv.as_json {
        print(json.dumps([result_dict(r) for r in results], indent=2, ensure_ascii=False));
    } else {
        print(bold("ClearHorizon backtest") + dim("  replaying recorded official documents (fixtures) with a simulated clock"));
        for r in results {
            print("");
            text = format_result(r);
            print(green(text) if r.passed else text.replace(r.verdict, red(r.verdict)));
        }
        print("");
        ok = all([r.passed for r in results]);
        print(bold(green("backtest passed") if ok else red("backtest failed")));
    }
    return EXIT_OK if all([r.passed for r in results]) else EXIT_FAILURE;
}

def run_record(inv: Invocation) -> int {
    ads = all_adapters();
    ad = ads.get(inv.target);
    if ad is None {
        warn(red(f"{PROG}: unknown source '{inv.target}'") + dim("  (known: " + ", ".join(sorted(ads.keys())) + ")"));
        return EXIT_USAGE;
    }
    out = inv.out or os.path.join(PROJECT_DIR, "fixtures", inv.target);
    try {
        (written, errors) = record(ad, inv.as_of, out, f"recorded with as_of={inv.as_of or 'today'}");
    } except Exception as e {
        warn(red(f"{PROG}: {inv.target} failed: {e}"));
        return EXIT_FAILURE;
    }
    for p in written {
        print(green("wrote ") + os.path.relpath(p, PROJECT_DIR));
    }
    for e in errors {
        warn(red("source error: ") + e);
    }
    return EXIT_OK if written and not errors else EXIT_FAILURE;
}

def run_sources(inv: Invocation) -> int {
    for (key, ad) in sorted(all_adapters().items()) {
        print(bold(key) + dim(f"  [{ad.kind}]  ") + ad.name);
        print(dim("    " + ad.url));
    }
    return EXIT_OK;
}

def run_eval_cmd(inv: Invocation) -> int {
    labels = os.path.join(EVAL_DIR, "labels.csv");
    if not os.path.isfile(labels) {
        warn(red(f"{PROG}: no {os.path.relpath(labels, PROJECT_DIR)}"));
        return EXIT_USAGE;
    }
    if inv.llm {
        if not llm_ready() {
            warn(red("--llm needs ANTHROPIC_API_KEY in .env and CLEARHORIZON_LLM=on"));
            return EXIT_USAGE;
        }
        rows = [r for r in read_labels(labels) if r.verified == "yes"];
        n = planned_llm_calls(rows);
        if not inv.yes {
            print(f"--llm would send up to {n} documents to {model_name()} (cached answers are free). Re-run with --yes to proceed.");
            return EXIT_USAGE;
        }
    }
    rep = run_eval(inv.llm);
    if inv.as_json {
        print(json.dumps({"mode": rep.mode, "model": rep.model, "scored": rep.scored, "accuracy": rep.accuracy, "topic_accuracy": rep.topic_accuracy, "per_class": rep.per_class, "confusion": rep.confusion, "unverified": rep.unverified, "invalid": rep.invalid, "wrong": [{"doc_id": p.doc_id, "gold": p.gold, "pred": p.pred, "method": p.method} for p in rep.wrong], "usage": rep.usage}, indent=2));
    } else {
        print(format_report(rep));
    }
    return EXIT_OK if rep.scored and rep.accuracy >= 0.8 else EXIT_FAILURE;
}

def dispatch(inv: Invocation) -> int {
    if inv.command == "backtest" {
        return run_backtest_cmd(inv);
    }
    if inv.command == "record" {
        return run_record(inv);
    }
    if inv.command == "sources" {
        return run_sources(inv);
    }
    if inv.command == "topics" {
        for t in TOPICS {
            print(bold(t.key) + "  " + t.name);
            print(dim("    " + t.description));
        }
        return EXIT_OK;
    }
    if inv.command == "check" {
        return run_check(inv.topic, inv.as_json);
    }
    if inv.command == "login" {
        return run_login(inv.server, inv.email, inv.register);
    }
    if inv.command == "alerts" {
        return run_alerts(inv.server, inv.as_json, inv.unread);
    }
    if inv.command == "eval" {
        return run_eval_cmd(inv);
    }
    if inv.command == "smoke-llm" {
        return run_smoke(inv.as_json);
    }
    warn(f"{PROG}: unknown command {inv.command}");
    return EXIT_USAGE;
}

def main(argv: list[str]) -> int {
    return dispatch(parse_args(argv));
}

with entry:__main__ {
    sys.`exit(main(sys.argv[1:]));
}
