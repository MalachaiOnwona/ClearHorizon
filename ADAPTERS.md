# Adding a source to ClearHorizon

A **source adapter** teaches ClearHorizon to read one official source. This guide is everything you need to add one. You don't need to know how the rest of the app works.

ClearHorizon ships three adapters, which you can copy from:

| key | file | reads |
|---|---|---|
| `mef-budget` | `core/adapters/mef.jac` | MEF Consulta Amigable (opening budget per line item) and the annual budget law (PDF) |
| `elperuano` | `core/adapters/elperuano.jac` | El Peruano daily Normas Legales and Edición Extraordinaria |
| `congreso` | `core/adapters/congreso.jac` | the Congress bill tracker (spley-portal JSON API) |

## 1. What an adapter is

An adapter is an `obj` that extends `SourceAdapter` (`core/adapters/base.jac`) and implements two methods:

```jac
obj SourceAdapter {
    has key: str = "",      # stable id, e.g. "minsa-resoluciones"
        kind: str = "",     # free text shown in the UI, e.g. "gazette"
        name: str = "",     # human name shown on the Sources page
        url: str = "";      # official landing page of the source

    def fetch(since: str, as_of: str) -> list[RawDoc] abst;
    def parse(raw: RawDoc) -> list[ParsedDoc] abst;
}
```

The pipeline calls them in this order, every 6 hours and whenever a user presses "Check sources now":

```
fetch(since, as_of)  ->  [RawDoc, ...]        talks to the network
parse(raw)           ->  [ParsedDoc, ...]     pure: no network, no clock, no randomness
                     ->  Document nodes (deduplicated by content)
                     ->  classified against the topics
                     ->  alerts for the users watching those topics
```

### `fetch(since, as_of) -> list[RawDoc]`

- `as_of` is today (`YYYY-MM-DD`), or a simulated date in backtests. Fetch what was published up to that date.
- `since` is a hint (may be empty). Use it to limit how far back you look, if the source allows.
- Return one `RawDoc` per payload you read (a day's listing, a JSON response, a PDF's text…).

```jac
obj RawDoc {
    has source_key: str,          # your adapter's key
        url: str,                 # official URL of what you read
        body: str,                # the payload as text (JSON, HTML-extracted text, PDF text…)
        content_type: str = "text/plain",
        fetched_at: float = 0.0,  # time.time()
        available_on: str = "",   # YYYY-MM-DD the content became public at the source
        meta: dict[str, str] = {},  # anything parse() needs; "kind", "year" and "id" name fixtures
        fixture: bool = False,
        provenance: str = "";     # e.g. "live · <url> · sha256 <first 16 hex>"
}
```

### `parse(raw) -> list[ParsedDoc]`

- Turn one payload into documents. One listing usually gives many documents.
- **Must be pure.** The same `RawDoc` must always give the same `ParsedDoc`s, because recorded fixtures are replayed through it.

```jac
obj ParsedDoc {
    has source_key: str,
        kind: str,          # "gazette_norm", "bill", "budget_pia", "budget_law", or a new kind
        url: str,           # OFFICIAL URL of this one document; alerts link here
        title: str,
        published: str,     # YYYY-MM-DD
        body: str = "",     # text the classifier reads (title + summary + full text if you have it)
        year: int = 0,
        lines: list[BudgetLine] = [],   # only for budget documents
        fixture: bool = False,          # copy raw.fixture
        provenance: str = "";           # copy raw.provenance
}
```

Copy `raw.fixture` and `raw.provenance` into every `ParsedDoc`.

## 2. The rules (non-negotiable)

1. **Never invent or fill in data.** If the source is down, changed its layout, or returned something you can't read, `raise FetchError(source_key=self.key, detail="what went wrong")`. The pipeline records the error on the Source, logs it, shows it on the **Sources** page, and continues with the other sources. A message like `"HTTP 503 from https://…"` is ideal.
2. **Partial failure is reported, not hidden.** If you read some of a source but not all of it, return what you did read, plus one `RawDoc(meta={"kind": "error"}, body="what failed")`. See `MefBudgetAdapter.fetch`.
3. **Every document has an official URL.** `ParsedDoc.url` must pass `is_official_url()` (a `gob.pe`, `elperuano.pe`, `mef.gob.pe`, `mineco.gob.pe`, `congreso.gob.pe` or `pronabec.gob.pe` host). The pipeline drops and logs documents without one, and refuses to create an alert without one. To trust a new official domain, add it to `OFFICIAL_DOMAINS` in `core/adapters/base.jac`, and say why in your commit.
4. **`parse()` is pure** (see above).
5. **Be polite.** Use `http_get` or `http_get_bytes` from `base.jac`: they send ClearHorizon's User-Agent and turn every failure into a `FetchError`. Fetch only what you need. If something never changes once published (like a law PDF), cache it, as `law_text` in `mef.jac` does.

## 3. Step by step: a worked example

Say you want to watch resolutions from a ministry's page that lists them as a JSON API (`https://www.example.gob.pe/api/resoluciones?desde=YYYY-MM-DD`).

**Step 1. Create `core/adapters/ministerio.jac`:**

