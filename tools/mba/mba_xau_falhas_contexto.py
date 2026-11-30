#!/usr/bin/env python3
"""XAUUSD: o que distingue os dias SEM ALVO dos dias com alvo nos 10 horarios estaveis (compra, alvo ou 23:30, sem stop)?
Fatores de CONTEXTO conhecidos no instante da entrada (sem look-ahead): distancia a maxima/minima do dia anterior, semana anterior/atual, mes anterior/atual,
20 e 60 dias, maxima do periodo, numeros redondos, posicao no range, tendencia, volatilidade, gap, calendario e noticias agendadas.
Teste por combinacao (horario x alvo): AUC falha-vs-acerto (Mann-Whitney), taxa de falha por tercil, descoberta (60% inicial) x validacao (40% final), BH.
  python tools/mba/mba_xau_falhas_contexto.py
Entrada: docs/relatorios/mba/xau_horarios/falhas_todos.pkl (tabela de falhas) + candles M15 XAUUSD (IC Markets, MBA) + calendario do MBA.
"""
import sys, numpy as np, pandas as pd
from scipy import stats
sys.path.insert(0, 'tools/mba'); import mba_report as r
sys.stdout.reconfigure(encoding='utf-8')
R = "C:/Users/luiz_/AppData/Roaming/MetaQuotes/Terminal/Common/Files/MarketBehaviorAnalyzer/Raw_Trading_Ltd/"
OUT = 'docs/relatorios/mba/xau_horarios/'
PT = 0.01

D = pd.read_pickle(OUT + 'falhas_todos.pkl'); D['fail'] = ~D.hit
G = r.load_candles(R + 'XAUUSD/LIVE', 'M15').set_index('t').sort_index(); G['d'] = G.index.normalize(); G['hm'] = G.index.strftime('%H:%M')
news = pd.read_csv(R + 'XAUUSD/LIVE/NEWS/news_part001.csv')
news['t'] = pd.to_datetime(news.event_time_server, format='%Y.%m.%d %H:%M:%S'); n3 = news[news.importance == 3]

# ---- diario (dia de calendario do servidor)
dg = G.groupby('d').agg(o=('open', 'first'), h=('high', 'max'), l=('low', 'min'), c=('close', 'last'), n=('close', 'size'))
dg = dg[dg.n >= 20]
dg['rng'] = dg.h - dg.l
dg['atrd'] = dg.rng.rolling(14).mean().shift(1)            # ATR diario de 14 dias, so dias anteriores
dg['atr60'] = dg.rng.rolling(60).mean().shift(1)
dg['sma20'] = dg.c.rolling(20).mean().shift(1); dg['sma50'] = dg.c.rolling(50).mean().shift(1)
dg['rsi'] = np.nan
delta = dg.c.diff(); up = delta.clip(lower=0).rolling(14).mean(); dn = (-delta.clip(upper=0)).rolling(14).mean(); dg['rsi'] = (100 - 100 / (1 + up / dn)).shift(1)
dg['wk'] = dg.index.to_period('W-SUN'); dg['mo'] = dg.index.to_period('M')
wk = dg.groupby('wk').agg(h=('h', 'max'), l=('l', 'min')); mo = dg.groupby('mo').agg(h=('h', 'max'), l=('l', 'min'))
days = list(dg.index)
DOW = {d: i for i, d in enumerate(days)}


