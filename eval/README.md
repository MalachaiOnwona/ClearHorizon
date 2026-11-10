# Eval

A hand-labeled set of official documents and a script that reports how well the document classifier does on them.

| path | what |
|---|---|
| `LABELING.md` | label definitions and how to verify a row |
| `labels.template.csv` | empty template with the columns and one example row |
| `labels.csv` | the labeled set: one row per document. Rows marked `labeled_by=draft` were proposed by the assistant and need a human check |
| `docs/*.json` | the documents, recorded from El Peruano and the Congress bill API with their official URL, retrieval time and sha256 |
| `candidates/` | everything the collector gathered. `docs/` is the subset that was labeled |

Run it:

```bash
jac run cli eval                # keyword baseline, no API calls
jac run cli eval --llm          # prints how many documents would go to the model
jac run cli eval --llm --yes    # runs the model classifier (answers cached per document)
```

Only rows with `verified=yes` are scored. Unverified rows are listed, never counted.

## Integrity rules

- Keyword lists (`core/topics.jac`, `core/pipeline/classify.jac`) and the classifier prompt (`sem llm_classify`) were written before this set was collected. They must not be tuned on these documents. If tuning data is needed, use separate documents under `tuning/`, which never overlap with `eval/docs/`.
- Labels describe the document as published; later events don't change them.

Documents were collected with `jac run scripts/collect_eval.jac 2025-11-01 2026-04-30 5`, plus bills from `fixtures/congreso/`.
