"""Resume os relatorios HTML do tester (bateria CAL_*) em CSV + tabela por EA.

Uso: python summarize_calib.py [pasta_dos_relatorios]   (padrao: docs/relatorios/calibracao)
Le o relatorio em portugues da Clear: lucro liquido, fator de lucro, rebaixamento, trades, % acerto e o resultado por dia
(somando 'Lucro' das negociacoes de saida). Nao interpreta: so organiza para comparar candidatos contra a BASE do mesmo EA.
"""
import csv, glob, os, re, sys
from collections import defaultdict

ROOT = r"C:\Users\luiz_\OneDrive\Área de Trabalho Luiz\EA & INDICADOR\EA MT5\lztrading"
DEF = os.path.join(ROOT, "docs", "relatorios", "calibracao")


def num(x):
    if x is None:
        return None
    m = re.search(r"-?\d[\d ]*(?:[.,]\d+)?", x.replace("\xa0", " "))
    if not m:
        return None
    t = m.group(0).replace(" ", "").replace(",", ".")
    try:
        return float(t)
    except ValueError:
        return None


def parse(path):
    raw = open(path, "rb").read()
    th = raw.decode("utf-16", errors="ignore") if raw[:2] in (b"\xff\xfe", b"\xfe\xff") else raw.decode("utf-8", errors="ignore")
    rows = re.findall(r"<tr[^>]*>(.*?)</tr>", th, re.S)
    cells_rows = [[re.sub(r"\s+", " ", re.sub(r"<[^>]+>", "", c)).strip() for c in re.findall(r"<t[dh][^>]*>(.*?)</t[dh]>", r, re.S)] for r in rows]
    flat = [c for r in cells_rows for c in r]
    def val(label):
        for i, c in enumerate(flat):
            if c.startswith(label) and i + 1 < len(flat):
                return flat[i + 1]
        return None
    res = {
        "lucro_liquido": num(val("Lucro Líquido Total")),
        "fator_lucro": num(val("Fator de Lucro")),
        "dd_capital": num(val("Rebaixamento Máximo do Capital Líquido")),
        "dd_capital_pct": None,
        "trades": num(val("Total de Negociações")),
        "acerto_pct": None,
        "lucro_medio": num(val("Média lucro da negociação")),
        "perda_media": num(val("Média perda na Negociação")),
        "maior_perda": num(val("Maior perda na Negociação")),
        "tempo_max_pos": val("Tempo máximo de duração da posição"),
    }
    v = val("Rebaixamento Máximo do Capital Líquido")
    if v:
        m = re.search(r"\(([\d.,]+)%\)", v)
        res["dd_capital_pct"] = num(m.group(1)) if m else None
    v = val("Negociações com Lucro")
    if v:
        m = re.search(r"\(([\d.,]+)%\)", v)
        res["acerto_pct"] = num(m.group(1)) if m else None
    day = defaultdict(float)
    for c in cells_rows:
        if len(c) >= 12 and re.match(r"\d{4}\.\d\d\.\d\d \d\d:\d\d:\d\d", c[0]) and c[4].lower() == "out":
            p = num(c[10])
            if p is not None:
                day[c[0][:10]] += p
    res["dias"] = len(day)
    res["dias_positivos"] = sum(1 for v in day.values() if v > 0)
    res["pior_dia"] = min(day.values()) if day else None
    res["melhor_dia"] = max(day.values()) if day else None
    return res


def main():
    folder = sys.argv[1] if len(sys.argv) > 1 else DEF
    files = sorted(glob.glob(os.path.join(folder, "CAL_*.htm")) + glob.glob(os.path.join(folder, "CAL_*.html")))
    if not files:
        print("nenhum relatorio CAL_*.htm em", folder)
        return
    out = []
    for f in files:
        name = os.path.splitext(os.path.basename(f))[0]
        _, ea, cand = (name.split("_", 2) + ["", ""])[:3]
        r = parse(f)
        r.update(run=name, ea=ea, candidato=cand)
        out.append(r)
    cols = ["run", "ea", "candidato", "lucro_liquido", "trades", "acerto_pct", "fator_lucro", "dd_capital", "dd_capital_pct",
            "lucro_medio", "perda_media", "maior_perda", "dias", "dias_positivos", "pior_dia", "melhor_dia", "tempo_max_pos"]
    with open(os.path.join(folder, "resumo.csv"), "w", newline="", encoding="utf-8-sig") as fh:
        w = csv.DictWriter(fh, fieldnames=cols, delimiter=";", extrasaction="ignore")
        w.writeheader()
        w.writerows(out)
    by = defaultdict(list)
    for r in out:
        by[r["ea"]].append(r)
    for ea, rs in by.items():
        base = next((x for x in rs if x["candidato"] == "BASE"), None)
        print("\n== %s" % ea)
        print("%-10s %9s %6s %6s %5s %9s %8s %9s %s" % ("candidato", "lucro R$", "trades", "acert%", "PF", "DDcap R$", "pior dia", "maior perda", "vs BASE"))
        for r in rs:
            d = ""
            if base and r is not base and r["lucro_liquido"] is not None and base["lucro_liquido"] is not None:
                d = "%+.0f" % (r["lucro_liquido"] - base["lucro_liquido"])
            print("%-10s %9s %6s %6s %5s %9s %8s %9s %s" % (r["candidato"], r["lucro_liquido"], r["trades"], r["acerto_pct"], r["fator_lucro"],
                  r["dd_capital"], None if r["pior_dia"] is None else round(r["pior_dia"]), r["maior_perda"], d))
    print("\nCSV:", os.path.join(folder, "resumo.csv"))


if __name__ == "__main__":
    main()
