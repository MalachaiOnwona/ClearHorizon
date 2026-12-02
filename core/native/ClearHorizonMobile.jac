import from "react" { useEffect }
import from "@jac/mobui" { View, Text, Pressable, ScrollView, ActivityIndicator }
import from core.api {
    Snapshot,
    AlertView,
    snapshot,
    start_scan,
    set_step_done,
    events_since
}
import from core.native.theme { C, styles }

"""ClearHorizon on the phone (mobUI: React Native, and react-native-web when embedded in
the web app's /mobile page). Same server, same graph: a scan started here animates in
every open browser, and an autonomous scan shows up here as it walks."""
glob TABS: list[dict[str, str]] = [
         {"key": "walk", "label": "Check", "glyph": "◎"},
         {"key": "alert", "label": "Alert", "glyph": "!"},
         {"key": "plan", "label": "To-do", "glyph": "✓"}
     ],
     SEV_LABEL: dict[str, str] = {
         "critical": "! Act now",
         "warning": "▲ Take a look",
         "watch": "i Heads up",
         "clear": "✓ No threat found",
         "none": "✓ No threat found"
     },
     STEP_KIND: dict[str, str] = {
         "legal": "Your rights",
         "advocacy": "Speak up",
         "backup_funding": "Backup money",
         "plan": "Plan B"
     },
     TYPE_GLYPH: dict[str, str] = {
         "root": "◎",
         "user": "☺",
         "topic": "◆",
         "source": "▣",
         "document": "▤",
         "alert": "⚠",
         "step": "➜"
     };

def sev_color(sev: str) -> str {
    if sev == "critical" {
        return C.critical;
    }
    if sev == "warning" {
        return C.warning;
    }
    if sev == "watch" {
        return C.heads;
    }
    return C.clear;
}

def sev_label(sev: str) -> str {
    return SEV_LABEL[sev] if sev in SEV_LABEL else "Not checked yet";
}

"""Server step text with developer words swapped for plain ones."""
def plain(s: str) -> str {
    return s.replace("(by llm)", "(AI)").replace("by llm", "by AI").replace("Budget diff: ", "").replace("Text rules: ", "").replace("Next step: ", "").replace("FY", "");
}

def money(x: float) -> str {
    if x >= 1000000 {
        return "S/ " + str(round(x / 1000000, 1)) + "M";
    }
    return "S/ " + str(int(x));
}

def Pill(label: str, tone: str) -> JsxElement {
    <View style={[styles.pill, {"backgroundColor": tone + "2a"}]}>
        <Text style={[styles.pillText, {"color": tone}]}>{label}</Text>
    </View>
}

def AlertBody(a: AlertView) -> JsxElement {
    base = max(a.baseline_amount, 1.0);
    cur = str(max(2.0, min(100.0, a.current_amount / base * 100.0))) + "%";
    <View style={styles.card}>
        <Pill label={sev_label(a.severity)} tone={sev_color(a.severity)}/>
        <Text style={styles.h2}>{a.headline}</Text>
        {(<Text style={[styles.text, {"color": C.sky_ink, "fontWeight": "700"}]}>{str(a.lead_days) + " days of warning before your key date"}</Text>) if a.lead_days > 0 else <View/>}
        <Text style={styles.text}>{plain(a.summary)}</Text>
        {(
            <View style={{"gap": 6, "marginTop": 4}}>
                <View style={styles.row}>
                    <Text style={[styles.small, {"width": 52}]}>{str(a.baseline_year)}</Text>
                    <View style={styles.track}><View style={{"height": 8, "width": "100%", "backgroundColor": C.bar}}/></View>
                    <Text style={[styles.small, {"width": 64, "textAlign": "right"}]}>{money(a.baseline_amount)}</Text>
                </View>
                <View style={styles.row}>
                    <Text style={[styles.small, {"width": 52}]}>{str(a.current_year)}</Text>
                    <View style={styles.track}><View style={{"height": 8, "width": cur, "backgroundColor": sev_color(a.severity)}}/></View>
                    <Text style={[styles.small, {"width": 64, "textAlign": "right"}]}>{money(a.current_amount)}</Text>
                </View>
            </View>
        ) if a.baseline_amount > 0 else <View/>}
        <Text style={styles.small}>{"Found in a check of " + a.as_of + " · " + ("explained by AI" if a.analyzed_by == "llm" else "built-in rules") + " · Sources: " + ", ".join(a.source_refs)}</Text>
    </View>
}

