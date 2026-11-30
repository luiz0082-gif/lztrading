from common import *
import sys, time
sym = sys.argv[1]; N = int(sys.argv[2]); seed = int(sys.argv[3]) if len(sys.argv) > 3 else 1
D = load(sym)
A = float(np.median(D.sig[0][D.sig[0] > 0]))   # ATR M1 mediano (unidade de preco)
tick = 5.0 if sym == "WIN" else 0.5
rng = np.random.default_rng(seed)
def rt(x):  # arredonda ao tick
    return max(tick, np.round(x / tick) * tick)
rows = []; meta = []
for _ in range(N):
    tp0 = rt(rng.choice([0.4, 0.6, 0.8, 1, 1.5, 2, 3, 4, 6]) * A)
    tpb = rt(tp0 * rng.choice([0.5, 0.75, 1, 1.5]))
    tron = int(rng.random() < 0.7)
    act = rt(tp0 * rng.choice([0.3, 0.5, 0.7, 0.9]))
    dist = rt(A * rng.choice([0.3, 0.5, 0.8, 1, 1.5, 2]))
    lock = float(np.round(act * rng.choice([0, 0.1, 0.3]) / tick) * tick)
    gmode = int(rng.random() < 0.5)
    c = cfg(trend=int(rng.choice([0, 1, 2])), minliq=int(rng.choice([30, 40, 50, 60])), minflow=int(rng.choice([45, 50, 55, 60, 65, 70])),
            dom=int(rng.choice([0, 5, 10, 15])), mincomb=int(rng.choice([45, 50, 55, 60, 65, 70, 75])),
            gmode=gmode, gfix=rt(rng.choice([1, 2, 3, 4, 6, 8]) * A), gatr=float(rng.choice([1, 1.5, 2, 3])),
            gmin=rt(rng.choice([0.5, 1, 1.5, 2, 3]) * A), gmax=rt(rng.choice([2, 3, 4, 6, 10]) * A),
            levels=int(rng.choice([0, 1, 2, 3, 4])), mult=int(rng.choice([1, 2])), tp0=tp0, tpb=tpb,
            tron=tron, act=act, dist=dist, lock=lock, step=max(tick, rt(dist * 0.1)),
            cut=float(rng.choice([0, 0, 50, 100, 150, 250, 400])))
    if c[P_GMAX] < c[P_GMIN]: c[P_GMAX] = c[P_GMIN] * 2
    rows.append(c)
C = np.array(rows)
out = []
t0 = time.time()
for path in (0, 1):
    C2 = C.copy(); C2[:, P_PATH] = path
    res, dp = run(D, C2)
    t = table(res, dp, D); t["path"] = path
    out.append(t)
    print("path", path, "ok", round(time.time() - t0, 1), "s", flush=True)
a, b = out
df = pd.DataFrame(C, columns=[f"p{i}" for i in range(P_NP)])
df["pnl_adv"] = a.pnl.values; df["pnl_fav"] = b.pnl.values
df["tr_adv"] = a.pnl_tr.values; df["tr_fav"] = b.pnl_tr.values
df["va_adv"] = a.pnl_va.values; df["va_fav"] = b.pnl_va.values
df["n_adv"] = a.n.values; df["n_fav"] = b.n.values
df["worst_adv"] = a.worst.values; df["worst_fav"] = b.worst.values
df["dd_adv"] = a.maxdd.values; df["dd_fav"] = b.maxdd.values
df["mae_adv"] = a.mae.values; df["forced_adv"] = a.forced.values; df["cuts_adv"] = a.cut.values
df["lvl"] = a.maxlvl.values
df["hit_adv"] = a.hit.values
df.to_csv(f"sweep_{sym}_{seed}.csv", index=False)
print("salvo", len(df), "ATR", A)
