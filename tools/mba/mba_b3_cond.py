#!/usr/bin/env python3
"""MBA_B3 - MINERACAO DE CONDICOES INTRADAY (eventos do coletor x contexto) com saida so por ALVO (sem stop) e, opcionalmente, sem horario de corte.

  python tools/mba/mba_b3_cond.py --cache <cache> --root <pasta da corretora> --sym WINSN --out docs/relatorios/mba/b3/cond --tfs M5 M15 M30 H1 --placebo 8

EVENTO = vela fechada de um timeframe (M5/M15/M30/H1) do arquivo EVENTS do coletor; ENTRADA = abertura do minuto seguinte (informacao conhecida no fechamento da vela).
CONDICOES (niveis, sozinhos e em PARES de grupos diferentes; ~140 niveis): direcao da vela, padroes de candle (hammer, engolfo, pin, inside...), estrutura antes (tendencia/range/rompimento),
estado de volatilidade, estado multi-timeframe (M15, M30, H1, H4, D1, W1; so barras ja fechadas), noticias (nenhuma / 1-2 / 3+ em 60 min; proximidade de evento de alta importancia),
dia da semana, hora de entrada, bloco de 30 min, proximidade do vencimento, e TERCIS (fixados na descoberta) de corpo, pavios, posicao do fechamento, range/ATR, volume,
distancia da maxima/minima do dia anterior, da sessao e dos swings, posicao vs abertura do dia/semana/mes.
SAIDAS (por lado COMPRA/VENDA e alvo de lucro minimo/medio/alto): E1 = alvo ou saida a mercado 17:55 (temporizador do dia); E2 = alvo, esperando ate o fim do proximo pregao (sem temporizador);
E3 = alvo, esperando ate 3 pregoes. Janelas que contem rolagem ou dia sem dados utilizaveis sao descartadas (E2/E3). Resultado liquido = (+k se alvo, senao fecha a mercado no fim da janela) - custo.
ESTATISTICA: descoberta (60% iniciais) / validacao (40% finais); media e t com erro-padrao AGRUPADO POR DIA (eventos do mesmo dia nao sao independentes);
criterio ESTAVEL (o do usuario): media>0 na descoberta e na validacao, t>=2,5 e >=1,65, e media>0 em TODOS os anos; FDR (BH) sobre TODAS as hipoteses testadas;
PLACEBO: o mesmo pipeline trocando os DIAS (as condicoes do dia d recebem os resultados de outro dia no mesmo horario): destroi qualquer previsao e mantem a distribuicao dos resultados; o que o real nao supera o placebo e acaso.
"""
import argparse, glob, math, os, sys, time
import numpy as np, pandas as pd
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mba_b3_slots import CFG, bh
from scipy import stats
import warnings
warnings.filterwarnings("ignore")
sys.stdout.reconfigure(encoding="utf-8")

TFMIN = {"M1": 1, "M5": 5, "M15": 15, "M30": 30, "H1": 60}
KS = {"WINSN": [100, 200, 300, 500, 1000], "WDOSN": [2, 3, 5, 10, 20]}
NIVEL = {"WINSN": ["minimo", "minimo", "medio", "medio", "alto"], "WDOSN": ["minimo", "minimo", "medio", "medio", "alto"]}
EXITS = [("E1", 0, "alvo ou 17:55"), ("E2", 1, "alvo, espera 1 pregao"), ("E3", 3, "alvo, espera 3 pregoes")]
EXIT_COL = 534
SYMDIR = {"WINSN": "WIN$N", "WDOSN": "WDO$N"}
NUMF = ["body_pct", "upper_wick_pct", "lower_wick_pct", "close_position", "range_atr", "volume_ratio", "price_position_daily_open", "price_position_weekly_open",
        "price_position_monthly_open", "prev_day_high_distance_atr", "prev_day_low_distance_atr", "session_high_distance_atr", "session_low_distance_atr",
        "swing_high_distance_atr", "swing_low_distance_atr", "previous_high_distance_atr", "previous_low_distance_atr"]
CATF = ["direction", "structure_before", "volatility_state", "mtf_M15", "mtf_M30", "mtf_H1", "mtf_H4", "mtf_D1", "mtf_W1"]
MINEV = 100


