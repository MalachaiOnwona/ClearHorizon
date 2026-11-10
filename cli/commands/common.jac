"""Terminal helpers shared by CLI commands (same shape as diffwalker's)."""
import os;
import sys;

glob EXIT_OK: int = 0,
     EXIT_FAILURE: int = 1,
     EXIT_USAGE: int = 2,
     EXIT_UNAVAILABLE: int = 3,
     COLOR: bool = sys.stdout.isatty() and not os.environ.get("NO_COLOR");

def paint(text: str, code: str) -> str {
    return f"\033[{code}m{text}\033[0m" if COLOR else text;
}

def bold(t: str) -> str {
    return paint(t, "1");
}

def dim(t: str) -> str {
    return paint(t, "2");
}

def green(t: str) -> str {
    return paint(t, "32");
}

def red(t: str) -> str {
    return paint(t, "31");
}

def yellow(t: str) -> str {
    return paint(t, "33");
}

def teal(t: str) -> str {
    return paint(t, "36");
}

def warn(text: str) {
    print(text, file=sys.stderr);
}
