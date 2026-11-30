import threading;
import time;

"""In-process event log behind the `live` stream (diffwalker's core/live.jac, minus the
per-user split: ClearHorizon's graph is the public commons, so every screen sees every
scan, including the autonomous ones the scheduler starts).

The log lives in this process, which is why jac.toml pins `[serve.workers] count = 1`.
A walker calls `emit` as it enters each node; every open browser tab is parked in
`wait_events` and receives the step the moment it happens.
"""
glob _log: list[dict[str, any]] = [],
     _seq: list[int] = [0],
     _cond: any = threading.Condition(),
     MAX_LOG: int = 3000,
     _taps: list[Callable[[dict[str, any]], None]] = [];

"""Call `fn` with every event as it is emitted (the CLI prints steps this way)."""
def tap(fn: Callable[[dict[str, any]], None]) {
    _taps.append(fn);
}

def untap(fn: Callable[[dict[str, any]], None]) {
    if fn in _taps {
        _taps.remove(fn);
    }
}

def emit(kind: str, data: dict[str, any]) -> dict[str, any] {
    with _cond {
        _seq[0] = _seq[0] + 1;
        evt = {"seq": _seq[0], "kind": kind, "data": data, "ts": time.time()};
        _log.append(evt);
        if len(_log) > MAX_LOG {
            del _log[:len(_log) - MAX_LOG];
        }
        _cond.notify_all();
    }
    for fn in list(_taps) {
        try {
            fn(evt);
        } except Exception as e {
            print("clearhorizon: event tap failed:", e);
        }
    }
    return evt;
}

def latest_seq -> int {
    return _seq[0];
}

def events_after(after: int, limit: int = 300) -> list[dict[str, any]] {
    with _cond {
        return [e for e in _log if e["seq"] > after][:limit];
    }
}

def wait_events(after: int, timeout: float) -> list[dict[str, any]] {
    deadline = time.time() + timeout;
    with _cond {
        while True {
            fresh = [e for e in _log if e["seq"] > after];
            if fresh {
                return fresh[:300];
            }
            left = deadline - time.time();
            if left <= 0 {
                return [];
            }
            _cond.wait(left);
        }
    }
}
