"""MEF budget adapter: year-over-year PIA line items and the annual budget law.

Two document kinds:
  budget_pia  Opening budget (PIA) of one executing unit, by product/project and
              activity, from MEF Consulta Amigable (the "Navegador", activities and
              projects view). One document per (scope, fiscal year).
  budget_law  The text of the annual Ley de Presupuesto del Sector Público, from
              the official PDF that MEF publishes (El Peruano edition).

Consulta Amigable is an ASP.NET WebForms app: every drill step is a POST that
echoes the page's hidden fields, picks a row's radio button and presses the
next level's button. fetch() walks that path and returns the rows it read as
JSON; parse() turns that JSON into BudgetLine items. Nothing is estimated: a
level that cannot be read raises FetchError.
"""
import re;
import io;
import hashlib;
import json;
import html;
import time;
import http.cookiejar;
import urllib.request;
import urllib.parse;
import from core.graph { BudgetLine }
import from core.adapters.base {
    SourceAdapter,
    RawDoc,
    ParsedDoc,
    FetchError,
    USER_AGENT,
    http_get_bytes,
    sha256_text,
    today_iso
}

glob NAV_BASE: str = "https://apps5.mineco.gob.pe/transparencia/Navegador/",
     NAV_LANDING: str = "https://apps5.mineco.gob.pe/transparencia/Navegador/default.aspx",
     MONTHS: dict[str, int] = {
         "enero": 1,
         "febrero": 2,
         "marzo": 3,
         "abril": 4,
         "mayo": 5,
         "junio": 6,
         "julio": 7,
         "agosto": 8,
         "setiembre": 9,
         "septiembre": 9,
         "octubre": 10,
         "noviembre": 11,
         "diciembre": 12
     };

"""Which executing unit to watch: the drill path from 'Nivel de Gobierno' down to it."""
obj BudgetScope {
    has key: str,
        label: str,
        path: list[str];
}

sem BudgetScope.path = "Row code prefixes to pick at each level: government level, sector, pliego, executing unit.";

"""Official URL of each year's budget law PDF (published by MEF, El Peruano edition)."""
glob BUDGET_LAWS: dict[int, list[str]] = {
         2024: ["Ley N° 31953", "https://cdn.www.gob.pe/uploads/document/file/7525015/6397562-ley-de-presupuesto-del-sector-publico.pdf"],
         2025: ["Ley N° 32185", "https://mef.gob.pe/contenidos/presu_publ/anexos/ppto2025/Ley_N_32185-LeydePpto2025.pdf"],
         2026: ["Ley N° 32513", "https://mef.gob.pe/contenidos/presu_publ/anexos/ppto2026/Ley_N_32513-LeydePpto2026.pdf"]
     },
     DEFAULT_SCOPES: list[BudgetScope] = [
         BudgetScope(
             key="117-1438",
             label="Minedu · PRONABEC (Programa Nacional de Becas y Crédito Educativo)",
             path=["E:", "10:", "010:", "117-1438:"]
         )
     ];

"""One ASP.NET page of the navigator, with what is needed to post back from it."""
obj NavPage {
    has url: str,
        body: str;

    def hidden_fields -> dict[str, str] {
        f: dict[str, str] = {};
        for m in re.finditer(r'<input[^>]*type="hidden"[^>]*>', self.body) {
            tag = m.group(0);
            n = re.search(r'name="([^"]+)"', tag);
            v = re.search(r'value="([^"]*)"', tag);
            if n {
                f[n.group(1)] = html.unescape(v.group(1) if v else "");
            }
        }
        return f;
    }

    def buttons -> dict[str, str] {
        out: dict[str, str] = {};
        for (name, value) in re.findall(r'<input type="submit" name="([^"]+)" value="([^"]+)"', self.body) {
            out[html.unescape(value)] = name;
        }
        return out;
    }

    def radio_name -> str {
        m = re.search(r'<input[^>]*type="radio"[^>]*name="([^"]+)"', self.body);
        return m.group(1) if m else "";
    }

    """Table rows: (radio value, [code: name, PIA, PIM, ...])."""
    def rows -> list[tuple[str, list[str]]] {
        out: list[tuple[str, list[str]]] = [];
        for tr in re.findall(r"<tr[^>]*>(.*?)</tr>", self.body, flags=re.S) {
            rv = re.search(r'type="radio"[^>]*value="([^"]*)"', tr);
            if not rv {
                continue;
            }
            cells: list[str] = [];
            for c in re.findall(r"<td[^>]*>(.*?)</td>", tr, flags=re.S) {
                txt = re.sub(r"\s+", " ", html.unescape(re.sub(r"<[^>]+>", "", c))).strip();
                if txt {
                    cells.append(txt);
                }
            }
            out.append((rv.group(1), cells));
        }
        return out;
    }
}

