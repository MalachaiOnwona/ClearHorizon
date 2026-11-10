"""Eval: run the text classifier on the hand-labeled documents in eval/ and report
accuracy. Only rows with verified=yes count; the rest are listed, never scored.

  eval/labels.csv   one row per document (see eval/LABELING.md)
  eval/docs/*.json  the documents, recorded from official sources

The keyword baseline needs no API key. The model classifier (--llm) makes at most
one call per relevant-looking document and caches each answer by document id.
"""
import os;
import csv;
import json;
import from core.env { PROJECT_DIR, model_name, llm_ready }
import from core.adapters.base { load_fixture, ParsedDoc }
import from core.adapters.elperuano { ElPeruanoAdapter }
import from core.adapters.congreso { CongresoAdapter }
import from core.pipeline.classify { DocLabel, TopicBrief, keyword_classify, classify_text, USAGE }
import from core.topics { TOPICS }

glob EVAL_DIR: str = os.path.join(PROJECT_DIR, "eval"),
     LABELS: list[str] = [str(l.value) for l in DocLabel],
     COLUMNS: list[str] = ["doc_id", "source", "url", "title", "published", "topic", "label", "labeled_by", "verified", "notes"];

obj Row {
    has doc_id: str,
        source: str = "",
        url: str = "",
        title: str = "",
        published: str = "",
        topic: str = "",
        label: str = "",
        labeled_by: str = "",
        verified: str = "",
        notes: str = "";
}

obj Prediction {
    has doc_id: str,
        gold: str,
        gold_topic: str,
        pred: str,
        pred_topics: list[str] = [],
        method: str = "",
        rationale: str = "";

    def label_ok -> bool {
        return self.gold == self.pred;
    }

    def topic_ok -> bool {
        if self.gold == "not_relevant" {
            return self.pred == "not_relevant";
        }
        return self.label_ok() and (not self.gold_topic or self.gold_topic in self.pred_topics);
    }
}

obj Report {
    has mode: str = "",
        model: str = "",
        scored: int = 0,
        unverified: list[str] = [],
        invalid: list[str] = [],
        accuracy: float = 0.0,
        topic_accuracy: float = 0.0,
        per_class: dict[str, dict[str, float]] = {},
        confusion: dict[str, dict[str, int]] = {},
        wrong: list[Prediction] = [],
        usage: str = "";
}

def read_labels(path: str) -> list[Row] {
    rows: list[Row] = [];
    with open(path, "r", encoding="utf-8", newline="") as fh {
        for r in csv.DictReader(fh) {
            rows.append(Row(doc_id=str(r.get("doc_id", "")).strip(), source=str(r.get("source", "")), url=str(r.get("url", "")), title=str(r.get("title", "")), published=str(r.get("published", "")), topic=str(r.get("topic", "")).strip(), label=str(r.get("label", "")).strip(), labeled_by=str(r.get("labeled_by", "")), verified=str(r.get("verified", "")).strip().lower(), notes=str(r.get("notes", ""))));
        }
    }
    return rows;
}

def load_doc(doc_id: str) -> ParsedDoc | None {
    path = os.path.join(EVAL_DIR, "docs", doc_id + ".json");
    if not os.path.isfile(path) {
        return None;
    }
    raw = load_fixture(path);
    docs = (CongresoAdapter().parse(raw) if raw.source_key == "congreso" else ElPeruanoAdapter().parse(raw));
    return docs[0] if docs else None;
}

"""Precision/recall per class and the confusion matrix (gold -> predicted -> count)."""
def score(preds: list[Prediction]) -> tuple[float, float, dict[str, dict[str, float]], dict[str, dict[str, int]]] {
    n = len(preds);
    confusion: dict[str, dict[str, int]] = {g: {p: 0 for p in LABELS} for g in LABELS};
    for p in preds {
        if p.gold in confusion and p.pred in confusion[p.gold] {
            confusion[p.gold][p.pred] += 1;
        }
    }
    per: dict[str, dict[str, float]] = {};
    for c in LABELS {
        tp = confusion[c][c];
        fp = sum([confusion[g][c] for g in LABELS if g != c]);
        fn_ = sum([confusion[c][p] for p in LABELS if p != c]);
        per[c] = {
            "support": float(tp + fn_),
            "precision": (tp / (tp + fp)) if tp + fp else 0.0,
            "recall": (tp / (tp + fn_)) if tp + fn_ else 0.0
        };
    }
    acc = (sum([1 for p in preds if p.label_ok()]) / n) if n else 0.0;
    tacc = (sum([1 for p in preds if p.topic_ok()]) / n) if n else 0.0;
    return (acc, tacc, per, confusion);
}

