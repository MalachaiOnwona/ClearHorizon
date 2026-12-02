import from "@jac/mobui" { StyleSheet }

obj Colors {
    has bg: str = "#f8f5ef",
        surface: str = "#ffffff",
        raised: str = "#f1ece3",
        line: str = "#e3dccf",
        text: str = "#1c2230",
        muted: str = "#5f6676",
        accent: str = "#1f3a60",
        accent_ink: str = "#ffffff",
        sun: str = "#e0892f",
        sun_ink: str = "#8f4a0c",
        bar: str = "#857f73",
        critical: str = "#b3261e",
        warning: str = "#8a5000",
        heads: str = "#22609a",
        clear: str = "#2c7048";
}

glob:pub C: Colors = Colors();

glob:pub styles: any = StyleSheet.create(
         {
             "screen": {"flex": 1, "backgroundColor": C.bg},
             "header": {"paddingTop": 34, "paddingHorizontal": 18, "paddingBottom": 12, "gap": 2},
             "brand": {"color": C.sun_ink, "fontSize": 14, "fontWeight": "700"},
             "title": {"color": C.text, "fontSize": 23, "fontWeight": "700", "fontFamily": "Georgia, serif"},
             "muted": {"color": C.muted, "fontSize": 14, "lineHeight": 20},
             "body": {"paddingHorizontal": 16, "paddingBottom": 24, "gap": 12},
             "card": {"backgroundColor": C.surface, "borderRadius": 18, "padding": 16, "gap": 8, "borderWidth": 1, "borderColor": C.line},
             "row": {"flexDirection": "row", "alignItems": "center", "gap": 8},
             "wrap": {"flexDirection": "row", "flexWrap": "wrap", "gap": 6},
             "chip": {"paddingVertical": 7, "paddingHorizontal": 13, "borderRadius": 999, "borderWidth": 2, "borderColor": C.line},
             "chipOn": {"backgroundColor": C.accent, "borderColor": C.accent},
             "chipText": {"color": C.text, "fontSize": 13, "fontWeight": "700"},
             "chipTextOn": {"color": C.accent_ink},
             "button": {"backgroundColor": C.accent, "borderRadius": 999, "paddingVertical": 14, "alignItems": "center"},
             "buttonOff": {"opacity": 0.55},
             "buttonText": {"color": C.accent_ink, "fontSize": 15, "fontWeight": "700"},
             "h2": {"color": C.text, "fontSize": 17, "fontWeight": "700"},
             "text": {"color": C.text, "fontSize": 15, "lineHeight": 22},
             "small": {"color": C.muted, "fontSize": 13},
             "pill": {"alignSelf": "flex-start", "paddingVertical": 3, "paddingHorizontal": 9, "borderRadius": 999},
             "pillText": {"fontSize": 13, "fontWeight": "700"},
             "trailItem": {"flexDirection": "row", "gap": 10, "alignItems": "flex-start"},
             "rail": {"width": 14, "alignItems": "center"},
             "dot": {"width": 10, "height": 10, "borderRadius": 5, "marginTop": 5, "backgroundColor": C.line},
             "dotNow": {"backgroundColor": C.sun_ink, "width": 14, "height": 14, "borderRadius": 7, "marginTop": 3},
             "stem": {"width": 2, "flex": 1, "minHeight": 14, "backgroundColor": C.line},
             "trailText": {"flex": 1, "color": C.text, "fontSize": 13, "lineHeight": 18, "paddingBottom": 8},
             "trailDim": {"color": C.muted},
             "track": {"height": 8, "borderRadius": 4, "backgroundColor": C.raised, "flex": 1, "overflow": "hidden"},
             "tabbar": {"flexDirection": "row", "borderTopWidth": 1, "borderTopColor": C.line, "backgroundColor": C.surface, "paddingBottom": 16},
             "tab": {"flex": 1, "alignItems": "center", "paddingVertical": 10, "gap": 2},
             "tabText": {"color": C.muted, "fontSize": 12, "fontWeight": "600"},
             "tabTextOn": {"color": C.accent},
             "check": {"width": 24, "height": 24, "borderRadius": 7, "borderWidth": 2, "borderColor": C.accent, "alignItems": "center", "justifyContent": "center"},
             "checkOn": {"backgroundColor": C.clear, "borderColor": C.clear}
         }
     );
