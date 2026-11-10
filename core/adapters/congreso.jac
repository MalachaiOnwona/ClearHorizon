"""Congress bill tracker adapter (Proyectos de Ley, wb2server.congreso.gob.pe).

Uses the JSON API behind the public portal (api.congreso.gob.pe/spley-portal-service):
POST /proyecto-ley/lista-con-filtro with a keyword, a parliamentary period and a
chamber. Each bill becomes a `bill` document whose body includes its current
status, so a status change produces a new document (and a new signal) on the
next run. Links go to the public expediente page of the bill.
"""
import json;
import time;
import urllib.request;
import from core.adapters.base { SourceAdapter, RawDoc, ParsedDoc, FetchError, USER_AGENT, sha256_text, today_iso }

glob API: str = "https://api.congreso.gob.pe/spley-portal-service",
     PORTAL: str = "https://wb2server.congreso.gob.pe/spley-portal/#/",
     ROUTES: dict[str, str] = {"C": "expediente", "D": "diputados/expediente", "S": "senado/expediente"},
     CHAMBER_NAMES: dict[str, str] = {"C": "Congreso", "D": "Cámara de Diputados", "S": "Senado"},
     PAGE: int = 100,
     MAX_ROWS: int = 1000;

"""A (parliamentary period, chamber) pair to search."""
obj Chamber {
    has period: int,
        code: str;
}

def bill_url(period: int, code: str, number: int) -> str {
    return PORTAL + f"{ROUTES.get(code, 'expediente')}/{period}/{number}";
}

obj CongresoAdapter(SourceAdapter) {
    has terms: list[str] = ["beca", "pronabec", "bicentenario"],
        chambers: list[Chamber] = [Chamber(period=2026, code="D"), Chamber(period=2026, code="S"), Chamber(period=2021, code="C")];

    def postinit {
        if not self.key {
            self.key = "congreso";
        }
        self.kind = "bills";
        self.name = self.name or "Congreso de la República · Proyectos de Ley";
        self.url = self.url or "https://wb2server.congreso.gob.pe/spley-portal/";
    }

    def search(period: int, code: str, term: str) -> list[dict[str, any]] {
        out: list[dict[str, any]] = [];
        start = 0;
        while start < MAX_ROWS {
            body = json.dumps({"perParId": period, "palabras": term, "pageSize": PAGE, "rowStart": start, "codTipoParl": code}).encode("utf-8");
            req = urllib.request.Request(API + "/proyecto-ley/lista-con-filtro", data=body, headers={"Content-Type": "application/json", "User-Agent": USER_AGENT}, method="POST");
            try {
                with urllib.request.urlopen(req, timeout=60) as resp {
                    payload: dict[str, any] = json.loads(resp.read().decode("utf-8"));
                }
            } except Exception as e {
                raise FetchError(source_key=self.key, detail=f"bill search failed ({period}/{code}, '{term}'): {type(e).__name__}: {str(e)[:160]}");
            }
            if int(payload.get("code", 0) or 0) != 200 {
                raise FetchError(source_key=self.key, detail=f"bill search returned {payload.get('code')}: {str(payload.get('message', ''))[:160]}");
            }
            data: dict[str, any] = payload.get("data") or {};
            rows: list[dict[str, any]] = data.get("proyectos") or [];
            out.extend(rows);
            total = int(data.get("rowsTotal", 0) or 0);
            start += PAGE;
            if not rows or start >= total {
                break;
            }
        }
        return out;
    }

    override def fetch(since: str, as_of: str) -> list[RawDoc] {
        day = as_of or today_iso();
        out: list[RawDoc] = [];
        for ch in self.chambers {
            bills: dict[str, dict[str, any]] = {};
            for term in self.terms {
                for b in self.search(ch.period, ch.code, term) {
                    bills[str(b.get("proyectoLey", ""))] = b;
                }
            }
            listed = [bills[k] for k in sorted(bills.keys())];
            body = json.dumps({"period": ch.period, "chamber": ch.code, "terms": self.terms, "bills": listed}, ensure_ascii=False, sort_keys=True);
            out.append(
                RawDoc(
                    source_key=self.key,
                    url=self.url,
                    body=body,
                    content_type="application/json; kind=bill_list",
                    fetched_at=time.time(),
                    available_on=day,
                    meta={"kind": "bill_list", "year": str(ch.period), "id": f"{ch.period}-{ch.code}"},
                    provenance=f"live · Congreso spley API {ch.period}/{ch.code} · sha256 {sha256_text(body)[:16]}"
                )
            );
        }
        return out;
    }

    override def parse(raw: RawDoc) -> list[ParsedDoc] {
        payload: dict[str, any] = json.loads(raw.body);
        period = int(payload.get("period", 0) or 0);
        code = str(payload.get("chamber", "C"));
        out: list[ParsedDoc] = [];
        for b in payload.get("bills") or [] {
            number = int(b.get("pleyNum", 0) or 0);
            if not number {
                continue;
            }
            ident = str(b.get("proyectoLey", "")).strip();
            status = str(b.get("desEstado", "")).strip();
            title = str(b.get("titulo", "")).strip();
            filed = str(b.get("fecPresentacion", ""))[:10];
            authors = str(b.get("autores", "")).strip();
            body = f"Proyecto de Ley {ident} ({CHAMBER_NAMES.get(code, code)})\nEstado: {status}\nPresentado: {filed}\nProponente: {b.get('desProponente', '')}\nAutores: {authors}\n\n{title}";
            out.append(
                ParsedDoc(
                    source_key=raw.source_key,
                    kind="bill",
                    url=bill_url(int(b.get("perParId", period) or period), str(b.get("codTipoParl", code) or code), number),
                    title=f"PL {ident} [{status}]: {title}"[:300],
                    published=filed or raw.available_on,
                    body=body,
                    year=int(filed[:4]) if filed[:4].isdigit() else 0,
                    fixture=raw.fixture,
                    provenance=raw.provenance
                )
            );
        }
        return out;
    }
}