```jac
"""Ministerio X resoluciones (official JSON listing)."""
import json;
import time;
import from datetime { date, timedelta }
import from core.adapters.base { SourceAdapter, RawDoc, ParsedDoc, FetchError, http_get, sha256_text, today_iso }

glob API: str = "https://www.example.gob.pe/api/resoluciones";

obj MinisterioAdapter(SourceAdapter) {
    has days_back: int = 3;

    def postinit {
        if not self.key { self.key = "ministerio-x"; }
        self.kind = "gazette";
        self.name = self.name or "Ministerio X · Resoluciones";
        self.url = self.url or "https://www.example.gob.pe/resoluciones";
    }

    override def fetch(since: str, as_of: str) -> list[RawDoc] {
        day = as_of or today_iso();
        start = (date.fromisoformat(day) - timedelta(days=self.days_back)).isoformat();
        url = f"{API}?desde={start}&hasta={day}";
        body = http_get(self.key, url);          # raises FetchError on failure
        try {
            json.loads(body);                     # refuse what we can't read
        } except Exception {
            raise FetchError(source_key=self.key, detail=f"not JSON from {url} (layout changed?)");
        }
        return [RawDoc(source_key=self.key, url=url, body=body, content_type="application/json",
                       fetched_at=time.time(), available_on=day,
                       meta={"kind": "resolution_list", "year": day[:4], "id": day},
                       provenance=f"live · {url} · sha256 {sha256_text(body)[:16]}")];
    }

    override def parse(raw: RawDoc) -> list[ParsedDoc] {
        out: list[ParsedDoc] = [];
        for item in json.loads(raw.body) {
            out.append(ParsedDoc(
                source_key=raw.source_key, kind="gazette_norm",
                url=str(item["url"]),             # the official page of this resolution
                title=str(item["numero"]) + ": " + str(item["sumilla"]),
                published=str(item["fecha"])[:10],
                body=str(item["sumilla"]) + "\n\n" + str(item.get("texto", "")),
                year=int(str(item["fecha"])[:4]),
                fixture=raw.fixture, provenance=raw.provenance
            ));
        }
        return out;
    }
}
```

Use `kind="gazette_norm"` or `kind="bill"` to have the text classifier (keywords, or the model) read your documents. Budget documents (`budget_pia`, `budget_law`) go through the deterministic year-over-year rules instead (`core/pipeline/diff.jac`).

**Step 2. Register it** in `core/adapters/registry.jac`:

```jac
import from core.adapters.ministerio { MinisterioAdapter }
...
    ads: list[SourceAdapter] = [MefBudgetAdapter(), ElPeruanoAdapter(...), CongresoAdapter(), MinisterioAdapter()];
```

On the next run the pipeline creates the Source node, and it appears on the Sources page.

**Step 3. Check it compiles:**

```bash
jac check
```

**Step 4. Record fixtures from the live source.** This runs your real `fetch()` once and writes each payload to `fixtures/<key>/` with a `FIXTURE` banner, the official URL, the retrieval time and a sha256:

```bash
jac run cli record ministerio-x                     # today
jac run cli record ministerio-x --as-of 2026-03-01  # a past date, if the source supports it
```

Never write or edit fixture files by hand.

**Step 5. Test `parse()` against the fixtures.** Add a test to `tests/adapters_tests.jac`:

```jac
test "ministerio: resolutions link to their official page" {
    docs = parse_all(MinisterioAdapter(), "ministerio-x");
    assert docs;
    for d in docs {
        assert is_official_url(d.url), d.url;
        assert d.published and d.title;
    }
}
```

The existing test "every fixture is marked, official and hashed" checks your fixture files automatically once you add the source key to its list.

```bash
jac test tests/adapters_tests.jac
```

**Step 6. Try it end to end:**

```bash
jac run cli check                 # fetch every source once, print new signals
jac run web                       # then press "Check sources now"; see the Sources page
```

Make a source fail on purpose (for example, point `API` at a URL that returns 404) and confirm the error appears on the Sources page and in the log, and that no documents were created.

## 4. Making the new source matter to a topic

Adapters bring documents in; **topics** decide what's relevant. Topics live in `core/topics.jac`:
- `keywords` feed the keyword classifier and the model prefilter.
- `budget_lines` feed the budget rule.
- `law_terms` feed the budget-law rule.

If your source covers a new program, add a `TopicSpec` there. Keep keywords general. Don't tune them on the eval set (`eval/README.md`).

## 5. Checklist

- [ ] `obj YourAdapter(SourceAdapter)` with `override def fetch` and `override def parse`
- [ ] failures raise `FetchError` with a readable message; nothing is invented
- [ ] every `ParsedDoc.url` is the official page of that document
- [ ] `parse()` is pure; `fixture` and `provenance` are copied from the `RawDoc`
- [ ] registered in `core/adapters/registry.jac`
- [ ] fixtures recorded with `jac run cli record <key>` and committed
- [ ] a test in `tests/adapters_tests.jac`; `jac check` and `jac test` pass
- [ ] verified once with `jac run cli check` and on the Sources page
