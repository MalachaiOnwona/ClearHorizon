"""Every source ClearHorizon watches. To add one, see ADAPTERS.md."""
import from core.adapters.base { SourceAdapter }
import from core.adapters.mef { MefBudgetAdapter }

def all_adapters -> dict[str, SourceAdapter] {
    ads: list[SourceAdapter] = [MefBudgetAdapter()];
    return {a.key: a for a in ads};
}