"""A cookie-holding session on Consulta Amigable."""
obj NavSession {
    has source_key: str = "mef-budget",
        opener: any = None,
        pages: list[str] = [];

    def postinit {
        self.opener = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(http.cookiejar.CookieJar()));
        self.opener.addheaders = [("User-Agent", USER_AGENT)];
    }

    def _open(url: str, data: bytes | None = None) -> NavPage {
        try {
            resp = self.opener.open(url, data=data, timeout=90);
            body = resp.read().decode("utf-8", errors="replace");
            final = resp.geturl();
        } except Exception as e {
            raise FetchError(source_key=self.source_key, detail=f"Consulta Amigable unreachable ({type(e).__name__}: {str(e)[:160]})");
        }
        self.pages.append(sha256_text(body));
        return NavPage(url=final, body=body);
    }

    def start(year: int) -> NavPage {
        return self._open(NAV_BASE + f"Navegar_7.aspx?y={year}&ap=ActProy");
    }

    def press(page: NavPage, button_label: str, radio_value: str = "") -> NavPage {
        btns = page.buttons();
        if button_label not in btns {
            raise FetchError(source_key=self.source_key, detail=f"Consulta Amigable layout changed: no '{button_label}' button (have {sorted(btns.keys())[:12]})");
        }
        fields = page.hidden_fields();
        if radio_value {
            fields[page.radio_name()] = radio_value;
        }
        fields[btns[button_label]] = button_label;
        return self._open(page.url, urllib.parse.urlencode(fields).encode("utf-8"));
    }

    def pick(page: NavPage, prefix: str, button_label: str) -> NavPage {
        for (value, cells) in page.rows() {
            if cells and cells[0].startswith(prefix) {
                return self.press(page, button_label, value);
            }
        }
        raise FetchError(source_key=self.source_key, detail=f"Consulta Amigable: no row starting '{prefix}' at this level");
    }
}

def to_number(s: str) -> float {
    t = s.replace(",", "").strip();
    if not t or t == "-" {
        return 0.0;
    }
    try {
        return float(t);
    } except ValueError {
        return 0.0;
    }
}

"""Split 'CODE: NAME' as Consulta Amigable prints it."""
def split_code(label: str) -> tuple[str, str] {
    if ":" in label {
        (code, name) = label.split(":", 1);
        return (code.strip(), name.strip());
    }
    return ("", label.strip());
}

"""Read one scope's PIA lines for one year, by product and by activity within product."""
def read_scope_year(scope: BudgetScope, year: int, source_key: str = "mef-budget") -> dict[str, any] {
    nav = NavSession(source_key=source_key);
    page = nav.start(year);
    page = nav.press(page, "Nivel de Gobierno");
    levels = ["Sector", "Pliego", "Ejecutora", "Producto/Proyecto"];
    for (i, prefix) in enumerate(scope.path) {
        page = nav.pick(page, prefix, levels[i]);
    }
    rows: list[dict[str, any]] = [];
    products = page.rows();
    if not products {
        raise FetchError(source_key=source_key, detail=f"Consulta Amigable returned no products for {scope.key} in {year}");
    }
    for (value, cells) in products {
        (pcode, pname) = split_code(cells[0]);
        rows.append({"level": "product", "codes": [scope.key, pcode], "name": pname, "pia": to_number(cells[1]) if len(cells) > 1 else 0.0, "pim": to_number(cells[2]) if len(cells) > 2 else 0.0});
        act_page = nav.press(page, "Act./Acción de Inv./Obra", value);
        for (_v, acells) in act_page.rows() {
            (acode, aname) = split_code(acells[0]);
            rows.append({"level": "activity", "codes": [scope.key, pcode, acode], "name": aname, "pia": to_number(acells[1]) if len(acells) > 1 else 0.0, "pim": to_number(acells[2]) if len(acells) > 2 else 0.0});
        }
    }
    return {"year": year, "scope": scope.key, "label": scope.label, "rows": rows, "page_sha256": nav.pages};
}

