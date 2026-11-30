#!/usr/bin/env python3
"""O que SUSTENTA uma boa entrada do MicroMomentum B3? Para cada trade do replay (mba_b3_calib.py), mede no instante da entrada (sem look-ahead):
  A micro-estrutura (velocidade do impulso, ritmo de ticks, spread, fluxo agressor), B volatilidade, C REGIOES/ZONAS (maxima/minima do dia anterior e do dia, range de abertura,
  pivos de swing M5/M15, zonas de oferta/demanda M5 frescas, numeros redondos, TWAP do dia, posicao no range), D horario, E sequencia de trades.
Alvo: 'entrada errada' = o preco foi pelo menos BADMAE pts contra a posicao antes da saida (MAE) ; tambem brl (resultado) e cauda.
Estatistica: AUC (Mann-Whitney) por feature, descoberta (<= 2026-10-20) x validacao (>= 2026-10-21), BH, permutacao do maximo (embaralha o alvo dentro do dia).
  python tools/mba/mba_b3_sustenta.py --sym WINZ26 --cache <pasta> --res ctxw.pkl --tag "WIN so TP+recuo" --badmae 60 --out docs/relatorios/mba/b3/sustenta"""
import argparse, glob, os, sys, json, numpy as np, pandas as pd
from scipy import stats
sys.stdout.reconfigure(encoding='utf-8')
ap = argparse.ArgumentParser(); ap.add_argument('--sym'); ap.add_argument('--cache'); ap.add_argument('--res'); ap.add_argument('--tag', default=None); ap.add_argument('--badmae', type=float); ap.add_argument('--out'); ap.add_argument('--round', type=float, default=500)
a = ap.parse_args(); os.makedirs(a.out, exist_ok=True)
days = {}
for f in sorted(glob.glob(os.path.join(a.cache, f'{a.sym}_*.npz'))):
    z = np.load(f); days[os.path.basename(f)[len(a.sym) + 1:-4]] = dict(t=z['t'], bid=z['bid'], ask=z['ask'], sv=z['sv'], av=z['av'])
dk = sorted(days)
# --- barras M5/M15 continuas (bid) e zonas
T = np.concatenate([days[d]['t'] for d in dk]); Bd = np.concatenate([days[d]['bid'] for d in dk])
s = pd.Series(Bd, index=pd.to_datetime(T, unit='ms'))
def bars(tf):
    o = s.resample(tf).ohlc().dropna(); o['end'] = o.index + pd.Timedelta(tf); return o
M5 = bars('5min'); M15 = bars('15min')
def pivots(B, k):
    h, l = B.high.to_numpy(), B.low.to_numpy(); out = []
    for i in range(k, len(B) - k):
        if h[i] > h[i - k:i].max() and h[i] >= h[i + 1:i + k + 1].max(): out.append((B.index[i + k] + pd.Timedelta(minutes=0), B.end.iloc[i + k], h[i]))
        if l[i] < l[i - k:i].min() and l[i] <= l[i + 1:i + k + 1].min(): out.append((B.index[i + k], B.end.iloc[i + k], l[i]))
    return pd.DataFrame(out, columns=['_', 'conf', 'p'])
PV5 = pivots(M5, 2); PV15 = pivots(M15, 2)
rng5 = (M5.high - M5.low); atr5 = rng5.rolling(12, min_periods=6).mean()
def zones(B, mult=1.2):
    atr = (B.high - B.low).rolling(14, min_periods=8).mean().shift(1).to_numpy(); o, h, l, c = (B[x].to_numpy() for x in ('open', 'high', 'low', 'close')); out = []
    for i in range(14, len(B)):
        if not np.isfinite(atr[i]) or abs(c[i] - o[i]) < mult * atr[i]: continue
        tipo = 'D' if c[i] > o[i] else 'S'; zl, zh = l[i - 1], h[i - 1]
        later = B.iloc[i + 1:]; hit = later[(later.high >= zl)] if tipo == 'S' else later[(later.low <= zh)]
        out.append((tipo, B.end.iloc[i], hit.index[0] if len(hit) else pd.Timestamp.max, zl, zh))
    return pd.DataFrame(out, columns=['tipo', 'nasce', 'tocada', 'lo', 'hi'])
