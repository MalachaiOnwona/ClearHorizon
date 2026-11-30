"""Live source adapters for ClearHorizon: real, current Peruvian government publications.

Each adapter talks to one public channel and returns plain dicts shaped like a
`SourceDocument` (see core/graph.jac); core/monitor.jac turns them into graph nodes.

    El Peruano    busquedas.elperuano.pe   full-text search of the official gazette
                                           (the site's own `_root.data` loader, turbo-stream JSON)
    gob.pe        www.gob.pe/institucion/<inst>/normas-legales?term=...
                                           norms each entity publishes (any gob.pe institution
                                           a watch names, plus MEF for the budget law)
    Congreso      api.congreso.gob.pe/spley-portal-service/proyecto-ley/lista-con-filtro
                                           bills (proyectos de ley) by keyword, JSON

What to search for comes from the watch (`WatchProfile`: keywords, the gazette query,
the institutions, the sector), so the same adapters serve a scholarship, a salary scale
or any other public program.

Rules every adapter follows:
- stdlib only (urllib), a request timeout, a browser User-Agent, one retry;
- never raise: a failing channel is reported in `FetchResult.errors` and the rest go on;
- a stable `id` per publication (hash of its normalised identifier), so re-fetching
  the same norm every six hours never creates a second node.

None of these channels publishes budget *figures* per programme in a parseable form
(MEF's Consulta Amigable is an ASP.NET form app), so live documents carry
`amount_pen = -1` ("no figure"). The budget-drop rules only fire on replay data;
live documents reach the analysis as text, for the model to read.

Run `python3 -I core/adapters.py` for a quick check of every channel.
"""

from __future__ import annotations

import datetime as _dt
import hashlib
import html
import json
import logging
import os
import re
import socket
import time
import unicodedata
import urllib.error
import urllib.parse
import urllib.request
from dataclasses import dataclass, field
from typing import Any

log = logging.getLogger("clearhorizon.adapters")

USER_AGENT = os.environ.get(
    "CLEARHORIZON_USER_AGENT",
    "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) "
    "Chrome/130.0.0.0 Safari/537.36",
)
TIMEOUT = float(os.environ.get("CLEARHORIZON_FETCH_TIMEOUT", "20"))
LOOKBACK_DAYS = int(os.environ.get("CLEARHORIZON_LOOKBACK_DAYS", "365"))
PER_QUERY = int(os.environ.get("CLEARHORIZON_PER_QUERY", "10"))
EXCERPT_CHARS = 700

EL_PERUANO = "https://busquedas.elperuano.pe"
GOB_PE = "https://www.gob.pe"
CONGRESO_API = "https://api.congreso.gob.pe/spley-portal-service/proyecto-ley/lista-con-filtro"
CONGRESO_UI = "https://wb2server.congreso.gob.pe/spley-portal/#/expediente"
# Congressional periods to search: 2021-2026 and the one seated in July 2026.
CONGRESO_PERIODS = [int(p) for p in os.environ.get("CLEARHORIZON_CONGRESO_PERIODS", "2026,2021").split(",") if p.strip()]

# Keywords so broad they would match half the gazette: they never drive a search on
# their own, and a document does not count as relevant just for containing them.
GENERIC = {"presupuesto", "ministerio de educacion", "minedu", "educacion", "becas"}
BUDGET_LAW = "Ley de Presupuesto del Sector Público"


@dataclass
class FetchResult:
    docs: list[dict[str, Any]] = field(default_factory=list)
    errors: list[str] = field(default_factory=list)
    queried: list[str] = field(default_factory=list)


# --------------------------------------------------------------------------- helpers


def fold(text: str) -> str:
    """Lower-case and strip accents, for matching 'Generación' against 'GENERACION'."""
    text = unicodedata.normalize("NFKD", text or "")
    return "".join(c for c in text if not unicodedata.combining(c)).lower()


