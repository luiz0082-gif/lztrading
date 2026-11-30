"""Benchmark do MicroMomentum_B3_v112 no tester da Clear com os parametros que rodam ao vivo (params.csv), 1 contrato.
Uso: python mm_bench.py SIMBOLO "nome|k=v;..." "from:to,..."   (terminal da Clear FECHADO)"""
import collections, csv, glob, os, re, shutil, subprocess, sys, time
sys.path.insert(0, os.path.dirname(__file__))
from mrd_clear import TERM, DATA, FILES, write16, stats

SRC = os.path.join(DATA, "MQL5", "Experts", "MicroMomentum_B3_v112.mq5")
LIVE = os.path.join(DATA, "MQL5", "Files", "MicroMomentum_B3", "WINZ26_3001", "20261112", "S090026", "params.csv")


def params():
    src = open(SRC, encoding="utf-8", errors="replace").read()
    enums = {}
    for m in re.finditer(r'enum\s+\w+\s*\{(.*?)\};', src, re.S):
        val = 0
        for item in m.group(1).split(','):
            item = re.sub(r'//.*', '', item).strip()
            mm = re.match(r'(\w+)\s*(?:=\s*(-?\d+))?', item)
            if not mm: continue
            if mm.group(2) is not None: val = int(mm.group(2))
            enums[mm.group(1)] = str(val); val += 1
    d = collections.OrderedDict()
    for m in re.finditer(r'^input\s+\w+\s+(\w+)\s*=\s*([^;]+);', src, re.M):
        v = m.group(2).strip().strip('"'); d[m.group(1)] = enums.get(v, v)
    live = {}
    for r in csv.reader(open(LIVE, encoding="utf-8", errors="replace")):
        if len(r) >= 6: live[r[4]] = r[5].strip()
    for k in d:
        if k in live: d[k] = enums.get(live[k], live[k])
    return d


if __name__ == "__main__":
    sym = sys.argv[1]
    periods = [tuple(x.split(":")) for x in sys.argv[3].split(",")]
    si = subprocess.STARTUPINFO(); si.dwFlags |= subprocess.STARTF_USESHOWWINDOW; si.wShowWindow = 0
    for v in sys.argv[2].split(";"):
        name, _, kv = v.partition("|")
        p = params()
        p["InpLogEveryTick"] = "false"; p["InpShowPanel"] = "false"; p["InpMagicNumber"] = "993001"
        for item in filter(None, kv.split(",")):
            k, x = item.split("=", 1)
            if k not in p: print("PARAMETRO DESCONHECIDO", k); sys.exit(1)
            p[k] = x
        for (fr, to) in periods:
            run = f"MMB_{name}_{fr.replace('.', '')}"
            p["InpTelemetryRoot"] = run
            shutil.rmtree(os.path.join(FILES, run), ignore_errors=True)
            write16(os.path.join(DATA, "MQL5", "Profiles", "Tester", run + ".set"), "\r\n".join(f"{k}={x}" for k, x in p.items()) + "\r\n")
            ini = (f"[Tester]\r\nExpert=MicroMomentum_B3_v112\r\nExpertParameters={run}.set\r\nSymbol={sym}\r\nPeriod=M1\r\nModel=4\r\nExecutionMode=0\r\n"
                   f"Optimization=0\r\nFromDate={fr}\r\nToDate={to}\r\nForwardMode=0\r\nDeposit=20000\r\nCurrency=BRL\r\nLeverage=100\r\nVisual=0\r\n"
                   f"Report={run}\r\nReplaceReport=1\r\nShutdownTerminal=1\r\n")
            ini_path = os.path.join(DATA, run + ".ini"); write16(ini_path, ini)
            t0 = time.time()
            try:
                subprocess.run([TERM, f"/config:{ini_path}"], timeout=3000, startupinfo=si, creationflags=0x00004000)
            except subprocess.TimeoutExpired:
                print(name, fr, "TIMEOUT", flush=True); continue
            rows = []
            for f in glob.glob(os.path.join(FILES, run, "**", "trades.csv"), recursive=True):
                rows += list(csv.DictReader(open(f, encoding="latin-1")))
            for ext in (".png", "-holding.png", "-hst.png", "-mfemae.png", ".ini", ".htm"):
                try: os.remove(os.path.join(DATA, run + ext))
                except OSError: pass
            s = stats(rows)
            ex = collections.Counter(r["exit_reason"] for r in rows)
            exnet = collections.defaultdict(float)
            for r in rows: exnet[r["exit_reason"]] += float(r["net"])
            print(f"{name:10s} {fr}-{to} ({time.time()-t0:4.0f}s) ops {s['n']:4d} net {s['net']:9.1f} acerto {s['win']:4.0f}% PF {s['pf']:5.2f} ganho {s['aw']:6.1f} perda {s['al']:7.1f} "
                  f"pior {s['worst']:8.1f} DD {s['dd']:8.1f} dias+ {s['dpos']}/{s['days']} net/dia {s['net']/max(1,s['days']):7.1f} pior_dia {s['worst_day']:8.1f}", flush=True)
            print("           saidas:", {k: (ex[k], round(exnet[k])) for k in ex}, flush=True)
            mae = sorted(float(r["mae_pts"]) for r in rows if r.get("mae_pts"))
            if mae: print("           MAE pts: mediana %.0f  p05 %.0f  min %.0f" % (mae[len(mae)//2], mae[int(0.05*len(mae))], mae[0]), flush=True)
