import from core.native.ClearHorizonMobile { ClearHorizonMobile }

"""The mobUI phone app, live, inside a phone frame (react-native-web), next to the web view
of the same graph: start a walk on the phone and the Monitor page animates it too."""
def PhoneFrame(children: any = None) -> JsxElement {
    <div className="phone">
        <div className="phone-notch"></div>
        <div className="phone-screen">{children}</div>
    </div>
}

def:pub MobilePreview -> JsxElement {
    <div className="mobile-page">
        <div className="mobile-copy">
            <p className="eyebrow">mobile app · mobUI</p>
            <h1>The same walker, in your pocket</h1>
            <p className="lede">
                This is the real <code>mobile</code> app of the workspace (React Native views, rendered here through
                react-native-web). It talks to the same server and the same graph: run the walker on the phone and every
                open Monitor page animates the walk; when the six-hourly monitor runs, its steps stream onto the phone.
            </p>
            <ul className="mobile-points">
                <li><strong>Walk</strong> - replay the case and follow the walker trail as it moves.</li>
                <li><strong>Alert</strong> - the latest warning, with the budget comparison and its sources.</li>
                <li><strong>Plan</strong> - actionable next steps you can tick off.</li>
            </ul>
            <p className="muted">Native build: <code>jac run --dev mobile</code> (Expo) or <code>jac run --dev --platform web mobile</code>.</p>
        </div>
        <PhoneFrame>
            <ClearHorizonMobile/>
        </PhoneFrame>
    </div>
}
