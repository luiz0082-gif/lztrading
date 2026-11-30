#!/usr/bin/env python3
"""Converte presets simples (chave=valor) do MicroMomentum_B3 para o formato NATIVO do MT5 (valor||padrao||passo||max||N), lista COMPLETA de inputs na ordem do .mq5.
O MT5 so aplicou corretamente os numeros dos presets simples: os booleanos ficaram com o valor antigo da caixa de dialogo. O formato nativo evita isso.
  python tools/mba/make_native_set.py <EA.mq5> <preset_simples.set> <saida.set>"""
import io, re, sys
src, pin, pout = sys.argv[1:4]
code = io.open(src, encoding="utf-8").read()
enums = {}
for m in re.finditer(r"enum\s+(\w+)\s*\{(.*?)\};", code, re.S):
    v = 0
    for part in m.group(2).split(","):
        part = re.sub(r"//.*", "", part).strip()
        if not part: continue
        mm = re.match(r"(\w+)\s*(?:=\s*(\d+))?", part)
        if mm.group(2) is not None: v = int(mm.group(2))
        enums[mm.group(1)] = v; v += 1
inputs = []   # (grupo|None, tipo, nome, padrao)
for ln in code.splitlines():
    g = re.match(r'\s*input\s+group\s+"(.*?)"', ln)
    if g: inputs.append(("G", g.group(1), None, None)); continue
    m = re.match(r"\s*input\s+([\w ]+?)\s+(\w+)\s*=\s*(.+?);", ln)
    if m: inputs.append(("I", m.group(1).strip(), m.group(2), m.group(3).strip()))
ov = {}; notes = []
for ln in io.open(pin, encoding="utf-16").read().splitlines():
    if ln.startswith(";"): notes.append(ln); continue
    if "=" in ln: k, v = ln.split("=", 1); ov[k.strip()] = v.strip()
def num(x):
    x = x.strip().strip('"')
    if x in enums: return enums[x]
    if x == "true": return "true"
    if x == "false": return "false"
    return x
def fmt(x):
    try:
        f = float(x); return str(int(f)) if f == int(f) and "." not in str(x) else repr(f)
    except Exception: return str(x)
out = ["; saved automatically (formato nativo gerado por make_native_set.py)", "; MicroMomentum_B3 - preset gerado a partir de " + pin.split("\\")[-1].split("/")[-1], ";"] + notes + [";"]
seen = set()
for kind, a, b, c in inputs:
    if kind == "G": out.append("; === " + a + " ==="); continue
    typ, name, dflt = a, b, c; val = ov.get(name, num(dflt)); seen.add(name)
    if typ == "string":
        out.append(f"{name}={str(val).strip(chr(34))}"); continue
    d = num(dflt)
    if typ == "bool": out.append(f"{name}={val}||{d}||0||true||N"); continue
    try: dn = float(d)
    except Exception: dn = 0.0
    isint = typ in ("int", "ulong", "uint", "long") or typ.startswith("ENUM")
    if typ.startswith("ENUM"): step, mx = 0, max(enums.values()) if enums else 2
    elif isint: step, mx = 1, max(10, int(abs(dn) * 10)) if dn else 10
    else: step, mx = f"{abs(dn) / 10 if dn else 0:.6f}", f"{abs(dn) * 10 if dn else 0:.6f}"
    out.append(f"{name}={val}||{fmt(d)}||{step}||{mx}||N")
extra = [k for k in ov if k not in seen]
if extra: print("AVISO: chaves do preset que nao existem no EA:", extra)
io.open(pout, "w", encoding="utf-16").write("\r\n".join(out) + "\r\n")
print(pout, len([1 for k, *_ in inputs if k == "I"]), "inputs")