def feats(date, slot):
    if date not in DOW: return None
    i = DOW[date]
    if i < 60: return None
    row = dg.loc[date]; atrd = row.atrd
    g = G[(G.d == date)]
    e = g[g.hm == slot]
    if e.empty: return None
    op = float(e.open.iloc[0]); pre = g[g.hm < slot]
    prev = dg.iloc[i - 1]; p = {}
    cwk = dg[(dg.wk == row.wk) & (dg.index < date)]; cmo = dg[(dg.mo == row.mo) & (dg.index < date)]
    pwk = wk.loc[row.wk - 1] if (row.wk - 1) in wk.index else None
    pmo = mo.loc[row.mo - 1] if (row.mo - 1) in mo.index else None
    hi_pre = pre.high.max() if len(pre) else np.nan; lo_pre = pre.low.min() if len(pre) else np.nan
    up = lambda lvl: (lvl - op) / atrd                       # distancia ACIMA do preco em ATR diarios (resistencia); negativo = acima do nivel
    dn = lambda lvl: (op - lvl) / atrd                       # distancia ABAIXO (suporte)
    H20 = dg.h.iloc[i - 20:i].max(); L20 = dg.l.iloc[i - 20:i].min(); H60 = dg.h.iloc[i - 60:i].max(); L60 = dg.l.iloc[i - 60:i].min()
    H5 = dg.h.iloc[i - 5:i].max(); L5 = dg.l.iloc[i - 5:i].min(); ATH = dg.h.iloc[:i].max(); ATL = dg.l.iloc[:i].min()
    # inclui o que ja aconteceu hoje antes da entrada
    def with_today(h, l): return (max(h, hi_pre) if pd.notna(hi_pre) else h, min(l, lo_pre) if pd.notna(lo_pre) else l)
    p['res_pdH_atr'] = up(prev.h); p['sup_pdL_atr'] = dn(prev.l)
    p['res_wk_prev_atr'] = up(pwk.h) if pwk is not None else np.nan; p['sup_wk_prev_atr'] = dn(pwk.l) if pwk is not None else np.nan
    p['res_wk_atual_atr'] = up(cwk.h.max()) if len(cwk) else np.nan; p['sup_wk_atual_atr'] = dn(cwk.l.min()) if len(cwk) else np.nan
    p['res_mes_prev_atr'] = up(pmo.h) if pmo is not None else np.nan; p['sup_mes_prev_atr'] = dn(pmo.l) if pmo is not None else np.nan
    p['res_mes_atual_atr'] = up(cmo.h.max()) if len(cmo) else np.nan; p['sup_mes_atual_atr'] = dn(cmo.l.min()) if len(cmo) else np.nan
    p['res_20d_atr'] = up(H20); p['sup_20d_atr'] = dn(L20); p['res_60d_atr'] = up(H60); p['sup_60d_atr'] = dn(L60)
    p['dist_maxima_historica_atr'] = up(ATH); p['dist_minima_historica_atr'] = dn(ATL)
    # menor distancia a QUALQUER resistencia acima (todas as maximas) e a numeros redondos
    lv = [x for x in [prev.h, pwk.h if pwk is not None else None, cwk.h.max() if len(cwk) else None, pmo.h if pmo is not None else None, cmo.h.max() if len(cmo) else None, H20, H60, ATH, hi_pre] if x is not None and pd.notna(x) and x >= op]
    p['resistencia_mais_proxima_atr'] = min([up(x) for x in lv]) if lv else np.nan
    p['tocou_nova_max_20d_hoje'] = float(pd.notna(hi_pre) and hi_pre >= H20); p['tocou_nova_max_60d_hoje'] = float(pd.notna(hi_pre) and hi_pre >= H60)
    p['perto_ATH_1atr'] = float(up(ATH) <= 1.0); p['perto_max_mes_1atr'] = float(len(cmo) > 0 and up(cmo.h.max()) <= 1.0)
    p['dist_redondo100_pts'] = (np.ceil(op / 100) * 100 - op) / PT; p['dist_redondo50_pts'] = (np.ceil(op / 50) * 50 - op) / PT
    p['dist_redondo100_abaixo_pts'] = (op - np.floor(op / 100) * 100) / PT
    # posicao no range
    f = lambda H, L: (op - L) / (H - L) if H > L else np.nan
    p['pos_range_5d'] = f(H5, L5); p['pos_range_20d'] = f(H20, L20); p['pos_range_60d'] = f(H60, L60)
    wkH = cwk.h.max() if len(cwk) else np.nan; wkL = cwk.l.min() if len(cwk) else np.nan
    p['pos_semana_atual'] = f(wkH, wkL) if len(cwk) >= 1 else np.nan
    # tendencia e momentum
    c = dg.c
    p['ret_1d_pct'] = 100 * (prev.c / c.iloc[i - 2] - 1); p['ret_5d_pct'] = 100 * (prev.c / c.iloc[i - 6] - 1); p['ret_20d_pct'] = 100 * (prev.c / c.iloc[i - 21] - 1)
    p['dist_sma20_atr'] = (op - row.sma20) / atrd; p['dist_sma50_atr'] = (op - row.sma50) / atrd; p['rsi14_diario'] = row.rsi
    p['gap_vs_fech_ontem_atr'] = (op - prev.c) / atrd
    p['range_hoje_ate_entrada_atr'] = (hi_pre - lo_pre) / atrd if len(pre) else np.nan
    p['ret_hoje_ate_entrada_atr'] = (op - g.open.iloc[0]) / atrd if len(pre) else np.nan
    p['ret_ult_1h_atr'] = (op - g.open.iloc[max(0, len(pre) - 4)]) / atrd if len(pre) >= 4 else np.nan
    p['atr_diario_pts'] = atrd / PT; p['atr_vs_60d'] = atrd / row.atr60
    p['range_ontem_atr'] = prev.rng / atrd
    p['ontem_fechou_perto_max'] = (prev.c - prev.l) / prev.rng if prev.rng > 0 else np.nan
    # calendario
    p['dia_semana'] = date.weekday(); p['dia_do_mes'] = date.day; p['mes'] = date.month
    nxt = date + pd.offsets.MonthEnd(0); p['dias_ate_fim_mes'] = (nxt - date).days
    t1 = pd.Timestamp(date) + pd.Timedelta(hours=23, minutes=30); t0 = pd.Timestamp(date) + pd.Timedelta(hours=int(slot[:2]), minutes=int(slot[3:]))
    p['noticias_importancia3_ate_23h30'] = float(((n3.t >= t0) & (n3.t <= t1)).sum())
    return p


