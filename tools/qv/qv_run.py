r"""QuatroVelas_B3: backtests no terminal ISOLADO C:\ClearMM_Tester (portatil, oculto). Nao toca no terminal do usuario.
Uso: python -X utf8 qv_run.py grade.json out.jsonl
grade.json = {"expert","symbol","from","to","base":{param:valor},"tests":[{"name","params":{}}]}"""
import ctypes, datetime as dt, json, os, re, statistics, subprocess, sys, time
T = r"C:\ClearMM_Tester"
SETD = os.path.join(T, "MQL5", "Profiles", "Tester")

def w16(p, s): open(p, "wb").write(b"\xff\xfe" + s.encode("utf-16-le"))
def r16(p):
    b = open(p, "rb").read()
    return b.decode("utf-16" if b[:2] in (b"\xff\xfe", b"\xfe\xff") else "utf-8", errors="ignore")
num = lambda s: float(s.replace(" ", "").replace("\xa0", "").replace(",", "")) if s.strip() not in ("", "-") else 0.0

def parse(path, deposit):
    t = r16(path)
    plain = re.sub(r"\s+", " ", re.sub(r"<[^>]+>", " ", t.replace("\xa0", " ")))
    dd = re.search(r"Rebaixamento M[aá]ximo do Capital L[ií]quido:? ([\d ]+\.?\d*) \(([\d.]+)%\)", plain)
    deals = []
    for r in re.findall(r"<tr[^>]*>(.*?)</tr>", t[t.find("Ofertas"):], flags=re.S):
        c = [re.sub(r"<[^>]+>", "", x).strip() for x in re.findall(r"<t[dh][^>]*>(.*?)</t[dh]>", r, flags=re.S)]
        if len(c) >= 13 and re.match(r"\d{4}\.", c[0]) and c[3] in ("buy", "sell"):
            deals.append(c)
    outs = [(c[0], num(c[10]) + num(c[8]) + num(c[9]), c[12]) for c in deals if c[4] == "out"]
    ents = [c for c in deals if c[4] == "in"]
    global SIDE; SIDE = {k: [sum(1 for c in deals if c[4] == "out" and c[3] == s), round(sum(num(c[10]) for c in deals if c[4] == "out" and c[3] == s), 1)] for k, s in (("compra", "sell"), ("venda", "buy"))}
    zero = sum(1 for c in deals if c[6] in ("0", "0.0", "0.00000"))
    return outs, len(ents), zero, (float(dd.group(2)) if dd else None), (num(dd.group(1)) if dd else None)

def summarize(outs, nin, zero, ddp, ddv):
    p = [o[1] for o in outs]
    if not p: return {"trades": 0}
    g = sum(x for x in p if x > 0); l = -sum(x for x in p if x < 0)
    days = {}
    for d, v, _ in outs: days[d[:10]] = days.get(d[:10], 0) + v
    ks = sorted(days); half = len(ks) // 2
    eod = [v for _, v, c in outs if "EOD" in c]
    return {"net": round(sum(p), 2), "trades": len(p), "entries": nin, "pf": round(g / l, 2) if l else None,
            "hit": round(100 * sum(1 for x in p if x > 0) / len(p), 1),
            "avgw": round(g / max(1, sum(1 for x in p if x > 0)), 1), "avgl": round(-l / max(1, sum(1 for x in p if x < 0)), 1),
            "worst": round(min(p), 1), "eod_n": len(eod), "eod_sum": round(sum(eod), 1),
            "dd_pct": ddp, "dd_val": ddv, "days": len(ks), "daylist": {k: round(days[k], 1) for k in ks}, "days_neg": sum(1 for k in ks if days[k] < 0),
            "h1": round(sum(days[k] for k in ks[:half]), 1), "h2": round(sum(days[k] for k in ks[half:]), 1), "zero_price": zero}

def run(g, item, keep=False):
    name = "qv_" + re.sub(r"\W", "_", item["name"])
    par = dict(g["base"]); par.update(item.get("params", {}))
    w16(os.path.join(SETD, name + ".set"), "\r\n".join(f"{k}={v}" for k, v in par.items()) + "\r\n")
    ini = ("[Common]\r\nProxyEnable=1\r\nProxyType=0\r\nProxyAddress=127.0.0.1:9\r\n[Tester]\r\n"
           f"Expert={item.get('expert', g['expert'])}\r\nExpertParameters={name}.set\r\nSymbol={g['symbol']}\r\nPeriod={g.get('period','M1')}\r\nModel=4\r\nExecutionMode=10\r\n"
           f"Optimization=0\r\nFromDate={item.get('from', g['from'])}\r\nToDate={item.get('to', g['to'])}\r\nForwardMode=0\r\nDeposit={g.get('deposit',100000)}\r\n"
           f"Currency=BRL\r\nLeverage=100\r\nVisual=0\r\nReport={name}\r\nReplaceReport=1\r\nShutdownTerminal=1\r\n")
    ip = os.path.join(T, name + ".ini"); w16(ip, ini)
    rep = os.path.join(T, name + ".htm")
    if os.path.exists(rep): os.remove(rep)
    si = subprocess.STARTUPINFO(); si.dwFlags |= subprocess.STARTF_USESHOWWINDOW; si.wShowWindow = 0
    t0 = time.time()
    p = subprocess.Popen([os.path.join(T, "terminal64.exe"), "/portable", f"/config:{ip}"], startupinfo=si, creationflags=0x00004000 | 0x08000000)
    try: ctypes.windll.kernel32.SetProcessAffinityMask(int(p._handle), 3584)
    except Exception: pass
    try: p.wait(timeout=2400)
    except subprocess.TimeoutExpired: p.kill(); return {"name": item["name"], "erro": "timeout"}
    if not os.path.exists(rep): return {"name": item["name"], "erro": "sem relatorio", "secs": round(time.time() - t0)}
    res = summarize(*parse(rep, g.get("deposit", 100000)))
    res.update(name=item["name"], secs=round(time.time() - t0))
    if not keep:
        for ext in (".htm", ".png", "-holding.png", "-hst.png", "-mfemae.png"):
            q = os.path.join(T, name + ext)
            if os.path.exists(q):
                try: os.remove(q)
                except OSError: pass
    try: os.remove(ip)
    except OSError: pass
    return res

if __name__ == "__main__":
    g = json.load(open(sys.argv[1], encoding="utf-8")); out = sys.argv[2]
    done = {json.loads(l)["name"] for l in open(out, encoding="utf-8")} if os.path.exists(out) else set()
    for it in g["tests"]:
        if it["name"] in done: continue
        res = run(g, it, keep=bool(g.get("keep")))
        res["params"] = it.get("params", {})
        print(json.dumps(res, ensure_ascii=False), flush=True)
        open(out, "a", encoding="utf-8").write(json.dumps(res, ensure_ascii=False) + "\n")