Z5 = zones(M5)
dayinfo = {}
for i, d in enumerate(dk):
    b = days[d]['bid']; dayinfo[d] = dict(H=b.max(), L=b.min(), C=b[-1])
R = pd.read_pickle(a.res); C = json.load(open(a.res + '.cfg.json')); R['tag'] = [C[i]['tag'] for i in R.cid]
if a.tag: R = R[R.tag == a.tag]
R = R.sort_values(['dia', 't0']).reset_index(drop=True)
rows = []; prev_t = None
for ix, r in R.iterrows():
    D = days[r.dia]; t, bid, ask, sv, av = D['t'], D['bid'], D['ask'], D['sv'], D['av']; e = int(np.searchsorted(t, r.t0)); d = int(r.lado); p = float(r.entry); now = pd.to_datetime(int(r.t0), unit='ms')
    f = dict(dia=r.dia, brl=r.brl, mae=r.mae, bad=float(r.mae >= a.badmae), tail=float(r.brl < -a.badmae * (0.2 if a.sym.startswith('WIN') else 10) * 1.0), lado=d)
    f['impulso'] = r.impulso
    # A micro-estrutura
    for w in (1000, 5000, 60000):
        j = int(np.searchsorted(t, r.t0 - w)); f[f'ticks_{w//1000}s'] = (e - j) / (w / 1000)
    f['spread'] = ask[e] - bid[e]
    for w in (1000, 5000):
        j = int(np.searchsorted(t, r.t0 - w)); den = av[j:e + 1].sum(); f[f'fluxo_{w//1000}s_na_direcao'] = d * sv[j:e + 1].sum() / den if den > 0 else 0.0; f[f'volume_{w//1000}s'] = den
    # B volatilidade e deriva (em pts, sinal = a favor da direcao do trade)
    for w, nm in ((60000, '1m'), (300000, '5m'), (900000, '15m'), (3600000, '60m')):
        j = int(np.searchsorted(t, r.t0 - w)); seg = bid[j:e + 1]
        f[f'range_{nm}'] = seg.max() - seg.min() if len(seg) else np.nan; f[f'deriva_{nm}_na_direcao'] = d * (bid[e] - seg[0]) if len(seg) else np.nan
    f['range_1m_sobre_5m'] = f['range_1m'] / (f['range_5m'] + 1e-9)
    # C regioes e zonas
    hs = bid[:e + 1]; dayH, dayL = hs.max(), hs.min(); span = max(dayH - dayL, 1e-9)
    f['pos_no_range_dia'] = (p - dayL) / span; f['range_dia_ate_agora'] = span
    f['twap_dist_na_direcao'] = d * (p - hs.mean())
    j15 = int(np.searchsorted(t, t[0] + 15 * 60000)); orh, orl = bid[:max(j15, 1)].max(), bid[:max(j15, 1)].min(); f['dentro_range_abertura'] = float(e <= j15 or orl <= p <= orh)
    f['room_dia_extremo'] = (dayH - p) if d > 0 else (p - dayL)      # espaco ate a maxima (compra) / minima (venda) do dia
    f['dist_extremo_oposto'] = (p - dayL) if d > 0 else (dayH - p)
    f['room_range_abertura'] = ((orh - p) if d > 0 else (p - orl)); f['fora_range_abertura_na_direcao'] = float((p > orh) if d > 0 else (p < orl))
    prev = dk[dk.index(r.dia) - 1] if dk.index(r.dia) > 0 else None
    atr = atr5[:now].dropna(); at = float(atr.iloc[-1]) if len(atr) else np.nan; f['atr_m5'] = at
    if prev:
        pi = dayinfo[prev]; f['room_max_ant'] = pi['H'] - p if d > 0 else np.nan; f['room_min_ant'] = p - pi['L'] if d < 0 else np.nan
        f['dist_fech_ant_na_direcao'] = d * (p - pi['C']); f['acima_max_dia_ant'] = float(p > pi['H']); f['abaixo_min_dia_ant'] = float(p < pi['L'])
        f['room_nivel_dia_ant'] = min([x for x in ((pi['H'] - p) if d > 0 else None, (pi['C'] - p) * d if (pi['C'] - p) * d > 0 else None, (p - pi['L']) if d < 0 else None) if x is not None and x > 0] or [np.nan])
    # pivos M5 / M15 acima e abaixo; o mais proximo A FRENTE e ATRAS da direcao
    for nm, PV in (('m5', PV5), ('m15', PV15)):
        q = PV[(PV.conf <= now) & (PV.conf >= now - pd.Timedelta(hours=24))].p.to_numpy()
        ah = q[(q - p) * d > 0]; bh_ = q[(q - p) * d < 0]
        f[f'room_pivo_{nm}_a_frente'] = np.min(np.abs(ah - p)) if len(ah) else np.nan; f[f'dist_pivo_{nm}_atras'] = np.min(np.abs(bh_ - p)) if len(bh_) else np.nan
        f[f'n_pivos_{nm}_ate_1atr_a_frente'] = float((np.abs(ah - p) <= at).sum()) if np.isfinite(at) else np.nan
    zf = Z5[(Z5.nasce <= now) & (Z5.tocada > now) & (Z5.nasce >= now - pd.Timedelta(hours=24))]
    adv = zf[zf.tipo == ('S' if d > 0 else 'D')]; sup = zf[zf.tipo == ('D' if d > 0 else 'S')]
    f['room_zona_oposta'] = ((adv.lo - p).min() if d > 0 else (p - adv.hi).min()) if len(adv) else np.nan
    f['dist_zona_de_apoio'] = ((p - sup.hi).min() if d > 0 else (sup.lo - p).min()) if len(sup) else np.nan
    f['n_zonas_opostas_frescas'] = float(len(adv)); f['n_zonas_apoio_frescas'] = float(len(sup))
    f['dentro_zona_oposta'] = float(((adv.lo <= p) & (adv.hi >= p)).any()) if len(adv) else 0.0; f['dentro_zona_apoio'] = float(((sup.lo <= p) & (sup.hi >= p)).any()) if len(sup) else 0.0
    rn = a.round; up = (np.ceil(p / rn) * rn - p); dn_ = (p - np.floor(p / rn) * rn); f['room_redondo'] = up if d > 0 else dn_; f['dist_redondo_atras'] = dn_ if d > 0 else up
    # D horario
    f['min_desde_abertura'] = (r.t0 - t[0]) / 60000.0; f['dia_semana'] = pd.Timestamp(r.dia).weekday()
    # E sequencia
    f['min_desde_trade_anterior'] = (r.t0 - prev_t) / 60000.0 if prev_t is not None and prev_t <= r.t0 else np.nan
    rows.append(f); prev_t = r.t0
