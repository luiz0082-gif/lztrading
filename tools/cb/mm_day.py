r"""MM120 B3: backtest dia a dia (R$700 por dia) no terminal isolado C:\ClearMM_Tester (oculto, 3 nucleos).
Uso: python -X utf8 mm_day.py 2026.10.13 2026.11.12  -> imprime 1 linha por dia e grava mm_day.json"""
import ctypes, datetime as dt, json, os, re, subprocess, sys, time
T = r"C:\ClearMM_Tester"
TPL = os.path.expandvars(r"%APPDATA%\MetaQuotes\Terminal\698B86206820B42976F30D28CAC50412\MQL5\Profiles\Tester\MicroMomentum_B3_v120.WINZ26.M1.20261013_20261102.400.ini")
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "mm_day.json")

def read16(p):
    b = open(p, "rb").read()
    return b.decode("utf-16" if b[:2] in (b"\xff\xfe", b"\xfe\xff") else "utf-8", errors="ignore")
def write16(p, s):
    open(p, "wb").write(b"\xff\xfe" + s.encode("utf-16-le"))
f = lambda s: float(s.replace(" ", "").replace("\xa0", ""))

def parse(path):
    t = read16(path); d = []
    for r in re.findall(r"<tr[^>]*>(.*?)</tr>", t[t.find("Ofertas"):], flags=re.S):
        c = [re.sub(r"<[^>]+>", "", x).strip() for x in re.findall(r"<t[dh][^>]*>(.*?)</t[dh]>", r, flags=re.S)]
        if len(c) >= 12 and re.match(r"\d{4}\.", c[0]):
            d.append(c)
    bal = [(c[0], f(c[11])) for c in d]
    outs = [f(c[10]) for c in d if c[4] == "out"]
    ents = [f(c[5]) for c in d if c[4] == "in"]
    zero = sum(1 for c in d if c[3] != "balance" and c[6] in ("0", "0.0"))
    return bal, outs, ents, zero

def run(day, to=None):
    d0 = dt.datetime.strptime(day, "%Y.%m.%d"); d1 = to or (d0 + dt.timedelta(days=1)).strftime("%Y.%m.%d")
    name = "mmday_" + day.replace(".", "")
    ini = read16(TPL)
    ini = re.sub(r"(?m)^FromDate=.*$", f"FromDate={day}", ini)
    ini = re.sub(r"(?m)^ToDate=.*$", f"ToDate={d1}", ini)
    ini = re.sub(r"(?m)^Visual=.*$", "Visual=0", ini)
    ini = re.sub(r"(?m)^Deposit=.*$", "Deposit=700", ini)
    ini = re.sub(r"(?m)^;.*\r?\n", "", ini)
    ini = ini.replace("[Tester]", f"[Tester]\r\nReport={name}\r\nReplaceReport=1\r\nShutdownTerminal=1", 1)
    ip = os.path.join(T, name + ".ini"); write16(ip, ini)
    rep = os.path.join(T, name + ".htm")
    if os.path.exists(rep): os.remove(rep)
    si = subprocess.STARTUPINFO(); si.dwFlags |= subprocess.STARTF_USESHOWWINDOW; si.wShowWindow = 0
    p = subprocess.Popen([os.path.join(T, "terminal64.exe"), "/portable", f"/config:{ip}"], startupinfo=si, creationflags=0x00004000 | 0x08000000)
    try: ctypes.windll.kernel32.SetProcessAffinityMask(int(p._handle), 3584)
    except Exception: pass
    t0 = time.time()
    try: p.wait(timeout=1500)
    except subprocess.TimeoutExpired: p.kill(); return day, None, time.time() - t0
    if not os.path.exists(rep): return day, None, time.time() - t0
    try: res = parse(rep)
    finally:
        for ext in (".htm", ".png", "-holding.png", "-hst.png", "-mfemae.png"):
            q = os.path.join(T, name + ext)
            if os.path.exists(q):
                try: os.remove(q)
                except OSError: pass
        try: os.remove(ip)
        except OSError: pass
    return day, res, time.time() - t0

if __name__ == "__main__":
    a = dt.datetime.strptime(sys.argv[1], "%Y.%m.%d"); b = dt.datetime.strptime(sys.argv[2], "%Y.%m.%d")
    out = json.load(open(OUT)) if os.path.exists(OUT) else {}
    while a <= b:
        day = a.strftime("%Y.%m.%d"); a += dt.timedelta(days=1)
        if a.weekday() == 0 and False: pass
        if dt.datetime.strptime(day, "%Y.%m.%d").weekday() >= 5 or day in out: continue
        day, res, secs = run(day)
        if res is None:
            print(day, "SEM RELATORIO", f"({secs:.0f}s)", flush=True); continue
        bal, outs, ents, zero = res
        if len(bal) <= 1:
            out[day] = {"trades": 0}; print(day, "sem operacoes (feriado/sem dados)", f"({secs:.0f}s)", flush=True)
        else:
            v = [x[1] for x in bal]
            out[day] = {"trades": len(outs), "final": v[-1], "min": min(v), "max": max(v), "lots": max(ents) if ents else 0, "zero_price": zero}
            print(day, f"ops {len(outs)} final {v[-1]:.0f} min {min(v):.0f} max {max(v):.0f} preco0 {zero} ({secs:.0f}s)", flush=True)
        json.dump(out, open(OUT, "w"), indent=1)
