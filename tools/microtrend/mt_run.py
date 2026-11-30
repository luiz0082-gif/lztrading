"""Roda backtests do MicroTrend WIN no tester da Clear (terminal precisa estar FECHADO).
Uso: python -X utf8 mt_run.py grade.json out.csv
grade.json = lista de {"name","expert","params":{Inp:valor},"from","to"}
Um teste por vez, janela oculta, prioridade baixa. Confere no Diario do tester se o teste de fato iniciou
(se a Clear abrir normal, mata a instancia lancada por aqui e tenta de novo).
Saida: uma linha por teste em out.csv (parse do relatorio .htm)."""
import csv, glob, json, os, re, subprocess, sys, time

TERM = r"C:\Program Files\Clear Investimentos MT5 Terminal\terminal64.exe"
DATA = r"C:\Users\luiz_\AppData\Roaming\MetaQuotes\Terminal\698B86206820B42976F30D28CAC50412"
SET_DIR = os.path.join(DATA, "MQL5", "Profiles", "Tester")
TLOG = os.path.join(DATA, "Tester", "logs")


def w16(path, text):
    with open(path, "wb") as f:
        f.write(b"\xff\xfe" + text.encode("utf-16-le"))


def clean(h):
    h = re.sub(r"<[^>]+>", " ", h.replace("\xa0", " "))
    return re.sub(r"\s+", " ", h)


def num(s):
    s = s.replace(" ", "")
    m = re.match(r"-?[\d.,]+", s)
    if not m:
        return None
    s = m.group(0)
    s = s.replace(",", "") if ("," in s and "." in s) else s.replace(",", ".")
    try:
        return float(s)
    except ValueError:
        return None


def field(t, lab):
    m = re.search(re.escape(lab) + r":?\s*(-?[\d ]+[.,]?\d*)", t, re.I)
    return num(m.group(1)) if m else None


def parse(path):
    t = clean(open(path, "rb").read().decode("utf-16", errors="ignore"))
    o = {}
    for k, lab in [("net", "Lucro Líquido Total"), ("gross_win", "Lucro Bruto"), ("gross_loss", "Perda Bruta"),
                   ("pf", "Fator de Lucro"), ("trades", "Total de Negociações"), ("exp", "Retorno Esperado (Payoff)"),
                   ("avgw", "Média lucro da negociação"), ("avgl", "Média perda na Negociação"),
                   ("maxl", "Maior perda na Negociação")]:
        o[k] = field(t, lab)
    m = re.search(r"Rebaixamento Máximo do Saldo:? [\d ]+\.?\d* \(([\d.]+)%\)", t)
    o["dd_bal_pct"] = float(m.group(1)) if m else None
    m = re.search(r"Rebaixamento Máximo do Saldo:? ([\d ]+\.?\d*)", t)
    o["dd_bal"] = num(m.group(1)) if m else None
    m = re.search(r"Negociações com Lucro \(% of total\):? (\d+) \(([\d.,]+)%\)", t)
    o["win_pct"] = float(m.group(2).replace(",", ".")) if m else None
    return o


def tester_log_mtime():
    fs = glob.glob(os.path.join(TLOG, "*.log"))
    return max((os.path.getmtime(f) for f in fs), default=0)


def clear_running():
    out = subprocess.run(["powershell", "-NoProfile", "-c",
                          "Get-Process terminal64 -ea 0 | Where-Object {$_.Path -like '*Clear Investimentos*'} | Select -Expand Id"],
                         capture_output=True, text=True).stdout.split()
    return bool(out)


def launch(ini):
    si = subprocess.STARTUPINFO()
    si.dwFlags |= subprocess.STARTF_USESHOWWINDOW
    si.wShowWindow = 0
    return subprocess.Popen([TERM, f"/config:{ini}"], startupinfo=si, creationflags=0x00004000 | 0x08000000)


def run(it):
    name = it["name"]
    sets = "\r\n".join(f"{k}={v}" for k, v in it["params"].items()) + "\r\n"
    w16(os.path.join(SET_DIR, name + ".set"), sets)
    ini = (f"[Tester]\r\nExpert={it['expert']}\r\nExpertParameters={name}.set\r\nSymbol=WINZ26\r\nPeriod=M1\r\nModel=4\r\n"
           f"ExecutionMode=0\r\nOptimization=0\r\nFromDate={it['from']}\r\nToDate={it['to']}\r\nForwardMode=0\r\n"
           f"Deposit=100000\r\nCurrency=BRL\r\nLeverage=100\r\nVisual=0\r\nReport={name}\r\nReplaceReport=1\r\nShutdownTerminal=1\r\n")
    ini_path = os.path.join(DATA, name + ".ini")
    w16(ini_path, ini)
    rep = os.path.join(DATA, name + ".htm")
    for attempt in range(3):
        if os.path.exists(rep):
            os.remove(rep)
        while clear_running():
            print("   Clear aberta: feche o terminal Clear (aguardando 30 s)", flush=True)
            time.sleep(30)
        time.sleep(15)
        t0 = time.time()
        p = launch(ini_path)
        started = False
        while p.poll() is None:
            time.sleep(5)
            if not started and tester_log_mtime() > t0:
                started = True
            if not started and time.time() - t0 > 100:
                print("   teste nao iniciou; encerrando instancia lancada e tentando de novo", flush=True)
                p.kill()
                break
            if time.time() - t0 > 3000:
                p.kill()
                break
        if os.path.exists(rep):
            return parse(rep), time.time() - t0
        time.sleep(10)
    return None, 0


def main():
    grade = json.load(open(sys.argv[1], encoding="utf-8"))
    out = sys.argv[2]
    done = set()
    if os.path.exists(out):
        done = {r["name"] for r in csv.DictReader(open(out, encoding="utf-8"), delimiter=";")}
    cols = ["name", "from", "to", "net", "trades", "win_pct", "pf", "exp", "avgw", "avgl", "maxl", "dd_bal", "dd_bal_pct", "secs", "params"]
    new = not os.path.exists(out)
    with open(out, "a", newline="", encoding="utf-8") as f:
        wr = csv.DictWriter(f, fieldnames=cols, delimiter=";", extrasaction="ignore")
        if new:
            wr.writeheader()
        for it in grade:
            if it["name"] in done:
                continue
            r, secs = run(it)
            if r is None:
                print(f"{it['name']}: SEM RELATORIO", flush=True)
                continue
            row = dict(r, name=it["name"], secs=int(secs), params=json.dumps(it["params"]))
            row["from"], row["to"] = it["from"], it["to"]
            wr.writerow(row)
            f.flush()
            print(f"{it['name']}: net={r['net']} trades={r['trades']} win={r['win_pct']} pf={r['pf']} dd={r['dd_bal']} ({int(secs)}s)", flush=True)


if __name__ == "__main__":
    main()