def ref_key(ref: str) -> str:
    """Normalise a legal identifier so the same norm from two channels compares equal.

    'Resolución Jefatural N.° 3242-2026-MINEDU/VMGI-PRONABEC-DIBEC' and
    'RESOLUCION JEFATURAL N° 3242-2026-MINEDU-VMGI-PRONABEC-DIBEC' -> same key.
    """
    s = fold(ref)
    s = re.sub(r"\bn\s*[.º°o]*\s*°?", " ", s)  # N°, N.°, Nº, No.
    return re.sub(r"[^a-z0-9]", "", s)


def doc_id(key: str) -> str:
    return "live-" + hashlib.sha1(key.encode("utf-8")).hexdigest()[:12]


def clean(text: str) -> str:
    text = html.unescape(re.sub(r"<[^>]+>", " ", text or ""))
    return re.sub(r"\s+", " ", text).strip()


def clip(text: str, n: int = EXCERPT_CHARS) -> str:
    text = clean(text)
    return text if len(text) <= n else text[: n - 1].rsplit(" ", 1)[0] + "…"


def fiscal_year_of(text: str, published: str) -> int:
    m = re.search(r"a[ñn]o\s+fiscal\s+(20\d\d)", fold(text))
    if m:
        return int(m.group(1))
    try:
        return int(published[:4])
    except (TypeError, ValueError):
        return 0


def relevant(text: str, terms: list[str]) -> bool:
    t = fold(text)
    return any(fold(k) in t for k in terms)


def specific_terms(keywords: list[str]) -> list[str]:
    return [k for k in keywords if fold(k).strip() and fold(k).strip() not in GENERIC]


def http(url: str, *, data: bytes | None = None, headers: dict[str, str] | None = None,
         timeout: float | None = None, retries: int = 1) -> bytes:
    """GET (or POST when `data` is given) with a browser UA, a timeout and one retry."""
    hdrs = {
        "User-Agent": USER_AGENT,
        "Accept": "text/html,application/json;q=0.9,*/*;q=0.8",
        "Accept-Language": "es-PE,es;q=0.9,en;q=0.6",
    }
    hdrs.update(headers or {})
    last: Exception | None = None
    for attempt in range(retries + 1):
        req = urllib.request.Request(url, data=data, headers=hdrs, method="POST" if data else "GET")
        try:
            with urllib.request.urlopen(req, timeout=timeout or TIMEOUT) as resp:
                return resp.read()
        except urllib.error.HTTPError as e:
            last = e
            if e.code < 500 and e.code != 429:
                break  # a 4xx will not get better on retry
        except (urllib.error.URLError, socket.timeout, TimeoutError, ConnectionError, OSError) as e:
            last = e
        if attempt < retries:
            time.sleep(1.5 * (attempt + 1))
    raise RuntimeError(describe(last))


def describe(e: Exception | None) -> str:
    if isinstance(e, urllib.error.HTTPError):
        return "HTTP " + str(e.code)
    if isinstance(e, urllib.error.URLError):
        reason = e.reason
        return "timed out" if isinstance(reason, (socket.timeout, TimeoutError)) else str(reason)
    if isinstance(e, (socket.timeout, TimeoutError)):
        return "timed out"
    return str(e) if e else "unknown error"


def make_doc(*, kind: str, ref: str, title: str, published: str, excerpt: str, url: str,
             channel: str, issuer: str = "", key: str = "") -> dict[str, Any]:
    key = key or ref_key(ref) or url
    return {
        "id": doc_id(key),
        "key": key,
        "kind": kind,
        "ref": clean(ref)[:160],
        "title": clip(title, 300),
        "published": published,
        "fiscal_year": fiscal_year_of(title + " " + excerpt, published),
        "line_item": "",
        "amount_pen": -1.0,
        "excerpt": clip(excerpt),
        "url": url,
        "channel": channel,
        "issuer": issuer,
    }


# --------------------------------------------------------------------------- El Peruano


