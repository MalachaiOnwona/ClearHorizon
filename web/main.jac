import "./assets/main.css";
import core.api;
# A @schedule walker is registered only when its name is in the served entry
# module's namespace; a private walker in an imported module is not found.
import from core.api { PipelineTick }

def:pub app(children: any) -> JsxElement {
    return <>{children}</>;
}