X = pd.DataFrame(rows)
X['prev_brl'] = X.brl.shift(1); X['n_trades_10min'] = [((X.dia == x.dia) & (X.index < i) & (X.index >= i - 30)).sum() for i, x in X.iterrows()]
X['mesma_direcao_anterior'] = (X.lado == X.lado.shift(1)).astype(float)
X.to_pickle(os.path.join(a.out, f'{a.sym}_sustenta_X.pkl'))
FE = [c for c in X.columns if c not in ('dia', 'brl', 'mae', 'bad', 'tail', 'lado')]
X['fase'] = np.where(X.dia <= '2026-10-20', 'desc', 'valid')
print(f"{a.sym} {a.tag}: {len(X)} trades; entrada errada (MAE >= {a.badmae} pts): {100*X.bad.mean():.1f}% ; features {len(FE)}")
def auc(v, y):
    m = np.isfinite(v); v, y = v[m], y[m].astype(bool)
    if y.sum() < 6 or (~y).sum() < 6 or np.nanstd(v) == 0: return np.nan, np.nan
    u = stats.mannwhitneyu(v[y], v[~y]); return u.statistic / (y.sum() * (~y).sum()), u.pvalue
res = []
for fe in FE:
    A, pa = auc(X[fe].to_numpy(float), X.bad.to_numpy()); Ad, pd_ = auc(X[X.fase == 'desc'][fe].to_numpy(float), X[X.fase == 'desc'].bad.to_numpy()); Av, pv = auc(X[X.fase == 'valid'][fe].to_numpy(float), X[X.fase == 'valid'].bad.to_numpy())
    rho, pr = stats.spearmanr(X[fe], X.brl, nan_policy='omit')
    res.append(dict(feature=fe, n=int(X[fe].notna().sum()), auc_bad=A, p=pa, auc_desc=Ad, p_desc=pd_, auc_valid=Av, p_valid=pv, spearman_brl=rho, p_brl=pr))
