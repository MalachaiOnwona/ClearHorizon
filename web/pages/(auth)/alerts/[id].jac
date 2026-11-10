import from "@jac/runtime" { useParams }
import from core.site.AlertPage { AlertPage }

def:pub page -> JsxPage {
    params = useParams();
    return <AlertPage alert_id={params["id"] or ""}/>;
}
