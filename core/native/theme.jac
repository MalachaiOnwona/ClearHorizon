import from "@jac/mobui" { StyleSheet }

obj Colors {
    has bg: str = "#0b1414",
        surface: str = "#122020",
        raised: str = "#183030",
        line: str = "#24413f",
        text: str = "#e6f1ef",
        muted: str = "#8fa9a5",
        accent: str = "#2dd4bf",
        accent_ink: str = "#04201c",
        critical: str = "#f87171",
        warning: str = "#fbbf24",
        clear: str = "#4ade80";
}

glob:pub C: Colors = Colors();

glob:pub styles: any = StyleSheet.create(
         {
             "screen": {"flex": 1, "backgroundColor": C.bg},
             "header": {"paddingTop": 34, "paddingHorizontal": 18, "paddingBottom": 12, "gap": 2},
             "brand": {"color": C.accent, "fontSize": 13, "fontWeight": "700", "letterSpacing": 1},
             "title": {"color": C.text, "fontSize": 21, "fontWeight": "700"},
             "muted": {"color": C.muted, "fontSize": 13, "lineHeight": 18},
             "body": {"paddingHorizontal": 16, "paddingBottom": 24, "gap": 12},
             "card": {"backgroundColor": C.surface, "borderRadius": 16, "padding": 14, "gap": 8, "borderWidth": 1, "borderColor": C.line},
             "row": {"flexDirection": "row", "alignItems": "center", "gap": 8},
             "wrap": {"flexDirection": "row", "flexWrap": "wrap", "gap": 6},
             "chip": {"paddingVertical": 6, "paddingHorizontal": 11, "borderRadius": 999, "borderWidth": 1, "borderColor": C.line},
             "chipOn": {"backgroundColor": C.accent, "borderColor": C.accent},
             "chipText": {"color": C.text, "fontSize": 12, "fontWeight": "600"},
             "chipTextOn": {"color": C.accent_ink},
             "button": {"backgroundColor": C.accent, "borderRadius": 12, "paddingVertical": 12, "alignItems": "center"},
             "buttonOff": {"opacity": 0.55},
             "buttonText": {"color": C.accent_ink, "fontSize": 15, "fontWeight": "700"},
             "h2": {"color": C.text, "fontSize": 16, "fontWeight": "700"},
             "text": {"color": C.text, "fontSize": 14, "lineHeight": 20},
             "small": {"color": C.muted, "fontSize": 12},
             "pill": {"alignSelf": "flex-start", "paddingVertical": 3, "paddingHorizontal": 9, "borderRadius": 999},
             "pillText": {"fontSize": 11, "fontWeight": "800", "letterSpacing": 0.6},
             "trailItem": {"flexDirection": "row", "gap": 10, "alignItems": "flex-start"},
             "rail": {"width": 14, "alignItems": "center"},
             "dot": {"width": 10, "height": 10, "borderRadius": 5, "marginTop": 5, "backgroundColor": C.line},
             "dotNow": {"backgroundColor": C.accent, "width": 14, "height": 14, "borderRadius": 7, "marginTop": 3},
             "stem": {"width": 2, "flex": 1, "minHeight": 14, "backgroundColor": C.line},
             "trailText": {"flex": 1, "color": C.text, "fontSize": 13, "lineHeight": 18, "paddingBottom": 8},
             "trailDim": {"color": C.muted},
             "track": {"height": 8, "borderRadius": 4, "backgroundColor": C.raised, "flex": 1, "overflow": "hidden"},
             "tabbar": {"flexDirection": "row", "borderTopWidth": 1, "borderTopColor": C.line, "backgroundColor": C.surface, "paddingBottom": 16},
             "tab": {"flex": 1, "alignItems": "center", "paddingVertical": 10, "gap": 2},
             "tabText": {"color": C.muted, "fontSize": 12, "fontWeight": "600"},
             "tabTextOn": {"color": C.accent},
             "check": {"width": 22, "height": 22, "borderRadius": 6, "borderWidth": 2, "borderColor": C.accent, "alignItems": "center", "justifyContent": "center"},
             "checkOn": {"backgroundColor": C.accent}
         }
     );