cache = {}
rows = []
for (slot, T), x in D.groupby(['slot', 'alvo']):
    for _, rw in x.iterrows():
        key = (rw.data, slot)
        if key not in cache: cache[key] = feats(rw.data, slot)
        ft = cache[key]
        if ft is None: continue
        rows.append(dict(slot=slot, alvo=T, data=rw.data, fail=bool(rw.fail), **ft))
X = pd.DataFrame(rows); X.to_pickle(OUT + 'falhas_contexto_X.pkl')
FE = [c for c in X.columns if c not in ('slot', 'alvo', 'data', 'fail')]
print('linhas', len(X), 'combinacoes', X.groupby(['slot', 'alvo']).ngroups, 'features', len(FE), 'datas', X.data.min().date(), X.data.max().date())


def bh(p):
    p = np.asarray(p, float); n = np.isfinite(p).sum(); out = np.full(len(p), np.nan); ok = np.where(np.isfinite(p))[0]
    o = ok[np.argsort(p[ok])]; q = p[o] * n / (np.arange(len(o)) + 1); q = np.minimum.accumulate(q[::-1])[::-1]; out[o] = np.minimum(q, 1); return out


def auc_p(v, y):
    m = np.isfinite(v); v, y = v[m], y[m]
    if y.sum() < 5 or (~y).sum() < 5: return np.nan, np.nan, int(y.sum()), len(y)
    u = stats.mannwhitneyu(v[y], v[~y], alternative='two-sided')
    return u.statistic / (y.sum() * (~y).sum()), u.pvalue, int(y.sum()), len(y)       # AUC > 0.5: falha tem valor MAIOR


res = []
for (slot, T), x in X.groupby(['slot', 'alvo']):
    x = x.sort_values('data'); cut = x.data.iloc[int(len(x) * 0.6)]
    A, V = x[x.data < cut], x[x.data >= cut]
    for fe in FE:
        a, pa, na, _ = auc_p(A[fe].to_numpy(float), A.fail.to_numpy(bool)); b, pb, nb, _ = auc_p(V[fe].to_numpy(float), V.fail.to_numpy(bool))
        al, pl, nf, nn = auc_p(x[fe].to_numpy(float), x.fail.to_numpy(bool))
        res.append(dict(slot=slot, alvo=T, feature=fe, falhas=nf, n=nn, auc_total=al, p_total=pl, auc_desc=a, p_desc=pa, falhas_desc=na, auc_valid=b, p_valid=pb, falhas_valid=nb))
