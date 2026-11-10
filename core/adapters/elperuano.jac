"""El Peruano adapter: the official gazette's daily 'Normas Legales'.

busquedas.elperuano.pe is a React Router app. Each page embeds its loader data
as a 'turbo-stream' (a flat JSON array whose objects point at other indexes).
fetch() reads the day listing (20 hits per page), and for hits whose summary or
issuing entity mentions one of `detail_terms` it also reads the norm's own page
for the full text. parse() turns each hit into a gazette_norm document linking
to https://busquedas.elperuano.pe/dispositivo/NL/<op>.
"""
import re;
import json;
import html;
import time;
import from datetime { date, timedelta }
import from core.adapters.base {
    SourceAdapter,
    RawDoc,
    ParsedDoc,
    FetchError,
    http_get,
    sha256_text,
    today_iso
}
import from core.pipeline.diff { normalize }

glob BASE: str = "https://busquedas.elperuano.pe",
     PAGE_SIZE: int = 20,
     MAX_PAGES: int = 25,
     DETAIL_CHARS: int = 20000;

"""Decode a turbo-stream payload embedded in a page into plain JSON values."""
def decode_turbo(page_html: str) -> dict[str, any] {
    chunks = re.findall(r'streamController\.enqueue\((".*?")\);', page_html, flags=re.S);
    if not chunks {
        raise ValueError("no embedded loader data (page layout changed?)");
    }
    raw = "".join([json.loads(c) for c in chunks]);
    first = [ln for ln in raw.split("\n") if ln.strip()][0];
    arr: list[any] = json.loads(first);
    def hyd(i: any, depth: int) -> any {
        if not isinstance(i, int) or i < 0 or depth > 60 {
            return None;
        }
        v = arr[i];
        if isinstance(v, dict) {
            return {str(arr[int(k[1:])]): hyd(x, depth + 1) for (k, x) in v.items()};
        }
        if isinstance(v, list) {
            return [hyd(x, depth + 1) for x in v];
        }
        return v;
    }
    out = hyd(0, 0);
    return out if isinstance(out, dict) else {};
}

def html_to_text(s: str) -> str {
    s = re.sub(r"(?is)<(script|style).*?</\1>", " ", s);
    s = re.sub(r"(?i)<br\s*/?>|</p>|</div>|</h\d>", "\n", s);
    s = re.sub(r"<[^>]+>", " ", s);
    s = html.unescape(s).replace("\u00a0", " ");
    s = re.sub(r"[ \t\r\f\v]+", " ", s);
    s = re.sub(r"\n\s*\n+", "\n", s);
    return s.strip();
}

def ymd(d: str) -> str {
    return d.replace("-", "");
}

def iso(d8: str) -> str {
    return f"{d8[:4]}-{d8[4:6]}-{d8[6:8]}" if len(d8) == 8 else d8;
}

def norm_url(edition: str, op: str) -> str {
    return f"{BASE}/dispositivo/{edition or "NL"}/{op}";
}

