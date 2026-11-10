"""Every source ClearHorizon watches. To add one, see ADAPTERS.md."""
import from core.adapters.base { SourceAdapter }
import from core.adapters.mef { MefBudgetAdapter }
import from core.adapters.elperuano { ElPeruanoAdapter }
import from core.adapters.congreso { CongresoAdapter }
import from core.topics { TOPICS }

"""Words that make the gazette adapter read a norm's full text (not just its summary)."""
def detail_terms -> list[str] {
    terms: list[str] = ["Ministerio de Educación", "Ministerio de Educacion", "EDUCACION"];
    for t in TOPICS {
        terms.extend(t.keywords);
    }
    return sorted(set(terms));
}

def all_adapters -> dict[str, SourceAdapter] {
    ads: list[SourceAdapter] = [
        MefBudgetAdapter(),
        ElPeruanoAdapter(detail_terms=detail_terms()),
        CongresoAdapter()
    ];
    return {a.key: a for a in ads};
}
