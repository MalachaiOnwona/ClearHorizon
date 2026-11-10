"""Talk to a running ClearHorizon server: sign in once, then read your alerts."""
import os;
import sys;
import json;
import getpass;
import urllib.request;
import urllib.error;
import from cli.commands.common { EXIT_OK, EXIT_FAILURE, EXIT_USAGE, EXIT_UNAVAILABLE, bold, dim, red, green, yellow, teal, warn }

glob DEFAULT_SERVER: str = os.environ.get("CLEARHORIZON_URL", "http://localhost:8001");

def _token_file(server: str) -> str {
    host = server.split("://")[-1].strip("/").replace(":", "_").replace("/", "_");
    base = os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config");
    return os.path.join(base, "clearhorizon", host + ".token");
}

def saved_token(server: str) -> str {
    env = os.environ.get("CLEARHORIZON_TOKEN", "");
    if env {
        return env;
    }
    try {
        with open(_token_file(server), "r") as fh {
            return fh.read().strip();
        }
    } except Exception {
        return "";
    }
}

def post(server: str, path: str, body: dict[str, any], auth: bool = True, timeout: int = 900) -> dict[str, any] {
    headers = {"Content-Type": "application/json"};
    tok = saved_token(server) if auth else "";
    if tok {
        headers["Authorization"] = "Bearer " + tok;
    }
    req = urllib.request.Request(server.rstrip("/") + path, data=json.dumps(body).encode("utf-8"), headers=headers, method="POST");
    try {
        with urllib.request.urlopen(req, timeout=timeout) as resp {
            return json.loads(resp.read().decode("utf-8"));
        }
    } except urllib.error.HTTPError as e {
        try {
            return json.loads(e.read().decode("utf-8"));
        } except Exception {
            return {"ok": False, "error": {"code": str(e.code), "message": str(e)}};
        }
    }
}

def result(resp: dict[str, any]) -> any {
    if not resp.get("ok", False) {
        err: dict[str, any] = resp.get("error") or {};
        raise RuntimeError(f"{err.get('code', 'ERROR')}: {err.get('message', resp)}");
    }
    return (resp.get("data") or {}).get("result");
}

def run_login(server: str, email: str, register: bool) -> int {
    if not email {
        email = input("email: ").strip();
    }
    password = os.environ.get("CLEARHORIZON_PASSWORD", "") or getpass.getpass("password: ");
    try {
        if register {
            r = post(server, "/user/register", {"identities": [{"type": "email", "value": email}], "credential": {"type": "password", "password": password}}, False, 60);
            if not r.get("ok") {
                warn(red("could not register: ") + str((r.get("error") or {}).get("message", r)));
                return EXIT_FAILURE;
            }
        }
        r = post(server, "/user/login", {"identity": {"type": "email", "value": email}, "credential": {"type": "password", "password": password}}, False, 60);
    } except Exception as e {
        warn(red(f"cannot reach {server}: {e}") + dim("  (is `jac run web` running?)"));
        return EXIT_UNAVAILABLE;
    }
    tok = str(((r.get("data") or {}).get("token")) or "");
    if not tok {
        warn(red("sign-in failed: ") + str((r.get("error") or {}).get("message", "wrong email or password")));
        return EXIT_FAILURE;
    }
    path = _token_file(server);
    os.makedirs(os.path.dirname(path), exist_ok=True);
    with open(path, "w") as fh {
        fh.write(tok);
    }
    os.chmod(path, 0o600);
    post(server, "/function/me", {"name": email});
    print(green("signed in as " + email) + dim("  (token saved in " + path + ")"));
    return EXIT_OK;
}

def run_alerts(server: str, as_json: bool, unread_only: bool) -> int {
    if not saved_token(server) {
        warn(yellow("not signed in: ") + "run `jac run cli login --register` (or `login`) first");
        return EXIT_USAGE;
    }
    try {
        alerts: list[dict[str, any]] = result(post(server, "/function/list_alerts", {}));
    } except Exception as e {
        warn(red(str(e)));
        return EXIT_UNAVAILABLE;
    }
    if unread_only {
        alerts = [a for a in alerts if not a.get("read")];
    }
    if as_json {
        print(json.dumps([{k: v for (k, v) in a.items() if not k.startswith("_")} for a in alerts], indent=2, ensure_ascii=False));
        return EXIT_OK;
    }
    if not alerts {
        print(dim("no alerts yet: watch a topic (web app, Watches) and check sources"));
        return EXIT_OK;
    }
    for a in alerts {
        sev = str(a.get("severity", ""));
        tone = red if sev == "high" else (yellow if sev == "medium" else dim);
        tags = (" " + red("[funding risk]") if a.get("funding_risk") else "") + (" " + teal("[replay]") if a.get("replay") else "");
        print(tone(f"[{sev}]") + " " + bold(str(a.get("topic_name", ""))) + dim("  " + str(a.get("signal", "")) + " · " + str(a.get("published", ""))) + tags);
        print("   " + str(a.get("summary", "")));
        print("   " + teal(str(a.get("source_url", ""))));
    }
    return EXIT_OK;
}
