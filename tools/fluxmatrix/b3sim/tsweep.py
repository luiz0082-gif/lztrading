from tcommon import *
import sys, time
sym = sys.argv[1]; N = int(sys.argv[2]); seed = int(sys.argv[3])
d = tload(sym)
A = float(np.median(d.sig[0][d.sig[0] > 0])); tick = 5.0 if sym == "WIN" else 0.5
rng = np.random.default_rng(seed); rt = lambda x: max(tick, np.round(x / tick) * tick)
rows = []
for _ in range(N):
    tp0 = rt(rng.choice([0.4, 0.6, 0.8, 1, 1.5, 2, 3, 4, 6]) * A); tpb = rt(tp0 * rng.choice([0.5, 0.75, 1, 1.5]))
    act = rt(tp0 * rng.choice([0.3, 0.5, 0.7, 0.9])); dist = rt(A * rng.choice([0.3, 0.5, 0.8, 1, 1.5, 2]))
    c = cfg(trend=int(rng.choice([0, 1, 2])), minliq=int(rng.choice([30, 40, 50, 60])), minflow=int(rng.choice([45, 50, 55, 60, 65, 70])),
            dom=int(rng.choice([0, 5, 10, 15])), mincomb=int(rng.choice([45, 50, 55, 60, 65, 70, 75])), gmode=int(rng.random() < 0.5),
            gfix=rt(rng.choice([1, 2, 3, 4, 6, 8]) * A), gatr=float(rng.choice([1, 1.5, 2, 3])), gmin=rt(rng.choice([0.5, 1, 1.5, 2, 3]) * A),
            gmax=rt(rng.choice([2, 3, 4, 6, 10]) * A), levels=int(rng.choice([0, 0, 1, 2])), mult=int(rng.choice([1, 2])), tp0=tp0, tpb=tpb,
            tron=int(rng.random() < 0.7), act=act, dist=dist, lock=float(np.round(act * rng.choice([0, 0.1, 0.3]) / tick) * tick),
            step=max(tick, rt(dist * 0.1)), cut=float(rng.choice([0, 0, 0, 100, 150, 250, 400])))
    if c[P_GMAX] < c[P_GMIN]: c[P_GMAX] = c[P_GMIN] * 2
    rows.append(c)
C = np.array(rows)
out = {}
for slip, lat in ((0, 0), (1, 200)):
    C2 = C.copy(); C2[:, P_SLIP] = slip * tick; C2[:, P_LAT] = lat
    t0 = time.time(); res, dp = trun(d, C2); h = d.nd // 2
    k = f"s{slip}"
    out[k + "_tot"] = res[:, O_PNL]; out[k + "_h1"] = dp[:, :h].sum(1); out[k + "_h2"] = dp[:, h:].sum(1); out[k + "_worst"] = res[:, O_WORST]; out[k + "_dd"] = res[:, O_MAXDD]; out[k + "_n"] = res[:, O_N]
    print("slip", slip, "lat", lat, round(time.time() - t0), "s", flush=True)
df = pd.DataFrame(C, columns=[f"p{i}" for i in range(P_NP)])
for k, v in out.items(): df[k] = v
df.to_csv(f"tsweep_{sym}_{seed}.csv", index=False)
for k in ("s0", "s1"):
    print(sym, k, "total>0:", int((df[k + "_tot"] > 0).sum()), "de", len(df), "| positivas nas 2 metades:", int(((df[k + "_h1"] > 0) & (df[k + "_h2"] > 0)).sum()),
          "| melhor total", round(df[k + "_tot"].max()), "mediana", round(df[k + "_tot"].median()))
