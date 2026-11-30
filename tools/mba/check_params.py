#!/usr/bin/env python3
"""Confere o que o EA RECEBEU (params.csv da sessao mais recente de cada simbolo) contra um preset: python tools/mba/check_params.py <preset.set> [WIN|WDO]
Lista toda chave cujo valor no EA difere do preset (booleanos incluidos) e mostra o horario da sessao."""
import glob, io, os, re, sys, time
root = r"C:\Users\luiz_\AppData\Roaming\MetaQuotes\Terminal\698B86206820B42976F30D28CAC50412\MQL5\Files\MicroMomentum_B3"
def params(p):
    d = {}
    for ln in io.open(p, encoding="utf-8", errors="ignore").read().splitlines():
        m = re.findall(r'"([^"]*)"', ln)
        if len(m) >= 2 and m[0].startswith("Inp"): d[m[0]] = m[1]
    return d
S = {}
for ln in io.open(sys.argv[1], encoding="utf-16").read().splitlines():
    if ln.startswith(";") or "=" not in ln: continue
    k, v = ln.split("=", 1); S[k.strip()] = v.split("||")[0].strip()
want = sys.argv[2] if len(sys.argv) > 2 else ""
ps = [p for p in glob.glob(root + r"\*\*\*\params.csv") if want in p.split("\\")[-4]]
for sym in sorted({p.split("\\")[-4] for p in ps}):
    p = max((x for x in ps if x.split("\\")[-4] == sym), key=os.path.getmtime); P = params(p); diffs = []
    for k, v in S.items():
        if k not in P: continue
        a, b = P[k].strip().lower(), v.lower()
        alias = {"exit_points": "1", "exit_off": "0", "exit_money": "2", "dir_both": "0", "tb_server": "1", "tb_utc": "0", "pend_limit": "0", "pend_stop": "1"}
        a = alias.get(a, a)
        try: same = abs(float(a) - float(b)) < 1e-9
        except Exception: same = a == b
        if not same: diffs.append(f"{k}: preset={v} EA={P[k]}")
    print(f"{sym} sessao {os.path.basename(os.path.dirname(p))} ({time.strftime('%H:%M:%S', time.localtime(os.path.getmtime(p)))}): {'IGUAL ao preset' if not diffs else str(len(diffs)) + ' diferencas'}")
    for d in diffs: print("   ", d)
