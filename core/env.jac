"""Process environment: the project's .env, and which model the classifier uses."""
import os;
import tomllib;

glob PROJECT_DIR: str = os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
     _model: list[str] = [""];

"""Load PROJECT_DIR/.env into os.environ without overriding variables already set.
Returns how many variables it set. The values are never printed."""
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

"""The model jac.toml configures for `by llm()` ($BYLLM_DEFAULT_MODEL wins)."""
def model_name -> str {
    if not _model[0] {
        name = os.environ.get("BYLLM_DEFAULT_MODEL", "");
        if not name {
            try {
                with open(os.path.join(PROJECT_DIR, "jac.toml"), "rb") as fh {
                    cfg = tomllib.load(fh);
                }
                name = str(((cfg.get("byllm") or {}).get("model") or {}).get("default_model", ""));
            } except Exception {
                name = "";
            }
        }
        _model[0] = name or "anthropic/claude-haiku-5-5";
    }
    return _model[0];
}

"""Whether the model classifier may run: CLEARHORIZON_LLM is not off and the
configured provider has credentials."""
def llm_ready -> bool {
    if os.environ.get("CLEARHORIZON_LLM", "on").strip().lower() in ("off", "0", "false", "no") {
        return False;
    }
    m = model_name().lower();
    if m.startswith(("ollama/", "local:", "hosted_vllm/")) {
        return True;
    }
    if m.startswith("anthropic/") or m.startswith("claude") {
        return bool(os.environ.get("ANTHROPIC_API_KEY"));
    }
    if m.startswith(("gemini/", "google/")) {
        return bool(os.environ.get("GEMINI_API_KEY") or os.environ.get("GOOGLE_API_KEY"));
    }
    return bool(os.environ.get("OPENAI_API_KEY"));
}

with entry {
    load_env();
    # The pipeline is a long-running writer that commits as it goes. Jac's optimistic
    # read-only unit tier would replay a whole endpoint after its first write (same
    # setting as diffwalker; see jaseci-labs/jac#10234).
    os.environ.setdefault("JAC_DB_RO_UNITS", "0");
}