def _turbo_decode(flat: list[Any]) -> Any:
    """Decode React Router's turbo-stream payload: a flat array where objects are
    {"_<key index>": <value index>} and arrays are lists of indices."""
    memo: dict[int, Any] = {}

    def at(i: Any, depth: int = 0) -> Any:
        if not isinstance(i, int) or depth > 60:
            return i
        if i < 0:
            return None  # undefined / null / NaN / holes
        if i in memo:
            return memo[i]
        v = flat[i]
        if isinstance(v, dict):
            out: dict[str, Any] = {}
            memo[i] = out
            for k, x in v.items():
                name = flat[int(k[1:])] if k.startswith("_") and k[1:].isdigit() else k
                out[str(name)] = at(x, depth + 1)
            return out
        if isinstance(v, list):
            if v and isinstance(v[0], str):
                memo[i] = v  # a typed value (Date, Promise, ...): left as is
                return v
            lst: list[Any] = []
            memo[i] = lst
            lst.extend(at(x, depth + 1) for x in v)
            return lst
        memo[i] = v
        return v

    return at(0)


_EP_CACHE: dict[str, tuple[float, list[dict[str, Any]]]] = {}
EP_PAGES = int(os.environ.get("CLEARHORIZON_ELPERUANO_PAGES", "2"))


def el_peruano_search(query: str, start: str = "", end: str = "") -> list[dict[str, Any]]:
    """Legal-norm hits (tipoPublicacion NL) for one query and date window, newest first.

    El Peruano's search matches the full text of each PDF, not just its summary, so a
    hit only means the term appears somewhere inside; callers filter on the `sumilla`.
    Results are cached for five minutes so the budget and decree sources share a fetch.
    """
    cache_key = query + "|" + start + "|" + end
    cached = _EP_CACHE.get(cache_key)
    if cached and time.time() - cached[0] < 300:
        return cached[1]
    hits: list[dict[str, Any]] = []
    for page in range(max(1, EP_PAGES)):
        params = {"query": query, "start": str(page * 20), "ci": "all", "tipoPublicacion": "NL"}
        if start and end:
            params["fechaIni"] = start.replace("-", "")
            params["fechaFin"] = end.replace("-", "")
        raw = http(EL_PERUANO + "/_root.data?" + urllib.parse.urlencode(params), headers={"Accept": "*/*"})
        data = _turbo_decode(json.loads(raw.decode("utf-8")))
        if isinstance(data, list) and data and data[0] == "SingleFetchRedirect":
            raise RuntimeError("search redirected (the site's query format changed)")
        try:
            results = data["routes/_index"]["data"]["results"]
        except (KeyError, TypeError) as e:
            raise RuntimeError("unexpected response layout (" + str(e) + ")") from e
        hits.extend(h for h in results.get("hits") or [] if isinstance(h, dict) and h.get("op"))
        if not results.get("hasNext"):
            break
    _EP_CACHE[cache_key] = (time.time(), hits)
    return hits


# Personnel and travel resolutions mention the agency but say nothing about the programme.
ROUTINE = ("designan", "dan por concluida", "encargan", "aceptan renuncia", "autorizan viaje",
           "dejan sin efecto la designacion", "notificacion")


def routine(summary: str) -> bool:
    return fold(summary).lstrip(" \"'“").startswith(ROUTINE)


BUDGET_TERMS = ["transferencia de partidas", "credito suplementario", "creditos suplementarios",
                "modificacion presupuestaria", "transferencia financiera", "presupuesto"]
BUDGET_ISSUERS = ["educacion", "economia y finanzas"]


