import from core.api { GraphNode, GraphEdge }

"""The commons graph drawn left to right, the way the walker reads it:

    core ▸ user ▸ topic ▸ sources ▸ documents ▸ alert ▸ next steps

and a walker token that glides to whichever node the live stream says it just entered."""
glob COLS: dict[str, int] = {
         "root": 0,
         "user": 1,
         "topic": 2,
         "source": 3,
         "document": 4,
         "alert": 5,
         "step": 6
     },
     COL_TITLES: list[str] = [
         "Start",
         "Your plan",
         "What you track",
         "Official sources",
         "Documents",
         "Alert",
         "What you can do"
     ],
     GAP_X: int = 196,
     GAP_Y: int = 60,
     BOX_W: int = 166,
     BOX_H: int = 46,
     PAD_X: int = 96,
     TOP: int = 64;

def clip(s: str, n: int) -> str {
    if not s {
        return "";
    }
    return s if len(s) <= n else s[:n - 1] + "…";
}

"""Centre of every node, by column (node type) and order of arrival."""
def layout(nodes: list[GraphNode]) -> dict[str, any] {
    counts: list[int] = [0, 0, 0, 0, 0, 0, 0];
    for n in nodes {
        c = COLS[n.ntype] if n.ntype in COLS else 0;
        counts[c] = counts[c] + 1;
    }
    tallest = max(counts) if counts else 1;
    height = max(380, tallest * GAP_Y + TOP + 30);
    seen: list[int] = [0, 0, 0, 0, 0, 0, 0];
    pos: dict[str, any] = {};
    for n in nodes {
        c = COLS[n.ntype] if n.ntype in COLS else 0;
        i = seen[c];
        seen[c] = i + 1;
        span = counts[c] * GAP_Y;
        y0 = TOP + (height - TOP - 20 - span) / 2;
        pos[n.id] = {"x": PAD_X + c * GAP_X, "y": y0 + i * GAP_Y + GAP_Y / 2};
    }
    pos["__h"] = height;
    return pos;
}

def edge_path(a: any, b: any, back: bool) -> str {
    if back {
        lift = 26;
        return (
            "M " + str(a["x"]) + " " + str(a["y"] - BOX_H / 2) + " C " + str(a["x"]) + " " + str(lift) + ", "
            + str(b["x"]) + " " + str(lift) + ", " + str(b["x"]) + " " + str(b["y"] - BOX_H / 2)
        );
    }
    x1 = a["x"] + BOX_W / 2;
    x2 = b["x"] - BOX_W / 2;
    mid = (x1 + x2) / 2;
    return (
        "M " + str(x1) + " " + str(a["y"]) + " C " + str(mid) + " " + str(a["y"]) + ", " + str(mid) + " "
        + str(b["y"]) + ", " + str(x2) + " " + str(b["y"])
    );
}

def node_class(n: GraphNode, current: str, visited: list[str], skipped: list[str]) -> str {
    cls = "gnode t-" + n.ntype;
    if n.status {
        cls = cls + " s-" + n.status;
    }
    if n.done {
        cls = cls + " is-done";
    }
    if n.id == current {
        cls = cls + " is-current";
    } elif n.id in skipped {
        cls = cls + " is-skipped";
    } elif n.id in visited {
        cls = cls + " is-visited";
    }
    return cls;
}

def:pub WalkerGraph(
    nodes: list[GraphNode],
    edges: list[GraphEdge],
    current: str,
    visited: list[str],
    skipped: list[str],
    hot: list[str],
    running: bool
) -> JsxElement {
    pos = layout(nodes);
    height = pos["__h"];
    width = PAD_X * 2 + 6 * GAP_X;
    here = pos[current] if current and current in pos else None;
    token_style = (
        {"transform": "translate(" + str(here["x"] - BOX_W / 2 + 4) + "px, " + str(here["y"] - BOX_H / 2 + 4) + "px)", "opacity": 1}
        if here
        else {"transform": "translate(" + str(PAD_X - BOX_W / 2 + 4) + "px, " + str(TOP) + "px)", "opacity": 0}
    );
    <div className="graph-wrap">
        <svg
            className={"walker-graph" + (" is-running" if running else "")}
            viewBox={"0 0 " + str(width) + " " + str(height)}
            role="img"
            aria-label="Map of the check: your plan, what you track, the official sources, documents read and any alert"
        >
            {for (i, title) in enumerate(COL_TITLES) {
                <text
                    key={"col-" + str(i)}
                    className="col-title"
                    x={PAD_X + i * GAP_X}
                    y={TOP - 30}
                    textAnchor="middle"
                >
                    {title}
                </text>
            }}
            {for e in edges {
                if e.src in pos and e.dst in pos {
                    key = e.src + ">" + e.dst;
                    <path
                        key={key}
                        className={"gedge k-" + e.kind + (" is-hot" if key in hot else "")}
                        d={edge_path(pos[e.src], pos[e.dst], e.kind == "Notifies")}
                    />
                }
            }}
            {for n in nodes {
                p = pos[n.id];
                <g key={n.id} className={node_class(n, current, visited, skipped)}>
                    <title>{n.label + " - " + n.sub}</title>
                    <rect
                        x={p["x"] - BOX_W / 2}
                        y={p["y"] - BOX_H / 2}
                        width={BOX_W}
                        height={BOX_H}
                        rx={11}
                    />
                    <text className="glabel" x={p["x"] - BOX_W / 2 + 12} y={p["y"] - 3}>
                        {clip(n.label, 24)}
                    </text>
                    <text className="gsub" x={p["x"] - BOX_W / 2 + 12} y={p["y"] + 13}>
                        {clip(n.sub, 27)}
                    </text>
                </g>
            }}
            <g className="walker-token" style={token_style}>
                <circle className="token-halo" cx={0} cy={0} r={15}/>
                <circle className="token-core" cx={0} cy={0} r={7}/>
            </g>
        </svg>
    </div>
}
