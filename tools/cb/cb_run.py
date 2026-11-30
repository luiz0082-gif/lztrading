"""Roda backtests do CompressBreakout no terminal isolado C:\\VectraGuard_MT5_Tester.
Uso: python -X utf8 cb_run.py grade.json   (lista de {"name","params":{},"from","to"})
Saida: uma linha por teste. Relatorios .htm grandes sao apagados apos o parse."""
import json, os, re, subprocess, sys, time

T = r"C:\VectraGuard_MT5_Tester"
SET_DIR = os.path.join(T, "MQL5", "Profiles", "Tester")
EXPERT = r"CompressBreakout\CompressBreakout_XAUUSD_M1_v0.1.ex5"


def write16(path, text):
    with open(path, "wb") as f:
        f.write(b"\xff\xfe" + text.encode("utf-16-le"))


def clean(html):
    html = re.sub(r"<[^>]+>", " ", html)
    return re.sub(r"\s+", " ", html.replace("\xa0", " "))


def num(s):
    s = s.replace(" ", "")
    m = re.match(r"-?[\d.,]+", s)
    if not m:
        return None
    s = m.group(0)
    if "," in s and "." in s:
        s = s.replace(",", "")
    elif "," in s:
        s = s.replace(",", ".")
    try:
        return float(s)
    except ValueError:
        return None


def field(txt, label):
    m = re.search(re.escape(label) + r":?\s*(-?[\d ]+[.,]?\d*)", txt, re.I)
    return num(m.group(1)) if m else None


def parse(path):
    raw = open(path, "rb").read(600_000)
    txt = clean(raw.decode("utf-16", errors="ignore"))
    out = {}
    for k, lab in [("net", "Lucro Líquido Total"), ("pf", "Fator de Lucro"), ("trades", "Total de Negociações"),
                   ("exp", "Retorno Esperado (Payoff)"), ("avgw", "Média lucro da negociação"),
                   ("avgl", "Média perda na Negociação"), ("maxl", "Maior perda na Negociação")]:
        out[k] = field(txt, lab)
    m = re.search(r"Rebaixamento Máximo do Capital Líquido:? [\d ]+\.?\d* \(([\d.]+)%\)", txt)
    out["ddeq"] = float(m.group(1)) if m else None
    m = re.search(r"Negociações com Lucro \(% of total\):? (\d+) \(([\d.,]+)%\)", txt)
    out["win"] = float(m.group(2).replace(",", ".")) if m else None
    return out


def run(item):
    name = item["name"]
    lines = ["[Tester]"] if False else []
    st = "\r\n".join(f"{k}={v}" for k, v in item["params"].items()) + "\r\n"
    write16(os.path.join(SET_DIR, name + ".set"), st)
    ini = (f"[Tester]\r\nExpert={item.get('expert',EXPERT)}\r\nExpertParameters={name}.set\r\nSymbol=XAUUSD\r\nPeriod=M1\r\nModel=4\r\n"
           f"ExecutionMode=0\r\nOptimization=0\r\nFromDate={item['from']}\r\nToDate={item['to']}\r\nForwardMode=0\r\n"
           f"Deposit=100000\r\nCurrency=USD\r\nLeverage=500\r\nVisual=0\r\nReport={name}\r\nReplaceReport=1\r\nShutdownTerminal=1\r\n")
    ini_path = os.path.join(T, name + ".ini")
    write16(ini_path, ini)
    rep = os.path.join(T, name + ".htm")
    if os.path.exists(rep):
        os.remove(rep)
    t0 = time.time()
    # janela oculta (SW_HIDE) e prioridade baixa: nao rouba o foco nem trava o PC do usuario
    si = subprocess.STARTUPINFO()
    si.dwFlags |= subprocess.STARTF_USESHOWWINDOW
    si.wShowWindow = 0
    subprocess.run([os.path.join(T, "terminal64.exe"), "/portable", f"/config:{ini_path}"], timeout=3000,
                   startupinfo=si, creationflags=0x00004000 | 0x08000000)  # BELOW_NORMAL | NO_WINDOW
    if not os.path.exists(rep):
        return name, None, time.time() - t0
    r = parse(rep)
    if os.environ.get('CB_KEEP'): return name, r, time.time()-t0
    try:
        os.remove(rep)
        for ext in ("-holding.png", "-hst.png", "-mfemae.png", ".png"):
            p = os.path.join(T, name + ext)
            if os.path.exists(p):
                os.remove(p)
    except OSError:
        pass
    return name, r, time.time() - t0


if __name__ == "__main__":
    grid = json.load(open(sys.argv[1], encoding="utf-8"))
    for item in grid:
        name, r, dt = run(item)
        if r is None:
            print(f"{name} SEM RELATORIO ({dt:.0f}s)", flush=True)
            continue
        n = r["trades"] or 0
        per = (r["net"] / n) if (n and r["net"] is not None) else 0
        print(f"{name} net {r['net']} ops {r['trades']} PF {r['pf']} net/op {per:.3f} acerto {r['win']} mediaGanho {r['avgw']} mediaPerda {r['avgl']} maiorPerda {r['maxl']} DDeq% {r['ddeq']} ({dt:.0f}s)", flush=True)