def el_peruano(kind: str, query: str, terms: list[str], window: tuple[str, str], res: FetchResult,
               issuers: list[str] | None = None) -> None:
    """Norms from the gazette whose summary is about the watched programme.

    decree: the summary names a watch term (`terms` already include the profile's
            also-match words).
    budget: the summary is a budget instrument (transfer, supplementary credit...) issued
            by the watch's sector or by Economy, or naming a watch term.
    """
    issuers = issuers or BUDGET_ISSUERS
    label = "El Peruano: " + query + " (" + kind + ")"
    res.queried.append(label)
    try:
        hits = el_peruano_search(query, window[0], window[1])
    except Exception as e:  # noqa: BLE001 - one bad channel must not stop the scan
        res.errors.append(label + ": " + str(e))
        return
    kept = 0
    for h in hits:
        tipo = clean(h.get("tipoDispositivo") or "")
        num = clean(h.get("numeroDispositivo") or "")
        sumilla = clean(h.get("sumilla") or "")
        issuer = clean(h.get("distributor") or "")
        if routine(sumilla):
            continue
        names_topic = relevant(sumilla, terms)
        budgetish = relevant(sumilla, BUDGET_TERMS)
        if kind == "budget" and not (budgetish and (names_topic or relevant(issuer, issuers))):
            continue
        if kind == "decree" and (not names_topic or budgetish):
            continue
        fecha = str(h.get("fechaPublicacion") or "")
        published = fecha[:4] + "-" + fecha[4:6] + "-" + fecha[6:8] if len(fecha) >= 8 else ""
        ref = (tipo.capitalize() + " " + num).strip() or "El Peruano " + str(h["op"])
        res.docs.append(make_doc(
            kind=kind, ref=ref, title=sumilla or ref, published=published,
            excerpt=(issuer + ": " if issuer else "") + sumilla,
            url=EL_PERUANO + "/dispositivo/NL/" + str(h["op"]),
            channel="El Peruano", issuer=issuer,
            key=ref_key(ref) if num else "elperuano-" + str(h["op"]),
        ))
        kept += 1
        if kept >= PER_QUERY:
            break


# --------------------------------------------------------------------------- gob.pe

_CARD = re.compile(r'<li class="col-lg-6 scrollable__item.*?</li>', re.S)
_LINK = re.compile(r'class="text-primary card__mock[^"]*"\s+href="([^"]+)">(.*?)</a>', re.S)
_DESC = re.compile(r'-description"><div class="z-10 relative">(.*?)</div>', re.S)
_TIME = re.compile(r'<time[^>]*datetime="(\d{4}-\d{2}-\d{2})')
_PDF = re.compile(r'class="btn btn--secondary download[^"]*"[^>]*href="([^"]+)"', re.S)


def gob_pe(kind: str, institution: str, terms: list[str], must: list[str], res: FetchResult,
           title_must: list[str] | None = None) -> None:
    """Norms an entity published on gob.pe. `terms` are searched one by one ('' = latest)."""
    for term in terms:
        label = "gob.pe/" + institution + (": " + term if term else ": latest")
        res.queried.append(label)
        url = GOB_PE + "/institucion/" + institution + "/normas-legales"
        if term:
            url += "?" + urllib.parse.urlencode({"term": term})
        try:
            page = http(url).decode("utf-8", "replace")
        except Exception as e:  # noqa: BLE001
            res.errors.append(label + ": " + str(e))
            continue
        cards = _CARD.findall(page)
        if not cards and "normas-legales" in page and "scrollable__item" not in page:
            res.errors.append(label + ": no result cards found (page layout may have changed)")
            continue
        kept = 0
        for card in cards:
            link = _LINK.search(card)
            if not link:
                continue
            ref = clean(link.group(2))
            desc_m = _DESC.search(card)
            desc = clean(desc_m.group(1)) if desc_m else ""
            when = _TIME.search(card)
            text = ref + " " + desc
            if must and not relevant(text, must):
                continue
            if routine(desc or ref):
                continue
            if title_must and not relevant(text, title_must):
                continue
            pdf = _PDF.search(card)
            res.docs.append(make_doc(
                kind=kind, ref=ref, title=desc or ref,
                published=when.group(1) if when else "",
                excerpt=desc + (" PDF: " + html.unescape(pdf.group(1)) if pdf else ""),
                url=GOB_PE + html.unescape(link.group(1)),
                channel="gob.pe", issuer=institution.upper(),
            ))
            kept += 1
            if kept >= PER_QUERY:
                break


# --------------------------------------------------------------------------- Congreso