def scope_url(year: int) -> str {
    return NAV_LANDING + f"?y={year}&ap=ActProy";
}

"""First Spanish long date in a text ('4 de diciembre de 2025') as YYYY-MM-DD."""
def spanish_date(text: str) -> str {
    m = re.search(r"(\d{1,2}) de ([a-záéíóú]+) de (\d{4})", text.lower());
    if not m or m.group(2) not in MONTHS {
        return "";
    }
    return f"{m.group(3)}-{MONTHS[m.group(2)]:02d}-{int(m.group(1)):02d}";
}

"""Budget laws never change once published, so their text is cached on disk by URL
(.cache/sources/). The provenance says when the official PDF was retrieved."""
def law_text(source_key: str, url: str) -> tuple[str, str, str] {
    import os;
    import from core.env { PROJECT_DIR }
    d = os.path.join(PROJECT_DIR, ".cache", "sources");
    base = os.path.join(d, hashlib.sha256(url.encode("utf-8")).hexdigest()[:24]);
    if os.path.isfile(base + ".txt") and os.path.isfile(base + ".json") {
        with open(base + ".json", "r", encoding="utf-8") as fh {
            meta: dict[str, any] = json.load(fh);
        }
        with open(base + ".txt", "r", encoding="utf-8") as fh {
            return (fh.read(), str(meta.get("pdf_sha256", "")), str(meta.get("retrieved_at", "")));
        }
    }
    pdf = http_get_bytes(source_key, url, 180);
    text = pdf_text(source_key, pdf);
    digest = hashlib.sha256(pdf).hexdigest();
    when = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime());
    os.makedirs(d, exist_ok=True);
    with open(base + ".txt", "w", encoding="utf-8") as fh {
        fh.write(text);
    }
    with open(base + ".json", "w", encoding="utf-8") as fh {
        json.dump({"url": url, "pdf_sha256": digest, "retrieved_at": when}, fh);
    }
    return (text, digest, when);
}

def pdf_text(source_key: str, data: bytes) -> str {
    try {
        import from pypdf { PdfReader }
        import logging;
        logging.getLogger("pypdf").setLevel(logging.ERROR);
        reader = PdfReader(io.BytesIO(data));
        return "\n".join([(p.extract_text() or "") for p in reader.pages]);
    } except Exception as e {
        raise FetchError(source_key=source_key, detail=f"could not read budget-law PDF: {type(e).__name__}: {str(e)[:160]}");
    }
}

