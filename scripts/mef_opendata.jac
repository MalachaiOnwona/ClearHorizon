"""Record META-level (finalidad) PIA for PRONABEC from MEF's open-data CSVs.

Consulta Amigable stops at activity level; MEF's open-data spending files carry
the finer META/FINALIDAD level, but each year is a ~9-10 GB CSV. This script
streams one file, keeps the rows of executing unit PROGRAMA NACIONAL DE BECAS
Y CREDITO EDUCATIVO, sums MONTO_PIA by finalidad, and writes a fixture with the
sha256 of the whole streamed file. It takes ~45 minutes per year at 3.5 MB/s.

    jac run scripts/mef_opendata.jac 2026 2026-Gasto-Diario.csv
"""
import sys;
import os;
import io;
import csv;
import json;
import time;
import hashlib;
import urllib.request;
import from collections { defaultdict }
import from core.env { PROJECT_DIR }
import from core.adapters.base { USER_AGENT }
import from core.fixtures { BANNER }

glob BASE: str = "https://fs.datosabiertos.mef.gob.pe/datastorefiles/",
     MARK: str = "PROGRAMA NACIONAL DE BECAS";

def extract(year: int, filename: str) -> str {
    url = BASE + filename;
    started = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime());
    whole = hashlib.sha256();
    agg: dict[str, float] = defaultdict(float);
    names: dict[str, str] = {};
    header: list[str] = [];
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT});
    with urllib.request.urlopen(req, timeout=120) as resp {
        buf = b"";
        while True {
            chunk = resp.read(1 << 20);
            if not chunk {
                break;
            }
            whole.update(chunk);
            buf += chunk;
            parts = buf.split(b"\n");
            buf = parts.pop();
            for raw in parts {
                line = raw.decode("utf-8", errors="replace");
                if not header {
                    header = next(csv.reader([line]));
                    continue;
                }
                if MARK not in line {
                    continue;
                }
                row = dict(zip(header, next(csv.reader([line]))));
                if MARK not in row.get("EJECUTORA_NOMBRE", "") {
                    continue;
                }
                key = "/".join([row["SEC_EJEC"], row["PRODUCTO_PROYECTO"], row["ACTIVIDAD_ACCION_OBRA"], row["FINALIDAD"]]);
                agg[key] += float(row.get("MONTO_PIA") or 0);
                names[key] = row.get("META_NOMBRE", "").strip();
            }
        }
    }
    lines = [{"key": k, "name": names[k], "pia": round(v, 2)} for (k, v) in sorted(agg.items()) if v];
    body = json.dumps({"year": year, "executing_unit": "117-1438 PROGRAMA NACIONAL DE BECAS Y CREDITO EDUCATIVO", "grain": "sec_ejec/product/activity/finalidad", "lines": lines}, ensure_ascii=False, sort_keys=True);
    rec = {
        "FIXTURE": BANNER,
        "source_key": "mef-opendata",
        "url": url,
        "retrieved_at": started,
        "source_file_sha256": whole.hexdigest(),
        "sha256": hashlib.sha256(body.encode("utf-8")).hexdigest(),
        "available_on": f"{year}-01-01",
        "content_type": "application/json; kind=budget_pia_meta",
        "meta": {"kind": "budget_pia_meta", "year": str(year), "note": f"streamed the full CSV, kept rows whose EJECUTORA_NOMBRE contains {MARK}, summed MONTO_PIA by FINALIDAD"},
        "body": body
    };
    out_dir = os.path.join(PROJECT_DIR, "fixtures", "mef-opendata");
    os.makedirs(out_dir, exist_ok=True);
    path = os.path.join(out_dir, f"budget_pia_meta-{year}-117-1438.json");
    with open(path, "w", encoding="utf-8") as fh {
        json.dump(rec, fh, ensure_ascii=False, indent=1);
    }
    return path;
}

with entry:__main__ {
    if len(sys.argv) < 3 {
        print("usage: jac run scripts/mef_opendata.jac <year> <file.csv>");
        sys.`exit(2);
    }
    print(extract(int(sys.argv[1]), sys.argv[2]));
}