def nivel_k(sym, k):
    r = k * (0.2 if sym == "WINSN" else 10.0)
    return "minimo" if r < 30 else ("medio" if r <= 100 else "alto")


def load_events(root, sym, tf):
    fs = sorted(glob.glob(os.path.join(root, SYMDIR[sym], "LIVE", "EVENTS", f"events_{tf}_part*.csv")))
    d = pd.concat([pd.read_csv(f, low_memory=False) for f in fs], ignore_index=True)
    d = d[d["schema_version"].astype(str) == "B3-1"].drop_duplicates("event_key")
    d["ts"] = pd.to_datetime(d["server_time"], format="%Y.%m.%d %H:%M:%S")
    return d.sort_values("ts").reset_index(drop=True)


def outcomes(z, ev, tfm, ks, cost):
    """Mapeia eventos para (dia, coluna de entrada) e calcula, para cada evento, o resultado liquido, acerto e MAE das 3 saidas x 2 lados x alvos."""
    O, H, L, C = z["O"], z["H"], z["L"], z["C"]
    ok, roll, gapday, nobars, last = z["ok"], z["roll"], z["gapday"], z["nobars"], z["last"]
    days = z["days"]; dayidx = {int(d): i for i, d in enumerate(days)}
    close = ev["ts"] + pd.Timedelta(minutes=tfm)
    di = np.array([dayidx.get(int(t.strftime("%Y%m%d")), -1) for t in close])
    col = (close.dt.hour * 60 + close.dt.minute).to_numpy() - 540
    keep = (di >= 0) & (col >= 0) & (col <= 510) & (ev["ts"].dt.normalize().to_numpy() == close.dt.normalize().to_numpy())
    keep &= np.array([ok[i] if i >= 0 else False for i in di])
    ev = ev[keep].reset_index(drop=True); di = di[keep]; col = col[keep]
    nk = len(ks); NO = len(EXITS) * 2 * nk
    Y = np.full((len(ev), NO), np.nan, np.float32); HIT = np.zeros((len(ev), NO), bool); MAE = np.full((len(ev), NO), np.nan, np.float32)
    by_day = {}
    for e, (i, s) in enumerate(zip(di, col)): by_day.setdefault(i, []).append((e, s))
    nd = O.shape[0]
    fut = {}
    for i, items in by_day.items():
        o_arr = O[i]
        for xi, (xname, D, _) in enumerate(EXITS):
            if D == 0:
                Hn = Ln = np.empty(0); cn = None; okw = True
            else:
                win = range(i + 1, i + D + 1)
                if i + D >= nd or any(roll[j] or nobars[j] or gapday[j] or (not ok[j] and False) for j in win):
                    continue
                key = (i, D)
                Hn = np.concatenate([H[j, :last[j] + 1] for j in win]); Ln = np.concatenate([L[j, :last[j] + 1] for j in win]); cn = C[i + D, last[i + D]]
            for e, s in items:
                o = o_arr[s]
                if not np.isfinite(o): continue
                if D == 0:
                    Hs = H[i, s:EXIT_COL + 1]; Ls = L[i, s:EXIT_COL + 1]; endp = C[i, EXIT_COL]
                else:
                    Hs = np.concatenate([H[i, s:last[i] + 1], Hn]); Ls = np.concatenate([L[i, s:last[i] + 1], Ln]); endp = cn
                U = np.fmax.accumulate(Hs) - o; Dn = o - np.fmin.accumulate(Ls)
                for side, (F, A, end) in enumerate(((U, Dn, endp - o), (Dn, U, o - endp))):
                    for ki, k in enumerate(ks):
                        j = np.searchsorted(F, k, side="left")
                        hit = j < len(F)
                        c = (xi * 2 + side) * nk + ki
                        Y[e, c] = (k if hit else end) - cost
                        HIT[e, c] = hit
                        MAE[e, c] = A[j] if hit else A[-1]
    return ev, di, col, Y, HIT, MAE


