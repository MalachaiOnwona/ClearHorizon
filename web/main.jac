"""ClearHorizon web app: the server (every endpoint in core/api.jac and the six-hourly
@schedule monitor in core/monitor.jac) plus the browser UI routed from web/pages."""
import "../core/site/styles/app.css";
import from core.api { live, snapshot, start_scan }
import from core.monitor { AutonomousMonitor }

def:pub app(children: any) -> JsxElement {
    return <>{children}</>;
}
