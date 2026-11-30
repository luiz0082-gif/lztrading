r"""Mesmos testes, na PLATAFORMA DO USUARIO (Clear DEMO). Exige terminal fechado. Uso: qv_user.py grade.json out.jsonl"""
import json, os, re, subprocess, sys, time
import qv_run as q
EXE = r"C:\Program Files\Clear Investimentos MT5 Terminal\terminal64.exe"
D = os.path.expandvars(r"%APPDATA%\MetaQuotes\Terminal\698B86206820B42976F30D28CAC50412")
def running():
    o = subprocess.run(["powershell", "-NoProfile", "-Command", "(Get-Process terminal64 -EA SilentlyContinue).Path"], capture_output=True, text=True).stdout
    return "Clear Investimentos" in o
def run(g, it):
    if running(): raise SystemExit("terminal Clear aberto: abortado")
    n = "qv_" + re.sub(r"\W", "_", it["name"]); par = {**g["base"], **it.get("params", {})}
    sp = os.path.join(D, "MQL5", "Profiles", "Tester", n + ".set"); q.w16(sp, "\r\n".join(f"{k}={v}" for k, v in par.items()) + "\r\n")
    ip = os.path.join(os.environ["TEMP"], n + ".ini")
    q.w16(ip, f"[Tester]\r\nExpert={it.get('expert', g['expert'])}\r\nExpertParameters={n}.set\r\nSymbol={it.get('symbol', g['symbol'])}\r\nPeriod={it.get("period","M1")}\r\nModel=4\r\nExecutionMode=10\r\nOptimization=0\r\n"
          f"FromDate={it.get('from', g['from'])}\r\nToDate={it.get('to', g['to'])}\r\nForwardMode=0\r\nDeposit=100000\r\nCurrency=BRL\r\nLeverage=100\r\nVisual=0\r\nReport={n}\r\nReplaceReport=1\r\nShutdownTerminal=1\r\n")
    rep = os.path.join(D, n + ".htm")
    if os.path.exists(rep): os.remove(rep)
    si = subprocess.STARTUPINFO(); si.dwFlags |= subprocess.STARTF_USESHOWWINDOW; si.wShowWindow = 7
    t0 = time.time(); p = subprocess.Popen([EXE, f"/config:{ip}"], startupinfo=si)
    try: p.wait(timeout=900)
    except subprocess.TimeoutExpired: raise SystemExit("timeout: terminal deixado aberto, " + n)
    os.remove(ip); os.remove(sp)
    if not os.path.exists(rep): return {"name": it["name"], "erro": "sem relatorio", "secs": round(time.time() - t0)}
    r = q.summarize(*q.parse(rep, 100000)); r.update(side=q.SIDE, name=it["name"], secs=round(time.time() - t0), params=it.get("params", {}))
    for e in (".htm", ".png", "-holding.png", "-hst.png", "-mfemae.png"):
        f = os.path.join(D, n + e)
        if os.path.exists(f): os.remove(f)
    return r
if __name__ == "__main__":
    g = json.load(open(sys.argv[1], encoding="utf-8")); out = sys.argv[2]
    done = {json.loads(l)["name"] for l in open(out, encoding="utf-8")} if os.path.exists(out) else set()
    for it in g["tests"]:
        if it["name"] in done: continue
        r = run(g, it); open(out, "a", encoding="utf-8").write(json.dumps(r) + "\n"); print(json.dumps(r)[:200], flush=True); time.sleep(2)
