import from core.native.ClearHorizonMobile { ClearHorizonMobile }

"""The phone app, live, inside a phone frame (react-native-web). It talks to the same
server, so a check started on the phone shows up on every open web page too."""
def PhoneFrame(children: any = None) -> JsxElement {
    <div className="handset">
        <div className="handset-screen">{children}</div>
    </div>
}

def:pub MobilePreview -> JsxElement {
    <div className="page phone-page">
        <div className="phone-copy">
            <h1>ClearHorizon on your phone</h1>
            <p className="lead">
                The phone app shows the same information as this website. Try it right here: anything you do on the
                phone also shows up on the website, and the other way round.
            </p>
            <ul className="phone-points">
                <li><strong>Check</strong>: play the 2024 example and follow each step as it happens.</li>
                <li><strong>Alert</strong>: your latest alert, with the budget comparison and official sources.</li>
                <li><strong>To-do</strong>: the next steps you can take, ticked off as you go.</li>
            </ul>
            <details className="more">
                <summary>For developers: run it on a real phone</summary>
                <p className="muted small">
                    <code>jac run --dev mobile</code> opens a browser preview; with Expo Go on the same network use
                    <code>JAC_SERVE_HOST=0.0.0.0 jac run --dev --platform auto mobile</code>.
                </p>
            </details>
        </div>
        <PhoneFrame>
            <ClearHorizonMobile/>
        </PhoneFrame>
    </div>
}
