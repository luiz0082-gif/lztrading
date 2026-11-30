"""Features de ticks ANTES de cada entrada do MM (ouro IC): quao 'no pico do impulso' e quao rapido/de onde vinha a forca."""
import glob, os, sys, time
import numpy as np, pandas as pd
D = r"C:\Users\luiz_\AppData\Roaming\MetaQuotes\Terminal\010E047102812FC0C18890992854220E\MQL5\Files\MicroMomentum"
T = pd.read_pickle(r"C:\Users\luiz_\AppData\Local\Temp\mm_ic_pico.pkl").copy()
# tick files per (magic, day_dir, sess)
rows = []; t0 = time.time()
grp = T.groupby(["magic", "day_dir", "sess"])
print("sessoes:", len(grp), flush=True)
for (mg, day, sess), g in grp:
    fs = glob.glob(os.path.join(D, f"XAUUSD_{mg}", day, sess, "ticks*.csv"))
    if not fs: continue
    tk = []
    for f in fs:
        try: tk.append(pd.read_csv(f, usecols=["tick_msc", "bid", "ask"], dtype={"tick_msc": "int64"}))
        except Exception: pass
    if not tk: continue
    tk = pd.concat(tk).drop_duplicates("tick_msc").sort_values("tick_msc")
    ms = tk.tick_msc.to_numpy(); bid = tk.bid.to_numpy(); ask = tk.ask.to_numpy()
    for i, x in g.iterrows():
        # instante da entrada em ms (hora do servidor -> epoch do tick_msc: usa offset medio da sessao)
        pass
    # offset servidor->tick_msc: tick_msc eh ms desde 1970 em hora do SERVIDOR; converte t_server do trade
    for i, x in g.iterrows():
        te = (x.ot - pd.Timestamp("1970-01-01")).total_seconds() * 1000
        j = np.searchsorted(ms, te, side="right")
        if j < 30: continue
        px = bid[:j]; mm = ms[:j]; d = x.dir
        p0 = (ask[j-1] if d > 0 else bid[j-1])
        f = {"idx": i}
        for W in (1000, 3000, 10000, 30000):
            k = np.searchsorted(mm, mm[-1] - W)
            seg = px[k:]
            if len(seg) < 3: f[f"mv{W}"] = np.nan; f[f"ext{W}"] = np.nan; f[f"n{W}"] = len(seg); continue
            f[f"mv{W}"] = (seg[-1] - seg[0]) * 100 * d                  # pts a favor da direcao
            f[f"ext{W}"] = ((seg.max() - seg[-1]) if d > 0 else (seg[-1] - seg.min())) * 100   # quanto recuou do pico do impulso
            f[f"n{W}"] = len(seg)
            dz = np.sign(np.diff(seg)); f[f"up{W}"] = (dz > 0).mean() if d > 0 else (dz < 0).mean()   # fracao de ticks a favor
        rows.append(f)
    print(mg, day, sess, len(g), round(time.time() - t0), flush=True)
F = pd.DataFrame(rows).set_index("idx")
T = T.join(F, how="inner")
T.to_pickle(r"C:\Users\luiz_\AppData\Local\Temp\mm_ic_tickfeat.pkl")
print("trades com features de tick:", len(T))
