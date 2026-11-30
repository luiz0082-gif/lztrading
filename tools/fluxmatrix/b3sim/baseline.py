from common import *
import sys
sym = sys.argv[1]
D = load(sym)
print(sym, "dias", D.nd, "ATR mediana", float(np.median(D.sig[0][D.sig[0] > 0])))
if sym == "WIN":
    v1 = cfg(trend=0, minflow=60, mincomb=65, gatr=2, gmin=150, gmax=500, levels=3, tp0=100, tpb=100, act=80, dist=50, step=15, lock=20)
    v3 = cfg()
    nored = cfg(tron=0)
else:
    v1 = cfg(trend=0, minflow=60, mincomb=65, gatr=2, gmin=1.5, gmax=6, levels=3, tp0=0.8, tpb=1.0, act=0.5, dist=0.3, step=0.1, lock=0.1, eqmin=0.2)
    v3 = cfg(gatr=1.5, gmin=1.5, gmax=6, tp0=0.8, tpb=1.0, act=0.5, dist=0.3, step=0.1, lock=0.1)
    nored = v3.copy(); nored[P_TRON] = 0
rows = []; names = []
for nm, c in [("preset_v1", v1), ("preset_atual", v3), ("atual_sem_trailing", nored)]:
    for path in (0, 1):
        c2 = c.copy(); c2[P_PATH] = path; rows.append(c2); names.append(f"{nm}|{'adverso' if path==0 else 'favoravel'}")
res, dp = run(D, np.array(rows))
t = table(res, dp, D); t.insert(0, "cfg", names)
pd.set_option("display.width", 250); pd.set_option("display.max_columns", 30)
print(t.round(2).to_string())