def congreso(kind: str, terms: list[str], must: list[str], res: FetchResult,
             title_must: list[str] | None = None, exclude: list[str] | None = None,
             head_or_terms: tuple[list[str], list[str]] | None = None) -> None:
    for term in terms:
        for period in CONGRESO_PERIODS:
            label = "Congreso " + str(period) + ": " + term
            res.queried.append(label)
            body = json.dumps({
                "perParId": period, "perLegId": None, "comisionId": None, "estadoId": None,
                "congresistaId": None, "grupoParlamentarioId": None, "proponenteId": None,
                "legislaturaId": None, "fecPresentacionDesde": None, "fecPresentacionHasta": None,
                "pleno": False, "pageSize": PER_QUERY, "rowStart": 0, "tipoFirmanteId": None,
                "palabras": term, "pageSizeCombo": None, "ordenamiento": None,
            }).encode("utf-8")
            try:
                raw = http(CONGRESO_API, data=body, headers={
                    "Content-Type": "application/json", "Accept": "application/json",
                })
                payload = json.loads(raw.decode("utf-8"))
                bills = (payload.get("data") or {}).get("proyectos") or []
            except Exception as e:  # noqa: BLE001
                res.errors.append(label + ": " + str(e))
                continue
            for b in bills:
                titulo = clean(b.get("titulo") or "")
                if must and not relevant(titulo, must):
                    continue
                if title_must and not relevant(titulo, title_must):
                    continue
                if exclude and relevant(titulo, exclude):
                    continue
                if head_or_terms:
                    head = fold(titulo).replace("proyecto de ley que aprueba ", "")
                    if not (head.startswith(tuple(head_or_terms[0])) or relevant(titulo, head_or_terms[1])
                            or relevant(titulo, ["creditos suplementarios"])):
                        continue
                num = str(b.get("proyectoLey") or b.get("pleyNum") or "")
                estado = clean(b.get("desEstado") or "")
                autores = clean(b.get("autores") or "")
                ref = "Proyecto de Ley " + num
                res.docs.append(make_doc(
                    kind=kind, ref=ref, title=titulo.capitalize(),
                    published=str(b.get("fecPresentacion") or "")[:10],
                    excerpt=titulo.capitalize() + ". Estado: " + (estado or "?") + "."
                    + (" Autores: " + autores + "." if autores else ""),
                    url=CONGRESO_UI + "/" + str(b.get("perParId") or period) + "/" + str(b.get("pleyNum") or ""),
                    channel="Congreso", issuer="Congreso de la República",
                ))


# --------------------------------------------------------------------------- entry point


@dataclass
class WatchProfile:
    """What a watch tells the adapters: what to search for and what counts as relevant.

    keywords       searched one by one (generic words in GENERIC are never searched)
    also_match     make a publication relevant without being searched ('beca')
    gazette_query  the one precise El Peruano query (an acronym such as PRONABEC)
    institutions   gob.pe institution slugs whose legal norms are read ('pronabec', 'minedu')
    sector         the issuing sector as El Peruano names it ('educacion', 'salud')
    """
    keywords: list[str] = field(default_factory=list)
    also_match: list[str] = field(default_factory=list)
    gazette_query: str = ""
    institutions: list[str] = field(default_factory=list)
    sector: str = ""

    @classmethod
    def of(cls, spec: Any) -> "WatchProfile":
        """From a WatchProfile, a dict with the same keys, or a bare keyword list."""
        if isinstance(spec, WatchProfile):
            return spec
        if isinstance(spec, dict):
            return cls(
                keywords=[str(k) for k in spec.get("keywords") or [] if str(k).strip()],
                also_match=[str(k) for k in spec.get("also_match") or [] if str(k).strip()],
                gazette_query=str(spec.get("gazette_query") or "").strip(),
                institutions=[slug(i) for i in spec.get("institutions") or [] if slug(i)],
                sector=str(spec.get("sector") or "").strip(),
            )
        return cls(keywords=[str(k) for k in spec or [] if str(k).strip()])


def slug(institution: Any) -> str:
    """'gob.pe/institucion/minedu', 'MINEDU ' or 'minedu' -> 'minedu'."""
    s = fold(str(institution or "")).strip().strip("/")
    s = s.rsplit("/", 1)[-1]
    return re.sub(r"[^a-z0-9-]", "", s)