obj MefBudgetAdapter(SourceAdapter) {
    has scopes: list[BudgetScope] = DEFAULT_SCOPES,
        laws: dict[int, list[str]] = BUDGET_LAWS,
        years_back: int = 1;

    def postinit {
        if not self.key {
            self.key = "mef-budget";
        }
        self.kind = "budget";
        self.name = self.name or "MEF · Presupuesto (Consulta Amigable + Ley de Presupuesto)";
        self.url = self.url or NAV_LANDING;
    }

    """Current fiscal year and the previous one, for every scope, plus both budget laws."""
    override def fetch(since: str, as_of: str) -> list[RawDoc] {
        day = as_of or today_iso();
        year = int(day[:4]);
        out: list[RawDoc] = [];
        errors: list[str] = [];
        for y in range(year - self.years_back, year + 1) {
            for sc in self.scopes {
                try {
                    payload = read_scope_year(sc, y, self.key);
                } except FetchError as e {
                    errors.append(e.detail);
                    continue;
                }
                body = json.dumps(payload, ensure_ascii=False, sort_keys=True);
                out.append(
                    RawDoc(
                        source_key=self.key,
                        url=scope_url(y),
                        body=body,
                        content_type="application/json; kind=budget_pia",
                        fetched_at=time.time(),
                        available_on=f"{y}-01-01",
                        meta={"kind": "budget_pia", "year": str(y), "scope": sc.key},
                        provenance=f"live · Consulta Amigable · sha256 {sha256_text(body)[:16]}"
                    )
                );
            }
            law = self.laws.get(y);
            if law {
                try {
                    (text, pdf_digest, retrieved) = law_text(self.key, law[1]);
                } except FetchError as e {
                    errors.append(e.detail);
                    continue;
                }
                out.append(
                    RawDoc(
                        source_key=self.key,
                        url=law[1],
                        body=text,
                        content_type="text/plain; kind=budget_law",
                        fetched_at=time.time(),
                        available_on=spanish_date(text[:4000]),
                        meta={"kind": "budget_law", "year": str(y), "law": law[0], "pdf_sha256": pdf_digest},
                        provenance=f"official PDF retrieved {retrieved} · sha256 {pdf_digest[:16]}"
                    )
                );
            } else {
                errors.append(f"no official budget-law URL configured for fiscal year {y} (add it to BUDGET_LAWS in core/adapters/mef.jac)");
            }
        }
        if errors and not out {
            raise FetchError(source_key=self.key, detail="; ".join(errors));
        }
        if errors {
            # Partial data is still real data; the gaps are reported, never filled.
            out.append(
                RawDoc(
                    source_key=self.key,
                    url=self.url,
                    body="; ".join(errors),
                    content_type="text/plain; kind=error",
                    meta={"kind": "error"}
                )
            );
        }
        return out;
    }

    override def parse(raw: RawDoc) -> list[ParsedDoc] {
        kind = raw.meta.get("kind", "");
        if kind == "budget_pia" {
            return [self.parse_pia(raw)];
        }
        if kind == "budget_law" {
            return [self.parse_law(raw)];
        }
        return [];
    }

    def parse_pia(raw: RawDoc) -> ParsedDoc {
        payload: dict[str, any] = json.loads(raw.body);
        year = int(payload.get("year", 0));
        lines: list[BudgetLine] = [];
        for r in payload.get("rows", []) {
            codes = [str(c) for c in r.get("codes", [])];
            lines.append(BudgetLine(key="/".join(codes), name=str(r.get("name", "")), level=str(r.get("level", "")), pia=float(r.get("pia", 0.0))));
        }
        total = sum([ln.pia for ln in lines if ln.level == "product"]);
        body_lines = [f"{ln.key}\t{ln.name}\tPIA {ln.pia:,.0f}" for ln in lines];
        return ParsedDoc(
            source_key=raw.source_key,
            kind="budget_pia",
            url=raw.url,
            title=f"Presupuesto de apertura (PIA) {year} · {payload.get('label', payload.get('scope', ''))}",
            published=raw.available_on or f"{year}-01-01",
            body=f"PIA {year}, total S/ {total:,.0f}\n" + "\n".join(body_lines),
            year=year,
            lines=lines,
            fixture=raw.fixture,
            provenance=raw.provenance
        );
    }

    def parse_law(raw: RawDoc) -> ParsedDoc {
        year = int(raw.meta.get("year", "0") or 0);
        law = raw.meta.get("law", "Ley de Presupuesto");
        return ParsedDoc(
            source_key=raw.source_key,
            kind="budget_law",
            url=raw.url,
            title=f"{law}, Ley de Presupuesto del Sector Público para el Año Fiscal {year}",
            published=raw.available_on or spanish_date(raw.body[:4000]),
            body=raw.body,
            year=year,
            fixture=raw.fixture,
            provenance=raw.provenance
        );
    }
}
