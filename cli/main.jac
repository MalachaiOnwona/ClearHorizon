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

glob PROG: str = "clearhorizon";

obj Invocation {
    has command: str = "",
        target: str = "",
        as_of: str = "",
        out: str = "",
        cycle: str = "",
        as_json: bool = False;
}

def build_parser -> argparse.ArgumentParser {
    parser = argparse.ArgumentParser(
        prog=PROG,
        description="Alerts for Peruvian budget and policy changes. Commands run in-process on this machine."
    );
    parser.add_argument("--json", dest="as_json", action="store_true", help="machine-readable output");
    commands = parser.add_subparsers(dest="command", metavar="<command>", required=True);
    bt = commands.add_parser("backtest", help="replay recorded official documents and check the scholarship case (BACKTEST_RULES.md)");
    bt.add_argument("--cycle", `default="", help="fy2026 or fy2025-control (default: both)");
    rec = commands.add_parser("record", help="fetch a live source once and save what it returns as fixtures");
    rec.add_argument("target", help="source key, e.g. mef-budget");
    rec.add_argument("--as-of", dest="as_of", `default="", help="simulated date YYYY-MM-DD (default: today)");
    rec.add_argument("--out", `default="", help="output directory (default: fixtures/<source>)");
    commands.add_parser("sources", help="list the sources and their adapters");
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
    warn(f"{PROG}: unknown command {inv.command}");
    return EXIT_USAGE;
}

def main(argv: list[str]) -> int {
    return dispatch(parse_args(argv));
}

with entry:__main__ {
    sys.`exit(main(sys.argv[1:]));
}