def build_levels(ev, col, dsplit_event, days):
    """Lista de niveis: (grupo, nome, bool[n]). Tercis fixados nas barras da descoberta."""
    n = len(ev)
    lv = [("ALL", "TODOS", np.ones(n, bool))]
    disc = dsplit_event == 0
    for c in CATF:
        v = ev[c].astype(str).fillna("NA")
        for u in sorted(v.unique()):
            if u in ("nan", "UNKNOWN"): continue
            lv.append((c, f"{c}={u}", (v == u).to_numpy()))
    pats = ev["pattern"].fillna("NONE").astype(str)
    allp = sorted({p for s in pats.unique() for p in s.split("|")})
    for p in allp:
        lv.append(("pattern", f"padrao={p}", pats.map(lambda s, p=p: p in s.split("|")).to_numpy()))
    for c in NUMF:
        x = pd.to_numeric(ev[c], errors="coerce").to_numpy()
        q = np.nanpercentile(x[disc & np.isfinite(x)], [33.3, 66.7])
        for nm, m in ((f"{c}:baixo", x <= q[0]), (f"{c}:medio", (x > q[0]) & (x <= q[1])), (f"{c}:alto", x > q[1])):
            lv.append((c, nm, np.asarray(m & np.isfinite(x))))
    ns = ev["news_state"].astype(str)
    lv += [("news", "noticias=nenhuma", (ns == "NONE_60M").to_numpy())]
    nn = ns.str.extract(r"EVENTS_(\d+)_AROUND")[0].astype(float)
    lv += [("news", "noticias=1-2 em 60min", ((nn >= 1) & (nn <= 2)).to_numpy()), ("news", "noticias=3+ em 60min", (nn >= 3).to_numpy())]
    nt = pd.to_numeric(ev["news_min_to_next_high"], errors="coerce")
    lv += [("news_hi", "alta imp. em <30min", (nt < 30).to_numpy()), ("news_hi", "alta imp. em 30-120min", ((nt >= 30) & (nt < 120)).to_numpy()), ("news_hi", "sem alta imp. <120min", (~(nt < 120)).to_numpy())]
    ts = ev["ts"]
    dow = ts.dt.dayofweek.to_numpy()
    for i, nm in enumerate(["seg", "ter", "qua", "qui", "sex"]): lv.append(("dow", f"dia={nm}", dow == i))
    hr = (540 + col) // 60; blk = (540 + col) // 30
    for h in range(9, 18): lv.append(("hora", f"hora={h:02d}h", hr == h))
    for b in range(18, 36): lv.append(("bloco", f"bloco={b // 2:02d}:{(b % 2) * 30:02d}", blk == b))
    ne = ev["near_expiry"].astype(str)
    lv += [("exp", "vencimento<=5d", (ne == "TRUE").to_numpy()), ("exp", "vencimento>5d", (ne == "FALSE").to_numpy())]
    lv = [(g, nm, np.asarray(m, bool)) for g, nm, m in lv if np.asarray(m).sum() >= MINEV]
    return lv


def scan(X, grp, Y, M, disc, minn=MINEV):
    """Soma/contagem/soma de quadrados por (nivel a, nivel b, saida) para descoberta e validacao via produtos de matrizes."""
    L, NO = X.shape[1], Y.shape[1]
    Y0 = np.where(M > 0, Y, 0).astype(np.float64); Y2 = Y0 ** 2
    out = {k: np.zeros((L, L, NO)) for k in ("nd", "sd", "qd", "nv", "sv", "qv")}
    for a in range(L):
        idx = np.nonzero(X[:, a] > 0)[0]
        if len(idx) < minn: continue
        W = X[idx]
        for nm, msk in (("d", disc[idx]), ("v", ~disc[idx])):
            Wm = W[msk]
            if len(Wm) == 0: continue
            out["n" + nm][a] = Wm.T @ M[idx][msk]
            out["s" + nm][a] = Wm.T @ Y0[idx][msk]
            out["q" + nm][a] = Wm.T @ Y2[idx][msk]
    return out


