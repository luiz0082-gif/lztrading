"""Le os .bin exportados e monta: ticks limpos (ms globais, bid, ask, barra, dia) + barras M1 de bid."""
import os, glob, sys, numpy as np, pandas as pd
D = r"C:\Users\luiz_\AppData\Roaming\MetaQuotes\Terminal\Common\Files\FluxMatrix_B3_ticks"
OUT = r"C:\Users\luiz_\AppData\Local\Temp\claude\C--Users-luiz--OneDrive--rea-de-Trabalho-Luiz-EA---INDICADOR-EA-MT5-lztrading\f215ac89-bd0a-4ae2-91c9-fd85a3c7ac2d\scratchpad\cache"
def build(sym, tick, maxspread_ticks, first_day):
    T = []; B = []; A = []; DAY = []
    stats = []
    for f in sorted(glob.glob(f"{D}/{sym}_*.bin")):
        ds = os.path.basename(f)[len(sym) + 1:len(sym) + 9]
        if ds < first_day or os.path.getsize(f) == 0: continue
        a = np.fromfile(f, dtype="<i4").reshape(-1, 3)
        ms = a[:, 0].astype(np.int64); bid = a[:, 1] / 10.0; ask = a[:, 2] / 10.0
        n0 = len(ms)
        ok = (ask > bid) & ((ask - bid) <= maxspread_ticks * tick)
        med = np.median(bid[ok]) if ok.any() else 0
        ok &= np.abs(bid - med) <= 0.02 * med
        ok &= np.abs(ask - med) <= 0.02 * med
        ms, bid, ask = ms[ok], bid[ok], ask[ok]
        if len(ms) < 2000: continue
        stats.append((ds, n0, len(ms)))
        T.append(ms); B.append(bid); A.append(ask); DAY.append(np.full(len(ms), len(T) - 1, dtype=np.int64))
    ms = np.concatenate(T); bid = np.concatenate(B); ask = np.concatenate(A); day = np.concatenate(DAY)
    # barras M1 (por dia, minuto do dia)
    minute = (ms // 60000).astype(np.int64)
    key = day * 2000 + minute
    df = pd.DataFrame(dict(key=key, day=day, mod=minute, bid=bid))
    g = df.groupby("key", sort=True)
    bars = pd.DataFrame(dict(day=g.day.first(), mod=g["mod"].first(), open=g.bid.first(), high=g.bid.max(), low=g.bid.min(),
                             close=g.bid.last(), tv=g.bid.size().astype(float)))
    bars = bars.reset_index(drop=True)
    bar_of_key = {k: i for i, k in enumerate(sorted(g.groups.keys()))}
    bar = np.array([bar_of_key[k] for k in key[::1]], dtype=np.int64) if len(key) < 0 else pd.Series(key).map(bar_of_key).values.astype(np.int64)
    np.savez(f"{OUT}/ticks_{sym}.npz", ms=ms, bid=bid, ask=ask, day=day, bar=bar)
    bars.to_pickle(f"{OUT}/bars_{sym}.pkl")
    print(sym, "dias", len(stats), "ticks", len(ms), "barras", len(bars), "primeiro", stats[0][0], "ultimo", stats[-1][0])
    print(" ticks/dia mediana", int(np.median([s[2] for s in stats])), " descartados %", round(100 * (1 - sum(s[2] for s in stats) / sum(s[1] for s in stats)), 2))
build("WINZ26", 5.0, 10, "20260801")
build("WDOX26", 0.5, 6, "20260819")