def:pub ClearHorizonMobile -> JsxElement {
    has tab: str = "walk",
        snap: Snapshot | None = None,
        trail: list[any] = [],
        cursor: int = 0,
        running: bool = False,
        as_of: str = "2024-09-05",
        message: str = "";

    async def reload {
        try {
            fresh = await snapshot(int(Date.now()));
            snap = fresh;
            if cursor == 0 {
                cursor = fresh.seq;
            }
            running = running or bool(fresh.running);
            message = "";
        } except Exception {
            message = "We can't reach the ClearHorizon server right now.";
        }
    }

    async def poll {
        if not snap {
            return;
        }
        try {
            batch = await events_since(cursor, int(Date.now()));
            finished = False;
            for e in batch {
                cursor = e["seq"];
                kind = e["kind"];
                if kind == "scan_started" {
                    running = True;
                    trail = [{"id": "s" + str(e["seq"]), "type": "root", "text": ("Automatic check started" if e["data"]["trigger"] == "schedule" else "Check started") + (" · as published by " + e["data"]["as_of"] if e["data"]["as_of"] else ""), "dim": False}];
                } elif kind == "step" {
                    d = e["data"];
                    trail = [{"id": "e" + str(e["seq"]), "type": d["node"]["type"], "text": plain(d["message"]), "dim": d["phase"] == "skip"}] + trail[:60];
                } elif kind == "scan_done" {
                    running = False;
                    finished = True;
                } elif kind == "reset" {
                    trail = [];
                    finished = True;
                }
            }
            if finished {
                await reload();
            }
        } except Exception {
            message = "Connection lost. Trying again…";
        }
    }

    async can with entry {
        await reload();
    }

    useEffect(
        lambda {
            timer = setInterval(lambda { poll(); }, 800);
            return lambda { clearInterval(timer); };
        },
        []
    );

    async def run {
        if running {
            return;
        }
        running = True;
        tab = "walk";
        res = await start_scan(as_of, 0.6, True);
        if res.status == "busy" {
            message = "A check is already running. Showing that one.";
        }
    }

    async def toggle(step_id: str, done: bool) {
        await set_step_done(step_id, done);
        await reload();
    }

    alert: AlertView | None = snap.alerts[0] if snap and snap.alerts else None;
    now_id = trail[0]["id"] if trail else "";

    <View style={styles.screen}>
        <View style={styles.header}>
            <Text style={styles.brand}>ClearHorizon</Text>
            <Text style={styles.title}>{"Hi " + (snap.person.name if snap else "") + ","}</Text>
            <Text style={styles.muted}>{(snap.topics[0].title + " · " + sev_label(snap.topics[0].status)) if snap and snap.topics else "Loading…"}</Text>
        </View>
        <ScrollView style={{"flex": 1}} contentContainerStyle={styles.body}>
            {(<Text style={[styles.small, {"color": C.warning}]}>{message}</Text>) if message else <View/>}
            {(
                <View style={{"gap": 12}}>
                    <View style={styles.card}>
                        <Text style={styles.h2}>The 2024 example</Text>
                        <Text style={styles.muted}>Pick a moment and see what was published by then.</Text>
                        <View style={styles.wrap}>
                            {[
                                <Pressable
                                    key={"p-" + p.label}
                                    style={[styles.chip, styles.chipOn if p.as_of == as_of else {}]}
                                    onPress={lambda { as_of = p.as_of; }}
                                >
                                    <Text style={[styles.chipText, styles.chipTextOn if p.as_of == as_of else {}]}>{p.label}</Text>
                                </Pressable>
                                for p in (snap.replay if snap else [])
                            ]}
                        </View>
                        <Pressable style={[styles.button, styles.buttonOff if running else {}]} onPress={run}>
                            {(
                                <View style={styles.row}>
                                    <ActivityIndicator color={C.accent_ink}/>
                                    <Text style={styles.buttonText}>Checking…</Text>
                                </View>
                            ) if running else <Text style={styles.buttonText}>Run the example</Text>}
                        </Pressable>
                        <Text style={styles.small}>We also check automatically every 6 hours.</Text>
                    </View>
                    <View style={styles.card}>
                        <Text style={styles.h2}>What we checked</Text>
                        {(<Text style={styles.muted}>Each step shows up here as it happens, whether the check started on this phone or the website.</Text>) if not trail else <View/>}
                        {[
                            <View key={t["id"]} style={styles.trailItem}>
                                <View style={styles.rail}>
                                    <View style={[styles.dot, styles.dotNow if t["id"] == now_id else {}]}/>
                                    <View style={styles.stem}/>
                                </View>
                                <Text style={[styles.trailText, styles.trailDim if t["dim"] else {}]}>{(TYPE_GLYPH[t["type"]] if t["type"] in TYPE_GLYPH else "·") + "  " + t["text"]}</Text>
                            </View>
                            for t in trail
                        ]}
                    </View>
                </View>
            ) if tab == "walk" else <View/>}
            {(
                (<AlertBody a={alert}/>) if alert else (
                    <View style={styles.card}>
                        <Text style={styles.h2}>No alert yet</Text>
                        <Text style={styles.muted}>Nothing threatens the plan so far. Try "Sep 2024" on the Check tab.</Text>
                    </View>
                )
            ) if tab == "alert" else <View/>}
            {(
                <View style={{"gap": 10}}>
                    {(<Text style={styles.muted}>Things you can do will appear here when there's an alert.</Text>) if not alert or not alert.steps else <View/>}
                    {[
                        <Pressable key={s.id} style={styles.card} onPress={lambda { toggle(s.id, not s.done); }}>
                            <View style={styles.row}>
                                <View style={[styles.check, styles.checkOn if s.done else {}]}>
                                    <Text style={{"color": "#ffffff", "fontWeight": "800"}}>{"✓" if s.done else ""}</Text>
                                </View>
                                <Text style={[styles.small, {"color": C.sky_ink, "flex": 1, "fontWeight": "700"}]}>{(STEP_KIND[s.kind] if s.kind in STEP_KIND else s.kind.replace("_", " ")) + " · " + s.when}</Text>
                            </View>
                            <Text style={[styles.h2, {"fontSize": 15}]}>{s.title}</Text>
                            <Text style={styles.muted}>{s.detail}</Text>
                        </Pressable>
                        for s in (alert.steps if alert else [])
                    ]}
                </View>
            ) if tab == "plan" else <View/>}
        </ScrollView>
        <View style={styles.tabbar}>
            {[
                <Pressable key={t["key"]} style={styles.tab} onPress={lambda { tab = t["key"]; }}>
                    <Text style={[styles.tabText, styles.tabTextOn if tab == t["key"] else {}, {"fontSize": 16}]}>{t["glyph"]}</Text>
                    <Text style={[styles.tabText, styles.tabTextOn if tab == t["key"] else {}]}>{t["label"]}</Text>
                </Pressable>
                for t in TABS
            ]}
        </View>
    </View>
}
