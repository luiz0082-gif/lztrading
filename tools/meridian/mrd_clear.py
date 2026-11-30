"""Roda o Meridian_B3 no tester da Clear (ticks reais) e resume os trades pelo CSV do proprio EA.
O terminal da Clear precisa estar FECHADO (com ele aberto o /config e ignorado).
Uso: python mrd_clear.py SIMBOLO "nome|k=v,k=v;nome2|..." "2026.10.15:2026.11.11,..." [deposito]
"""
import collections, csv, glob, os, re, shutil, subprocess, sys, time

TERM = r"C:\Program Files\Clear Investimentos MT5 Terminal\terminal64.exe"
DATA = r"C:\Users\luiz_\AppData\Roaming\MetaQuotes\Terminal\698B86206820B42976F30D28CAC50412"
FILES = r"C:\Users\luiz_\AppData\Roaming\MetaQuotes\Tester\698B86206820B42976F30D28CAC50412\Agent-127.0.0.1-3000\MQL5\Files"
EA = os.environ.get("MRD_EA", "Meridian_B3")   # Meridian_B3 (intradiario) ou Meridian_B3_HFT
SRC = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "MQL5", "Experts", "Meridian_B3", EA + ".mq5")


def write16(path, text):
    with open(path, "wb") as f:
        f.write(b"\xff\xfe" + text.encode("utf-16-le"))


def defaults():
    src = open(SRC, encoding="utf-8").read()
    en = {"LOT_FIXED": "0", "LOT_RISK_PCT": "1"}
    d = collections.OrderedDict()
    for m in re.finditer(r'^input\s+\w+\s+(\w+)\s*=\s*([^;]+);', src, re.M):
        v = m.group(2).strip().strip('"')
        d[m.group(1)] = en.get(v, v)
    return d


def stats(rows):
    net = [float(r["net"]) for r in rows]
    w = [x for x in net if x > 0]; l = [x for x in net if x <= 0]
    pf = (sum(w) / -sum(l)) if l and sum(l) < 0 else 0.0
    eq = 0.0; peak = 0.0; dd = 0.0; streak = 0; mx = 0
    for x in net:
        eq += x; peak = max(peak, eq); dd = max(dd, peak - eq)
        streak = streak + 1 if x <= 0 else 0; mx = max(mx, streak)
    days = collections.defaultdict(float)
    for r in rows: days[r["open_time"][:10]] += float(r["net"])
    dpos = sum(1 for v in days.values() if v > 0)
    return dict(n=len(net), net=sum(net), win=100 * len(w) / max(1, len(net)), pf=pf, aw=sum(w) / max(1, len(w)), al=sum(l) / max(1, len(l)),
                worst=min(net) if net else 0, dd=dd, streak=mx, exp=sum(net) / max(1, len(net)), days=len(days), dpos=dpos,
                worst_day=min(days.values()) if days else 0)


if __name__ == "__main__":
    sym = sys.argv[1]
    deposit = sys.argv[4] if len(sys.argv) > 4 else "20000"
    periods = [tuple(x.split(":")) for x in sys.argv[3].split(",")]
    si = subprocess.STARTUPINFO(); si.dwFlags |= subprocess.STARTF_USESHOWWINDOW; si.wShowWindow = 0
    for v in sys.argv[2].split(";"):
        name, _, kv = v.partition("|")
        p = defaults()
        p["InpShowPanel"] = "false"
        for item in filter(None, kv.split(",")):
            k, x = item.split("=", 1)
            if k not in p: print("PARAMETRO DESCONHECIDO", k); sys.exit(1)
            p[k] = x
        allrows = []
        for (fr, to) in periods:
            run = f"MRD_{name}_{fr.replace('.', '')}"
            p["InpTelemetryRoot"] = run
            shutil.rmtree(os.path.join(FILES, run), ignore_errors=True)
            write16(os.path.join(DATA, "MQL5", "Profiles", "Tester", run + ".set"), "\r\n".join(f"{k}={x}" for k, x in p.items()) + "\r\n")
            ini = (f"[Tester]\r\nExpert=Meridian_B3\\{EA}\r\nExpertParameters={run}.set\r\nSymbol={sym}\r\nPeriod=M1\r\nModel=4\r\nExecutionMode={os.environ.get('MRD_EXEC', '0')}\r\n"
                   f"Optimization=0\r\nFromDate={fr}\r\nToDate={to}\r\nForwardMode=0\r\nDeposit={deposit}\r\nCurrency=BRL\r\nLeverage=100\r\nVisual=0\r\n"
                   f"Report={run}\r\nReplaceReport=1\r\nShutdownTerminal=1\r\n")
            ini_path = os.path.join(DATA, run + ".ini"); write16(ini_path, ini)
            t0 = time.time()
            try:
                subprocess.run([TERM, f"/config:{ini_path}"], timeout=2400, startupinfo=si, creationflags=0x00004000)
            except subprocess.TimeoutExpired:
                print(name, fr, "TIMEOUT", flush=True); continue
            rows = []
            for f in glob.glob(os.path.join(FILES, run, "*", "trades.csv")):
                rows += list(csv.DictReader(open(f, encoding="latin-1")))
            rep = os.path.exists(os.path.join(DATA, run + ".htm"))
            for ext in (".png", "-holding.png", "-hst.png", "-mfemae.png", ".ini"):
                try: os.remove(os.path.join(DATA, run + ext))
                except OSError: pass
            s = stats(rows)
            ex = collections.Counter(r["exit_reason"] for r in rows).most_common(4)
            print(f"{name:12s} {fr}-{to} ({time.time()-t0:4.0f}s rel={int(rep)}) ops {s['n']:3d} net {s['net']:8.1f} acerto {s['win']:4.0f}% PF {s['pf']:4.2f} "
                  f"ganho {s['aw']:6.1f} perda {s['al']:6.1f} pior {s['worst']:7.1f} DD {s['dd']:7.1f} dias+ {s['dpos']}/{s['days']} {ex}", flush=True)
            mm = collections.defaultdict(lambda: [0, 0.0])
            for r in rows: mm[r["open_time"][:7]][0] += 1; mm[r["open_time"][:7]][1] += float(r["net"])
            if len(mm) > 1: print("             por mes:", {k[5:]: (v[0], round(v[1])) for k, v in sorted(mm.items())}, flush=True)
            allrows += rows
        if len(periods) > 1:
            s = stats(allrows)
            print(f"{name:12s} TOTAL ops {s['n']:3d} net {s['net']:8.1f} PF {s['pf']:4.2f} exp/op {s['exp']:6.2f} DD {s['dd']:7.1f} seq_perdas {s['streak']} pior_dia {s['worst_day']:7.1f}", flush=True)
