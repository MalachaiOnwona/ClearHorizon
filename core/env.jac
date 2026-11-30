import os;

glob PROJECT_DIR: str = os.path.dirname(
         os.path.dirname(os.path.abspath(__file__))
     );

"""Read KEY=value lines from the project's .env (gitignored) without overriding the environment."""
def load_env -> int {
    path = os.path.join(PROJECT_DIR, ".env");
    loaded = 0;
    if not os.path.isfile(path) {
        return loaded;
    }
    with open(path, "r") as fh {
        for raw in fh.read().split("\n") {
            line = raw.strip();
            if not line or line.startswith("#") or "=" not in line {
                continue;
            }
            (key, value) = line.split("=", 1);
            if key.strip() and not os.environ.get(key.strip()) {
                os.environ[key.strip()] = value.strip().strip("\"'");
                loaded += 1;
            }
        }
    }
    return loaded;
}

with entry {
    load_env();
    # A scan writes its ScanRun first and then commits alerts after model calls.
    # Jac's optimistic read-only unit tier could replay a long writer from the top
    # (every model call and every streamed step again); like diffwalker, opt out.
    os.environ.setdefault("JAC_DB_RO_UNITS", "0");
}
