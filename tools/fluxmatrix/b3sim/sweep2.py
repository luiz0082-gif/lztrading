"""Etapa 2: espaco restrito (ate 2 niveis), derrapagem de 1 tick nas ordens a mercado, 3 dobras temporais, 2 caminhos intrabarra."""
from common import *
import sys, time
sym = sys.argv[1]; N = int(sys.argv[2]); seed = int(sys.argv[3]); slip_ticks = float(sys.argv[4])
D = load(sym)
A = float(np.median(D.sig[0][D.sig[0] > 0]))
tick = 5.0 if sym == "WIN" else 0.5
rng = np.random.default_rng(seed)
rt = lambda x: max(tick, np.round(x / tick) * tick)
rows = []
for _ in range(N):
    tp0 = rt(rng.choice([0.4, 0.6, 0.8, 1, 1.5, 2, 3, 4, 6]) * A)
    tpb = rt(tp0 * rng.choice([0.5, 0.75, 1, 1.5]))
    tron = int(rng.random() < 0.7)
    act = rt(tp0 * rng.choice([0.3, 0.5, 0.7, 0.9]))
    dist = rt(A * rng.choice([0.3, 0.5, 0.8, 1, 1.5, 2]))
    lock = float(np.round(act * rng.choice([0, 0.1, 0.3]) / tick) * tick)
    c = cfg(trend=int(rng.choice([0, 1, 2])), minliq=int(rng.choice([30, 40, 50, 60])), minflow=int(rng.choice([45, 50, 55, 60, 65, 70])),
            dom=int(rng.choice([0, 5, 10, 15])), mincomb=int(rng.choice([45, 50, 55, 60, 65, 70, 75])),
            gmode=int(rng.random() < 0.5), gfix=rt(rng.choice([1, 2, 3, 4, 6, 8]) * A), gatr=float(rng.choice([1, 1.5, 2, 3])),
            gmin=rt(rng.choice([0.5, 1, 1.5, 2, 3]) * A), gmax=rt(rng.choice([2, 3, 4, 6, 10]) * A),
            levels=int(rng.choice([0, 0, 1, 2])), mult=int(rng.choice([1, 2])), tp0=tp0, tpb=tpb,
            tron=tron, act=act, dist=dist, lock=lock, step=max(tick, rt(dist * 0.1)),
            cut=float(rng.choice([0, 0, 0, 100, 150, 250, 400])), slip=slip_ticks * tick)
    if c[P_GMAX] < c[P_GMIN]: c[P_GMAX] = c[P_GMIN] * 2
    rows.append(c)
C = np.array(rows)
nd = D.nd; edges = [0, nd // 3, 2 * nd // 3, nd]
out = {}
t0 = time.time()
for path in (0, 1):
    C2 = C.copy(); C2[:, P_PATH] = path
    res, dp = run(D, C2)
    for f in range(3):
        out[f"f{f}_{path}"] = dp[:, edges[f]:edges[f + 1]].sum(1)
    out[f"n_{path}"] = res[:, O_N]; out[f"worst_{path}"] = res[:, O_WORST]; out[f"dd_{path}"] = res[:, O_MAXDD]
    out[f"forced_{path}"] = res[:, O_FORCED]; out[f"cuts_{path}"] = res[:, O_CUT]; out[f"win_{path}"] = res[:, O_WIN]
    out[f"lvl_{path}"] = res[:, O_MAXLVL]
    print("path", path, round(time.time() - t0), "s", flush=True)
df = pd.DataFrame(C, columns=[f"p{i}" for i in range(P_NP)])
for k, v in out.items(): df[k] = v
df.to_csv(f"sweep2_{sym}_{seed}.csv", index=False)
print("ok", len(df), "A", A, "dias por dobra", [edges[i+1]-edges[i] for i in range(3)])
