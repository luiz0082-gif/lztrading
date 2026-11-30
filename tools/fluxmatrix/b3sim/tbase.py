from tcommon import *
import sys
pd.set_option("display.width", 250)
for sym in ("WIN", "WDO"):
    d = tload(sym)
    A = float(np.median(d.sig[0][d.sig[0] > 0])); tick = 5.0 if sym == "WIN" else 0.5
    print(sym, "dias", d.nd, "ATR mediana (barras de tick)", round(A, 2))
    if sym == "WIN":
        cands = {"preset_atual_v3": cfg(), "preset_v1": cfg(trend=0, minflow=60, mincomb=65, gatr=2, gmin=150, gmax=500, levels=3, tp0=100, tpb=100, act=80, dist=50, step=15, lock=20),
                 "sem_martingale_TP80_trail": cfg(levels=0), "sem_martingale_TP200_trail60/20": cfg(levels=0, tp0=200, tpb=200, act=60, dist=20, lock=0, step=5),
                 "lv2_TP275_trail250/20": cfg(trend=1, minliq=40, minflow=50, dom=15, mincomb=70, gmode=1, gfix=135, gatr=2, gmin=35, gmax=205, levels=2, mult=2, tp0=275, tpb=410, act=250, dist=20, lock=0, step=5)}
    else:
        cands = {"preset_atual": cfg(gatr=1.5, gmin=1.5, gmax=6, tp0=0.8, tpb=1.0, act=0.5, dist=0.3, step=0.1, lock=0.1),
                 "sem_martingale_TP1_trail": cfg(levels=0, tp0=1.0, tpb=1.0, act=0.5, dist=0.3, step=0.1, lock=0.1),
                 "sem_martingale_TP3_trail1.5/0.5": cfg(levels=0, tp0=3, tpb=3, act=1.5, dist=0.5, step=0.5, lock=0)}
    rows = []; names = []
    for nm, c in cands.items():
        for slip in (0, 1):
            for lat in (0, 200):
                c2 = c.copy(); c2[P_SLIP] = slip * tick; c2[P_LAT] = lat; rows.append(c2); names.append((nm, slip, lat))
    res, dp = trun(d, np.array(rows))
    t = pd.DataFrame(res[:, :11], columns=COLS); t["cfg"] = [n[0] for n in names]; t["slip"] = [n[1] for n in names]; t["lat_ms"] = [n[2] for n in names]
    t["hit"] = t.win / t.n.clip(lower=1)
    print(t[["cfg", "slip", "lat_ms", "n", "hit", "pnl", "worst", "maxdd", "forced"]].round(2).to_string(index=False))