"""How many documents would reach the model (keyword prefilter passes, not cached)."""
def planned_llm_calls(rows: list[Row]) -> int {
    kws = [(t.key, list(t.keywords)) for t in TOPICS];
    n = 0;
    for r in rows {
        d = load_doc(r.doc_id);
        if d is not None and keyword_classify(d.title, d.body, d.kind, kws).label != DocLabel.NOT_RELEVANT {
            n += 1;
        }
    }
    return n;
}

def run_eval(use_llm: bool, labels_path: str = "") -> Report {
    path = labels_path or os.path.join(EVAL_DIR, "labels.csv");
    rep = Report(mode="llm" if use_llm else "keyword", model=model_name() if use_llm else "");
    briefs = [TopicBrief(key=t.key, name=t.name, description=t.description) for t in TOPICS];
    kws = [(t.key, list(t.keywords)) for t in TOPICS];
    preds: list[Prediction] = [];
    for r in read_labels(path) {
        if r.verified != "yes" {
            rep.unverified.append(r.doc_id);
            continue;
        }
        if r.label not in LABELS {
            rep.invalid.append(f"{r.doc_id}: unknown label '{r.label}'");
            continue;
        }
        d = load_doc(r.doc_id);
        if d is None {
            rep.invalid.append(f"{r.doc_id}: document file missing");
            continue;
        }
        (v, method) = classify_text(d.doc_id(), d.title, d.published, d.kind, d.body, briefs, kws, use_llm);
        preds.append(Prediction(doc_id=r.doc_id, gold=r.label, gold_topic=r.topic, pred=str(v.label.value), pred_topics=list(v.topics), method=method, rationale=v.rationale));
    }
    (rep.accuracy, rep.topic_accuracy, rep.per_class, rep.confusion) = score(preds);
    rep.scored = len(preds);
    rep.wrong = [p for p in preds if not p.label_ok()];
    rep.usage = USAGE.line();
    return rep;
}

def format_report(rep: Report) -> str {
    out: list[str] = [];
    out.append(f"eval ({rep.mode}{' · ' + rep.model if rep.model else ''}): {rep.scored} verified documents scored");
    if rep.unverified {
        out.append(f"  {len(rep.unverified)} rows not verified (verified != yes), NOT scored: {', '.join(rep.unverified[:12])}{' …' if len(rep.unverified) > 12 else ''}");
    }
    for e in rep.invalid {
        out.append("  invalid row: " + e);
    }
    if not rep.scored {
        out.append("  nothing to score: mark rows verified=yes after checking their labels (eval/LABELING.md)");
        return "\n".join(out);
    }
    out.append(f"  label accuracy        {rep.accuracy * 100:.1f}%   (target >= 80%)");
    out.append(f"  label+topic accuracy  {rep.topic_accuracy * 100:.1f}%");
    out.append("  per class               support  precision  recall");
    for c in LABELS {
        pc = rep.per_class[c];
        out.append(f"    {c:<20} {int(pc['support']):>7}  {pc['precision']:>9.2f}  {pc['recall']:>6.2f}");
    }
    out.append("  confusion (rows = gold, columns = predicted, in label order above):");
    for g in LABELS {
        out.append(f"    {g:<20} " + " ".join([f"{rep.confusion[g][p]:>3}" for p in LABELS]));
    }
    if rep.wrong {
        out.append("  misclassified:");
        for p in rep.wrong {
            out.append(f"    {p.doc_id}: gold {p.gold}, predicted {p.pred} ({p.method}: {p.rationale[:90]})");
        }
    }
    out.append("  " + rep.usage);
    return "\n".join(out);
}