def evaluate(X, grp, Y, M, HIT, MAE, disc, dayid, yearid, names, sc, ks, min_d=100, min_v=60, tcrit=(2.5, 1.65), screen=(2.0, 1.0)):
    """Triagem naive -> teste agrupado por dia -> criterio estavel. Retorna (DataFrame de sobreviventes, total de hipoteses)."""
    L, NO = X.shape[1], Y.shape[1]
    nd, sd, qd, nv, sv, qv = (sc[k] for k in ("nd", "sd", "qd", "nv", "sv", "qv"))
    with np.errstate(all="ignore"):
        md = sd / nd; mv = sv / nv
        vard = (qd - nd * md ** 2) / np.maximum(nd - 1, 1); varv = (qv - nv * mv ** 2) / np.maximum(nv - 1, 1)
        td = md / np.sqrt(vard / nd); tv = mv / np.sqrt(varv / nv)
    gmat = np.array([[grp[a] != grp[b] or grp[a] == "ALL" for b in range(L)] for a in range(L)])
    upper = np.triu(np.ones((L, L), bool), 1)
    valid = (upper & gmat)[:, :, None] & (nd >= min_d) & (nv >= min_v)
    total = int(valid.sum())
    cand = valid & (md > 0) & (mv > 0) & (td >= screen[0]) & (tv >= screen[1])
    aa, bb, oo = np.nonzero(cand)
    rows = []
    for a, b, o in zip(aa, bb, oo):
        sel = (X[:, a] > 0) & (X[:, b] > 0) & (M[:, o] > 0)
        y = Y[sel, o].astype(np.float64); dd = disc[sel]; dy = dayid[sel]; yy = yearid[sel]
        res = {}
        for nm, mk in (("d", dd), ("v", ~dd)):
            yv = y[mk]; dv = dy[mk]
            if len(yv) < 5: res = None; break
            m = yv.mean(); e = yv - m
            ud, inv = np.unique(dv, return_inverse=True)
            S = np.bincount(inv, weights=e)
            se = math.sqrt((S ** 2).sum()) / len(yv)
            res[nm] = (len(yv), len(ud), m, m / se if se > 0 else np.nan)
        if res is None: continue
        ys = {int(u): float(y[yy == u].mean()) for u in np.unique(yy) if (yy == u).sum() >= 15}
        allpos = all(v > 0 for v in ys.values()) if ys else False
        stable = (res["d"][2] > 0 and res["v"][2] > 0 and res["d"][3] >= tcrit[0] and res["v"][3] >= tcrit[1] and allpos)
        rows.append(dict(a=a, b=b, o=o, n_d=res["d"][0], dias_d=res["d"][1], liq_d=res["d"][2], t_d=res["d"][3], n_v=res["v"][0], dias_v=res["v"][1], liq_v=res["v"][2], t_v=res["v"][3],
                         pct_alvo=100 * HIT[sel, o].mean(), mae_medio=float(MAE[sel, o].mean()), anos="; ".join(f"{u}:{v:+.1f}" for u, v in ys.items()), todos_anos_pos=allpos, estavel=stable))
    df = pd.DataFrame(rows)
    if len(df):
        p = stats.norm.sf(df["t_d"].to_numpy())
        # q-values: BH sobre `total` hipoteses (as nao-sobreviventes tem p alto na triagem)
        order = np.argsort(p); ranks = np.empty(len(p)); ranks[order] = np.arange(1, len(p) + 1)
        q = np.minimum(1, p * total / ranks)
        qs = pd.Series(q[order][::-1]).cummin().to_numpy()[::-1]; q2 = np.empty(len(p)); q2[order] = qs
        df["q_bh"] = q2
    return df, total


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cache", required=True); ap.add_argument("--root", required=True); ap.add_argument("--sym", required=True); ap.add_argument("--out", required=True)
    ap.add_argument("--tfs", nargs="*", default=["M15", "M30", "H1"]); ap.add_argument("--placebo", type=int, default=6)
    ap.add_argument("--cost", type=float, default=None); ap.add_argument("--targets", default=None); ap.add_argument("--tag", default="")
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    z = np.load(os.path.join(a.cache, f"mat_{a.sym}.npz"))
    cfg = CFG[a.sym]; ks = [float(x) if "." in x else int(x) for x in a.targets.split(",")] if a.targets else KS[a.sym]; cost = a.cost if a.cost is not None else cfg["costs"][1]; name = cfg["name"]
    days = pd.to_datetime(z["days"].astype(str), format="%Y%m%d")
    split = z["split"]
    summ = []
    for tf in a.tfs:
        t0 = time.time()
        ev = load_events(a.root, a.sym, tf)
        ev, di, col, Y, HIT, MAE = outcomes(z, ev, TFMIN[tf], ks, cost)
        dsplit = split[di]; disc = dsplit == 0
        dayid = di.astype(np.int64); yearid = days.year.to_numpy()[di]
        M = np.isfinite(Y).astype(np.float64)
        lv = build_levels(ev, col, dsplit, days)
        names = [x[1] for x in lv]; grp = [x[0] for x in lv]
        X = np.stack([x[2] for x in lv], axis=1).astype(np.float32)
        print(f"{name} {tf}: eventos {len(ev)} (desc {int(disc.sum())}/val {int((~disc).sum())}); niveis {len(lv)}; saidas {Y.shape[1]}; preparo {time.time()-t0:.0f}s", flush=True)
        sc = scan(X, grp, Y, M, disc)
        df, total = evaluate(X, grp, Y, M, HIT, MAE, disc, dayid, yearid, names, sc, ks)
        # rotulos
        nk = len(ks)
        def lab(o):
            xi, rest = divmod(o, 2 * nk); side, ki = divmod(rest, nk)
            return EXITS[xi][2], "COMPRA" if side == 0 else "VENDA", ks[ki], nivel_k(a.sym, ks[ki])
        if len(df):
            df[["saida", "lado", "alvo_pts", "nivel"]] = pd.DataFrame([lab(o) for o in df["o"]], index=df.index)
            df["condicao_1"] = [names[i] for i in df["a"]]; df["condicao_2"] = [names[i] for i in df["b"]]
            df.insert(0, "tf", tf); df.insert(0, "ativo", name)
            df.drop(columns=["a", "b", "o"]).to_csv(os.path.join(a.out, f"{a.sym}_{tf}_sobreviventes{a.tag}.csv.gz"), index=False, float_format="%.3f")
        real_stable = int(df["estavel"].sum()) if len(df) else 0
        real_bh = int(((df["q_bh"] <= 0.05) & df["estavel"]).sum()) if len(df) else 0
        # placebo: lag aleatorio do resultado
        rng = np.random.default_rng(11)
        pl = []
        n = len(ev)
        # placebo = TROCA DE DIAS: as condicoes do dia d recebem os resultados do dia pi(d) no MESMO horario (destroi qualquer previsao real, mantem a distribuicao dos resultados)
        key = dayid * 1000 + col
        srt = np.argsort(key); skey = key[srt]
        ud = np.unique(dayid)
        for it in range(a.placebo):
            pi = dict(zip(ud, rng.permutation(ud)))
            tk = np.array([pi[d] for d in dayid]) * 1000 + col
            pos = np.searchsorted(skey, tk); pos = np.minimum(pos, len(skey) - 1)
            found = skey[pos] == tk
            rows = srt[pos]
            Yp = np.where(found[:, None], Y[rows], np.nan); Mp = np.where(found[:, None], M[rows], 0.0)
            Hp = np.where(found[:, None], HIT[rows], False); Ap = np.where(found[:, None], MAE[rows], np.nan)
            scp = scan(X, grp, Yp, Mp, disc)
            dfp, _ = evaluate(X, grp, Yp, Mp, Hp, Ap, disc, dayid, yearid, names, scp, ks)
            pl.append(int(dfp["estavel"].sum()) if len(dfp) else 0)
        summ.append(dict(ativo=name, tf=tf, eventos=len(ev), niveis=len(lv), hipoteses=total, sobreviventes_triagem=len(df), estaveis_real=real_stable, estaveis_e_bh=real_bh,
                         placebo_media=float(np.mean(pl)), placebo_max=int(max(pl)) if pl else 0, placebo_runs=a.placebo))
        print(f"   hipoteses {total:,}; triagem {len(df)}; ESTAVEIS (criterio do usuario) real = {real_stable} (com FDR {real_bh}) | placebo media {np.mean(pl):.1f} max {max(pl) if pl else 0}  [{time.time()-t0:.0f}s]", flush=True)
    for r_ in summ:
        pd.DataFrame([r_]).to_csv(os.path.join(a.out, f"{a.sym}_{r_['tf']}_resumo{a.tag}.csv"), index=False)
    parts = [pd.read_csv(f) for f in sorted(__import__("glob").glob(os.path.join(a.out, f"{a.sym}_*_resumo{a.tag}.csv")))]
    order = {t: i for i, t in enumerate(["M1", "M5", "M15", "M30", "H1"])}
    if parts:
        pd.concat(parts).sort_values("tf", key=lambda c: c.map(order)).to_csv(os.path.join(a.out, f"{a.sym}_resumo_condicoes{a.tag}.csv"), index=False)


if __name__ == "__main__":
    main()