Rz = pd.DataFrame(res); Rz['q_bh_total'] = bh(Rz.p_total.to_numpy())
Rz['mesmo_sinal'] = np.sign(Rz.auc_desc - 0.5) == np.sign(Rz.auc_valid - 0.5)
Rz['confirma'] = (Rz.p_desc < 0.05) & (Rz.p_valid < 0.10) & Rz.mesmo_sinal
Rz.to_csv(OUT + 'falhas_contexto_testes.csv', index=False, float_format='%.4f')
print('testes', len(Rz), '| p<0.05 bruto:', int((Rz.p_total < 0.05).sum()), '(esperado por acaso ~%.0f)' % (0.05 * Rz.p_total.notna().sum()), '| q<0.10 (BH):', int((Rz.q_bh_total < 0.10).sum()), '| confirma desc+valid:', int(Rz.confirma.sum()))

# ---- analise agregada: AUC medio por feature entre as 10 combinacoes (ponderado por falhas) com bootstrap por data
agg = []
for fe in FE:
    z = Rz[Rz.feature == fe].dropna(subset=['auc_total'])
    w = z.falhas
    agg.append(dict(feature=fe, auc_medio=float(np.average(z.auc_total, weights=w)), combos_p05=int((z.p_total < 0.05).sum()), combos=len(z), combos_acima50=int((z.auc_total > 0.5).sum())))
Ag = pd.DataFrame(agg)
# bootstrap por data (pool das 10 combinacoes): reamostra datas
rng = np.random.default_rng(7); dates = np.array(sorted(X.data.unique())); grp = {d: g for d, g in X.groupby('data')}
BOOT = 200; bs = {fe: [] for fe in FE}
for b in range(BOOT):
    ds = rng.choice(dates, len(dates), replace=True); Z = pd.concat([grp[d] for d in ds])
    for fe in FE:
        s_ = []
        for (slot, T), x in Z.groupby(['slot', 'alvo']):
            a, _, nf, _ = auc_p(x[fe].to_numpy(float), x.fail.to_numpy(bool))
            if np.isfinite(a): s_.append((a, nf))
        bs[fe].append(np.average([a for a, _ in s_], weights=[w for _, w in s_]) if s_ else np.nan)
Ag['auc_ic95_lo'] = [np.nanpercentile(bs[fe], 2.5) for fe in Ag.feature]; Ag['auc_ic95_hi'] = [np.nanpercentile(bs[fe], 97.5) for fe in Ag.feature]
Ag['ic_exclui_050'] = (Ag.auc_ic95_lo > 0.5) | (Ag.auc_ic95_hi < 0.5)
Ag = Ag.sort_values('auc_medio', key=lambda s: (s - 0.5).abs(), ascending=False)
Ag.to_csv(OUT + 'falhas_contexto_agregado.csv', index=False, float_format='%.4f')
pd.set_option('display.width', 220)
print(Ag.round(3).head(20).to_string(index=False))

# ---- tercis (taxa de falha) para as features que mais se destacam
rows = []
for fe in Ag.feature.head(12):
    for (slot, T), x in X.groupby(['slot', 'alvo']):
        v = x[fe];
        if v.nunique() < 4: continue
        q = pd.qcut(v.rank(method='first'), 3, labels=['baixo', 'medio', 'alto'])
        for lab, g in x.groupby(q, observed=True):
            rows.append(dict(feature=fe, slot=slot, alvo=T, tercil=lab, n=len(g), falhas=int(g.fail.sum())))
Tc = pd.DataFrame(rows).groupby(['feature', 'tercil'], observed=True).agg(n=('n', 'sum'), falhas=('falhas', 'sum')).reset_index(); Tc['taxa_falha_%'] = 100 * Tc.falhas / Tc.n
Tc.to_csv(OUT + 'falhas_contexto_tercis.csv', index=False, float_format='%.2f'); print(Tc.round(2).to_string(index=False))
base = X.fail.mean() * 100; print('taxa de falha base (todas as combinacoes):', round(base, 2), '%')
