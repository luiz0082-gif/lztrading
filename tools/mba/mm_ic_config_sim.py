"""Aplica configuracoes de janela/meta diaria aos trades reais do MM (ouro IC), normalizado a 0,01."""
import pandas as pd, numpy as np
T = pd.read_pickle(r"C:\Users\luiz_\AppData\Local\Temp\mm_ic_all.pkl").copy()
T["u"] = T.ot - pd.Timedelta(hours=3); T["n01"] = T.net / T.volume * 0.01
T["mins"] = T.u.dt.hour * 60 + T.u.dt.minute
T["dia"] = T.ot.dt.date
T = T.sort_values("ot")
def win(spec):
    m = np.zeros(len(T), bool)
    for a, b in spec: m |= (T.mins >= a * 60) & (T.mins < b * 60)
    return m
def goal(sub, g):
    keep = []
    for d, x in sub.groupby("dia"):
        c = 0
        for i, r in x.iterrows():
            if c >= g: break
            keep.append(i); c += r.n01
    return sub.loc[keep]
W = [(7, 9), (14, 16), (17, 18)]
cen = {"tudo (como rodou)": T, "janelas 07-09/14-16/17-18": T[win(W)]}
cen["janelas + meta $15"] = goal(T[win(W)], 15)
cen["janelas + meta $10"] = goal(T[win(W)], 10)
cen["so 14-16"] = T[win([(14, 16)])]
cen["so 14-16 + meta $15"] = goal(T[win([(14, 16)])], 15)
cen["fora das janelas"] = T[~win(W)]
for nome, x in cen.items():
    for per, a, b in (("30/09-12/10", "2026-09-01", "2026-10-13"), ("13-23/10", "2026-10-13", "2026-10-26"), ("26-30/10", "2026-10-26", "2026-11-30")):
        y = x[(x.ot >= a) & (x.ot < b)]
        print(f"{nome:28s} {per:12s} n={len(y):4d} net={y.n01.sum():+8.2f} pior={y.n01.min() if len(y) else 0:+7.2f} dias_neg={(y.groupby('dia').n01.sum()<0).sum()}/{y.dia.nunique()}")
    print()