def fetch_live(kind: str, spec: Any, as_of: str = "") -> FetchResult:
    """Every live document a source of `kind` (budget | decree | motion) has for this
    watch (`spec`: a WatchProfile, a dict of its fields, or a bare keyword list),
    published within the lookback window ending `as_of` (default today).
    Deduplicated within the result; never raises."""
    res = FetchResult()
    prof = WatchProfile.of(spec)
    terms = specific_terms(prof.keywords)
    if prof.gazette_query and not any(fold(t) == fold(prof.gazette_query) for t in terms):
        terms = [prof.gazette_query] + terms
    if not terms:
        res.errors.append("the watch has no specific keywords to search for")
        return res
    match = terms + [t for t in prof.also_match if fold(t).strip()]
    end = as_of or _dt.date.today().isoformat()
    try:
        start = (_dt.date.fromisoformat(end) - _dt.timedelta(days=LOOKBACK_DAYS)).isoformat()
    except ValueError:
        start = ""
    # The gazette's full-text search is word-based and matches whole PDFs: the agency's
    # acronym (the profile's gazette query) is the one precise query. Summaries are then
    # filtered per source kind.
    ep_query = prof.gazette_query or terms[0]
    issuers = ([fold(prof.sector)] if prof.sector else []) + ["economia y finanzas"]
    try:
        if kind == "decree":
            # norms naming the programme or its agency: the gazette, and each watched
            # institution's own norms page (searched by the most specific terms, plus its latest)
            el_peruano(kind, ep_query, match, (start, end), res)
            for inst in prof.institutions:
                inst_terms = [t for t in terms if fold(t) != fold(inst)][:2] + [""]
                gob_pe(kind, inst, inst_terms, match, res)
        elif kind == "motion":
            # bills that name the programme (the annual budget bill is the budget source's)
            congreso(kind, terms[:4], [], res, exclude=[BUDGET_LAW])
        elif kind == "budget":
            # the annual budget bill and law, its companions and supplementary credits - not
            # every bill that amends one article of the current law, unless it names the topic
            congreso(kind, [BUDGET_LAW + " para el Año Fiscal"], [], res,
                     title_must=["presupuesto del sector publico para el ano fiscal"],
                     head_or_terms=(["ley de presupuesto", "ley de equilibrio", "ley de endeudamiento",
                                     "creditos suplementarios", "credito suplementario"],
                                    match + ([prof.sector] if prof.sector else [])))
            gob_pe(kind, "mef", [BUDGET_LAW], [], res, title_must=["presupuesto"])
            el_peruano(kind, ep_query, match, (start, end), res, issuers=issuers)
        else:
            res.errors.append("no live adapter for source kind '" + kind + "'")
    except Exception as e:  # noqa: BLE001 - belt and braces: adapters already catch
        log.exception("live fetch crashed")
        res.errors.append("adapter crashed: " + str(e))

    seen: set[str] = set()
    out: list[dict[str, Any]] = []
    for d in res.docs:
        if not d["published"] or d["published"] > end or (start and d["published"] < start):
            continue
        if d["key"] in seen or d["url"] in seen:
            continue
        seen.add(d["key"])
        seen.add(d["url"])
        out.append(d)
    res.docs = sorted(out, key=lambda d: d["published"], reverse=True)
    return res


if __name__ == "__main__":
    import sys

    # python3 -I core/adapters.py [keyword ...]   (default: the demo scholarship watch)
    kw = sys.argv[1:]
    spec: Any = kw or {
        "keywords": ["PRONABEC", "Generación del Bicentenario", "presupuesto"],
        "also_match": ["beca"], "gazette_query": "PRONABEC",
        "institutions": ["pronabec"], "sector": "educacion",
    }
    for k in ("budget", "decree", "motion"):
        r = fetch_live(k, spec)
        print("== " + k + ": " + str(len(r.docs)) + " document(s)")
        for d in r.docs:
            print("  " + d["published"] + "  " + d["ref"][:70] + "  [" + d["channel"] + "]")
            print("      " + d["url"])
        for e in r.errors:
            print("  ! " + e)
