"""Estilo B3 (saida por tempo com minimo positivo + trailing) aplicado aos caminhos reais do ouro (v2.50/v2.60 IC)."""
import glob, numpy as np, pandas as pd
D = r"C:\Users\luiz_\AppData\Roaming\MetaQuotes\Terminal\010E047102812FC0C18890992854220E\MQL5\Files\MicroMomentum"
T = pd.read_pickle(r"C:\Users\luiz_\AppData\Local\Temp\mm_ic_trades.pkl").set_index("ticket")
T = T[~T.index.duplicated()]
parts = []
for f in glob.glob(D + r"\XAUUSD_10[56]0\*\S*\positions.csv"):
    try: parts.append(pd.read_csv(f, usecols=["ticket", "net", "pts", "hold_ms"]))
    except Exception: pass
P = pd.concat(parts); P = P[P.ticket.isin(T.index)].sort_values(["ticket", "hold_ms"])
G = {k: (g.hold_ms.to_numpy() / 1000, g.net.to_numpy(), g.pts.to_numpy()) for k, g in P.groupby("ticket")}
print("posicoes com caminho:", len(G), "de", len(T), " net real:", round(T.loc[list(G)].net.sum(), 2))
def sim(hold_s, minm, arm, dist, pct):
    tot = 0; saiu = 0; liberou_min = 0; preso_ant = 0; preso_dep = 0
    for k, (t, n, p) in G.items():
        fin = T.at[k, "net"]; hold = T.at[k, "hold_ms"] / 1000; res = fin; th = hold
        peak = -1e9
        for i in range(len(t)):
            peak = max(peak, p[i])
            if hold_s and t[i] >= hold_s and n[i] >= minm: res, th = n[i], t[i]; break
            if arm and peak >= arm and (peak - p[i]) >= max(dist, pct * peak) and n[i] > 0: res, th = n[i], t[i]; break
        tot += res; saiu += (th < hold - 1)
        preso_ant += max(0, hold - 1800) / 60; preso_dep += max(0, th - 1800) / 60
    return tot, saiu, preso_ant, preso_dep
base = sum(T.at[k, "net"] for k in G)
print(f"base net={base:+.2f}")
print("--- saida por tempo (nunca no negativo)")
for hs in (60, 120, 300):
    for mm in (0.3, 0.6, 1.0):
        t, s, a, d = sim(hs, mm, 0, 0, 0); print(f"apos {hs}s fecha com liquido>=${mm}: net={t:+.2f} ({t-base:+.2f}) saem antes={s} min presos>30min {a:.0f}->{d:.0f}")
print("--- trailing (arma em pts, distancia pts, % do pico)")
for arm, dist, pc in ((60, 30, .4), (100, 40, .4), (150, 50, .4), (100, 50, .0)):
    t, s, a, d = sim(0, 0, arm, dist, pc); print(f"arma {arm} dist {dist} pct {pc}: net={t:+.2f} ({t-base:+.2f}) saem antes={s} min presos {a:.0f}->{d:.0f}")