Rz = pd.DataFrame(res); Rz['q_bh'] = np.nan; ok = Rz.p.notna(); pp = Rz.loc[ok, 'p'].to_numpy(); o = np.argsort(pp); q = pp[o] * len(pp) / (np.arange(len(pp)) + 1); q = np.minimum.accumulate(q[::-1])[::-1]; tmp = np.empty(len(pp)); tmp[o] = np.minimum(q, 1); Rz.loc[ok, 'q_bh'] = tmp
# permutacao do maximo |AUC-0.5| (embaralha 'bad' dentro do dia)
rng = np.random.default_rng(5); mx = []
for _ in range(300):
    y = X.bad.to_numpy().copy()
    for d_, idx in X.groupby('dia').indices.items(): y[idx] = rng.permutation(y[idx])
    mx.append(max(abs((auc(X[fe].to_numpy(float), y)[0] or 0.5) - 0.5) if np.isfinite(auc(X[fe].to_numpy(float), y)[0]) else 0 for fe in FE))
thr = np.percentile(mx, 95)
Rz['sentido'] = np.where(Rz.auc_bad > 0.5, 'maior => mais erro', 'maior => menos erro')
Rz['sustenta'] = (Rz.q_bh < 0.10) & (np.sign(Rz.auc_desc - .5) == np.sign(Rz.auc_valid - .5)) & (Rz.p_valid < 0.15)
Rz = Rz.reindex(Rz.p.sort_values().index); Rz.to_csv(os.path.join(a.out, f'{a.sym}_sustenta_testes.csv'), index=False, float_format='%.4f')
pd.set_option('display.width', 230); pd.set_option('display.max_columns', 30)
print(f"limiar da permutacao (95%) para o maior |AUC-0,5| entre {len(FE)} features: {thr:.3f}")
print(Rz.head(18)[['feature', 'n', 'auc_bad', 'p', 'q_bh', 'auc_desc', 'auc_valid', 'p_valid', 'spearman_brl', 'sentido', 'sustenta']].round(3).to_string(index=False))
# tercis das features que mais se destacam
print('\nTAXA DE ENTRADA ERRADA POR TERCIL (top 8 por p)')
for fe in Rz.feature.head(8):
    v = X[fe]
    if v.nunique() < 4: continue
    qq = pd.qcut(v.rank(method='first'), 3, labels=['baixo', 'medio', 'alto'])
    t_ = X.groupby(qq, observed=True).agg(n=('bad', 'size'), erro=('bad', lambda x: 100 * x.mean()), brl=('brl', 'mean'), faixa_lo=(fe, 'min'), faixa_hi=(fe, 'max'))
    print(fe); print(t_.round(2).to_string())