obj ElPeruanoAdapter(SourceAdapter) {
    has detail_terms: list[str] = [],
        publications: list[str] = ["NL", "EX"],
        days_back: int = 2;

    def postinit {
        if not self.key {
            self.key = "elperuano";
        }
        self.kind = "gazette";
        self.name = self.name or "El Peruano · Normas Legales (diario oficial)";
        self.url = self.url or BASE;
    }

    def list_day(day: str, edition: str = "NL") -> list[dict[str, any]] {
        hits: list[dict[str, any]] = [];
        start = 0;
        for _page in range(MAX_PAGES) {
            url = f"{BASE}/?fechaIni={ymd(day)}&fechaFin={ymd(day)}&tipoPublicacion={edition}&ci=ONLY&start={start}";
            page = http_get(self.key, url, 60);
            try {
                data = decode_turbo(page);
                res: dict[str, any] = data["loaderData"]["routes/_index"]["results"];
            } except Exception as e {
                raise FetchError(source_key=self.key, detail=f"could not read the listing for {day}: {type(e).__name__}: {str(e)[:120]}");
            }
            batch: list[dict[str, any]] = [h for h in (res.get("hits") or []) if isinstance(h, dict)];
            for h in batch {
                h["_pub"] = edition;
            }
            hits.extend(batch);
            if not res.get("hasNext") or not batch {
                break;
            }
            start += PAGE_SIZE;
        }
        return hits;
    }

    def wants_detail(hit: dict[str, any]) -> bool {
        if not self.detail_terms {
            return False;
        }
        text = normalize(" ".join([str(hit.get("sumilla") or ""), str(hit.get("distributor") or "")]));
        return any([normalize(t) in text for t in self.detail_terms if t.strip()]);
    }

    def detail_text(edition: str, op: str) -> str {
        page = http_get(self.key, norm_url(edition, op), 60);
        try {
            data = decode_turbo(page);
            route = [v for (k, v) in data["loaderData"].items() if k.startswith("routes/dispositivo")][0];
            return html_to_text(str(route.get("htmlContent") or ""))[:DETAIL_CHARS];
        } except Exception as e {
            raise FetchError(source_key=self.key, detail=f"could not read norm {op}: {type(e).__name__}");
        }
    }

    """One RawDoc per day: the listing's hits plus full text for the interesting ones."""
    override def fetch(since: str, as_of: str) -> list[RawDoc] {
        end = date.fromisoformat(as_of or today_iso());
        first = end - timedelta(days=self.days_back);
        if since {
            first = max(first, date.fromisoformat(since[:10]));
        }
        out: list[RawDoc] = [];
        d = first;
        while d <= end {
            day = d.isoformat();
            hits: list[dict[str, any]] = [];
            for edition in self.publications {
                hits.extend(self.list_day(day, edition));
            }
            details: dict[str, str] = {};
            for h in hits {
                op = str(h.get("op") or "");
                if op and self.wants_detail(h) {
                    details[op] = self.detail_text(str(h.get("_pub") or "NL"), op);
                }
            }
            body = json.dumps({"date": day, "hits": hits, "details": details}, ensure_ascii=False, sort_keys=True);
            out.append(
                RawDoc(
                    source_key=self.key,
                    url=f"{BASE}/?fechaIni={ymd(day)}&fechaFin={ymd(day)}",
                    body=body,
                    content_type="application/json; kind=gazette_day",
                    fetched_at=time.time(),
                    available_on=day,
                    meta={"kind": "gazette_day", "year": day[:4], "id": day},
                    provenance=f"live · El Peruano listing {day} · sha256 {sha256_text(body)[:16]}"
                )
            );
            d = d + timedelta(days=1);
        }
        return out;
    }

    override def parse(raw: RawDoc) -> list[ParsedDoc] {
        payload: dict[str, any] = json.loads(raw.body);
        details: dict[str, str] = payload.get("details") or {};
        out: list[ParsedDoc] = [];
        for h in payload.get("hits") or [] {
            op = str(h.get("op") or "");
            if not op {
                continue;
            }
            kind_label = str(h.get("tipoDispositivo") or "Norma").strip();
            number = str(h.get("numeroDispositivo") or "").strip();
            entity = str(h.get("distributor") or "").strip();
            summary = re.sub(r"\s+", " ", str(h.get("sumilla") or "")).strip();
            published = iso(str(h.get("fechaPublicacion") or "")) or raw.available_on;
            text = details.get(op, "");
            body = f"{entity}\n{kind_label} {number}\n{summary}" + (f"\n\n{text}" if text else "");
            out.append(
                ParsedDoc(
                    source_key=raw.source_key,
                    kind="gazette_norm",
                    url=norm_url(str(h.get("_pub") or h.get("tipoPublicacion") or "NL"), op),
                    title=f"{kind_label} {number} · {entity}: {summary}"[:300],
                    published=published,
                    body=body,
                    year=int(published[:4]) if published[:4].isdigit() else 0,
                    fixture=raw.fixture,
                    provenance=raw.provenance
                )
            );
        }
        return out;
    }
}
