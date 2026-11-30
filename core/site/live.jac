"""Browser side of the live bus (diffwalker's core/site/live.jac without accounts):
one SSE connection per tab to `/function/live`, fanned out to subscribers."""
glob NL: str = chr(10),
     _seq: list[int] = [0],
     _started: list[bool] = [False],
     _listeners: list[any] = [],
     _status: list[str] = ["connecting"];

def:pub live_status -> str {
    return _status[0];
}

"""Subscribe to every live event; returns the unsubscribe function."""
def:pub on_live(handler: any) -> any {
    _listeners.append(handler);
    return lambda {
        if handler in _listeners {
            _listeners.remove(handler);
        }
    };
}

def _dispatch(evt: any) {
    if evt.seq and evt.seq > _seq[0] {
        _seq[0] = evt.seq;
    }
    for fn in list(_listeners) {
        try {
            fn.call(None, evt);
        } except Exception as e {
            console.error("[live] handler", e);
        }
    }
}

async def read_sse(url: str, body: any, on_frame: any) -> bool {
    resp = await fetch(
        url,
        {
            "method": "POST",
            "headers": {"Content-Type": "application/json"},
            "body": JSON.stringify(body)
        }
    );
    if not resp.ok or not resp.body {
        return False;
    }
    reader = resp.body.getReader();
    decoder = new(TextDecoder);
    buf = "";
    feeding = True;
    while feeding {
        part = await reader.read();
        if part.done {
            feeding = False;
            continue;
        }
        buf = buf + decoder.decode(part.value, {"stream": True});
        frames = buf.split(NL + NL);
        buf = frames.pop();
        for frame in frames {
            if frame.startswith("event:") {
                continue;
            }
            for line in frame.split(NL) {
                if line.startswith("data: ") {
                    try {
                        on_frame.call(None, JSON.parse(line[6:]));
                    } except Exception as e {
                        console.error("[sse] frame", e);
                    }
                }
            }
        }
    }
    return True;
}

"""Hold the live stream open for the life of the tab, reconnecting after drops."""
async def:pub start_live {
    if _started[0] {
        return;
    }
    _started[0] = True;
    while True {
        try {
            _status[0] = "live";
            _dispatch({"kind": "status", "status": "live"});
            await read_sse("/function/live", {"after": max(0, _seq[0])}, _dispatch);
        } except Exception as e {
            console.warn("[live] reconnecting", e);
        }
        _status[0] = "reconnecting";
        _dispatch({"kind": "status", "status": "reconnecting"});
        await new(Promise, lambda (resolve: any) { setTimeout(resolve, 1500); });
    }
}
