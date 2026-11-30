#!/usr/bin/env python3
"""XAUUSD: S/R de swing (topos e fundos), abertura/pivots semanais e mensais e zonas de oferta e demanda como fatores das FALHAS dos 10 horarios estaveis.
Tudo conhecido no instante da entrada (pivo so existe depois de confirmado por K barras; zona so existe depois que o candle de impulso fechou; zona fresca = ainda nao tocada).
Reaproveita os casos de falhas_contexto_X.pkl (mesmos dias/horarios/alvos) e adiciona as colunas novas. Teste: AUC (falha vs acerto) por combinacao, descoberta/validacao,
bootstrap por data e versao estratificada por combinacao x ano x tercil de ATR (o controle que mostrou que o ATR domina).
  python tools/mba/mba_xau_falhas_sr.py
"""
import sys, numpy as np, pandas as pd
from scipy import stats
sys.path.insert(0, 'tools/mba'); import mba_report as r
sys.stdout.reconfigure(encoding='utf-8')
R = "C:/Users/luiz_/AppData/Roaming/MetaQuotes/Terminal/Common/Files/MarketBehaviorAnalyzer/Raw_Trading_Ltd/"
OUT = 'docs/relatorios/mba/xau_horarios/'
PT = 0.01
X = pd.read_pickle(OUT + 'falhas_contexto_X.pkl'); X['data'] = pd.to_datetime(X.data)
G = r.load_candles(R + 'XAUUSD/LIVE', 'M15').set_index('t').sort_index(); G['d'] = G.index.normalize()
gh, gl = G.high.to_numpy(float), G.low.to_numpy(float); gt = G.index.to_numpy()

# ---------- barras D1 e H4 (calendario do servidor) ----------
D1 = G.groupby('d').agg(o=('open', 'first'), h=('high', 'max'), l=('low', 'min'), c=('close', 'last'), n=('close', 'size')); D1 = D1[D1.n >= 20].drop(columns='n')
D1['start'] = D1.index; D1['end'] = D1.index + pd.Timedelta(days=1)
H4 = G.resample('4h').agg(o=('open', 'first'), h=('high', 'max'), l=('low', 'min'), c=('close', 'last'), n=('close', 'size')); H4 = H4[H4.n >= 12].drop(columns='n')
H4['start'] = H4.index; H4['end'] = H4.index + pd.Timedelta(hours=4)
for B in (D1, H4):
    B['rng'] = B.h - B.l; B['atr'] = B.rng.rolling(14).mean().shift(1)
ATRD = D1.atr


def pivots(B, k):
    h, l = B.h.to_numpy(), B.l.to_numpy(); out = []
    for i in range(k, len(B) - k):
        if h[i] > h[i - k:i].max() and h[i] >= h[i + 1:i + k + 1].max(): out.append(('H', B.start.iloc[i], B.end.iloc[i + k], h[i]))
        if l[i] < l[i - k:i].min() and l[i] <= l[i + 1:i + k + 1].min(): out.append(('L', B.start.iloc[i], B.end.iloc[i + k], l[i]))
    return pd.DataFrame(out, columns=['tipo', 'barra', 'conf', 'preco'])


def zones(B, mult=1.0):
    """Zona de oferta/demanda: candle-base imediatamente antes de um candle de impulso (corpo >= mult x ATR da propria barra). Nasce quando o impulso fecha."""
    o, h, l, c, atr = (B[x].to_numpy(float) for x in ('o', 'h', 'l', 'c', 'atr')); out = []
    for i in range(15, len(B)):
        if not np.isfinite(atr[i]): continue
        body = c[i] - o[i]
        if abs(body) >= mult * atr[i]:
            tipo = 'D' if body > 0 else 'S'                      # impulso de alta cria DEMANDA; impulso de baixa cria OFERTA
            zlo, zhi = l[i - 1], h[i - 1]; born = B.end.iloc[i]
            # primeira vez em que o preco tocou a zona depois de nascer (M15)
            j0 = np.searchsorted(gt, born.to_datetime64())
            if tipo == 'S': idx = np.nonzero(gh[j0:] >= zlo)[0]
            else: idx = np.nonzero(gl[j0:] <= zhi)[0]
            touched = G.index[j0 + idx[0]] if len(idx) else pd.Timestamp.max
            out.append((tipo, born, touched, zlo, zhi))
    return pd.DataFrame(out, columns=['tipo', 'nasce', 'tocada', 'lo', 'hi'])


PV = {'D1': pivots(D1, 3), 'H4': pivots(H4, 3)}
ZN = {'D1': zones(D1), 'H4': zones(H4)}
print('pivos D1:', len(PV['D1']), 'H4:', len(PV['H4']), '| zonas D1:', len(ZN['D1']), 'H4:', len(ZN['H4']))
# periodos semanais/mensais
D1['wk'] = D1.index.to_period('W-SUN'); D1['mo'] = D1.index.to_period('M')
W = D1.groupby('wk').agg(o=('o', 'first'), h=('h', 'max'), l=('l', 'min'), c=('c', 'last')); M = D1.groupby('mo').agg(o=('o', 'first'), h=('h', 'max'), l=('l', 'min'), c=('c', 'last'))


def feats(date, slot):
    t = pd.Timestamp(date) + pd.Timedelta(hours=int(slot[:2]), minutes=int(slot[3:]))
    e = G[(G.index == t)]
    if e.empty or date not in ATRD.index or not np.isfinite(ATRD.loc[date]): return None
    op = float(e.open.iloc[0]); atr = float(ATRD.loc[date]); p = {}
    for tf in ('D1', 'H4'):
        pv = PV[tf]; pv = pv[pv.conf <= t]
        H = pv[(pv.tipo == 'H') & (pv.preco >= op)].preco.to_numpy(); L = pv[(pv.tipo == 'L') & (pv.preco <= op)].preco.to_numpy()
        # so topos RECENTES contam como resistencia: janela de 90 dias para D1 e 15 dias para H4
        recent = pv[pv.barra >= t - pd.Timedelta(days=90 if tf == 'D1' else 15)]
        Hr = recent[(recent.tipo == 'H') & (recent.preco >= op)].preco.to_numpy(); Lr = recent[(recent.tipo == 'L') & (recent.preco <= op)].preco.to_numpy()
        p[f'swing{tf}_topo_acima_atr'] = (Hr.min() - op) / atr if len(Hr) else np.nan
        p[f'swing{tf}_fundo_abaixo_atr'] = (op - Lr.max()) / atr if len(Lr) else np.nan
        p[f'swing{tf}_n_topos_ate_1atr'] = float(((Hr - op) / atr <= 1.0).sum()); p[f'swing{tf}_n_topos_ate_2atr'] = float(((Hr - op) / atr <= 2.0).sum())
        p[f'swing{tf}_topo_acima_pts'] = (Hr.min() - op) / PT if len(Hr) else np.nan
        # zonas frescas
        z = ZN[tf]; z = z[(z.nasce <= t) & (z.tocada > t) & (z.nasce >= t - pd.Timedelta(days=120 if tf == 'D1' else 20))]
        S = z[(z.tipo == 'S') & (z.lo >= op - 0.0)]; Dm = z[(z.tipo == 'D') & (z.hi <= op + 0.0)]
        inS = z[(z.tipo == 'S') & (z.lo <= op) & (z.hi >= op)]; inD = z[(z.tipo == 'D') & (z.lo <= op) & (z.hi >= op)]
        p[f'zona{tf}_oferta_acima_atr'] = (S.lo.min() - op) / atr if len(S) else np.nan
        p[f'zona{tf}_demanda_abaixo_atr'] = (op - Dm.hi.max()) / atr if len(Dm) else np.nan
        p[f'zona{tf}_oferta_ate_1atr'] = float(len(S[(S.lo - op) / atr <= 1.0])); p[f'zona{tf}_dentro_oferta'] = float(len(inS) > 0); p[f'zona{tf}_dentro_demanda'] = float(len(inD) > 0)
        p[f'zona{tf}_n_ofertas_frescas'] = float(len(S)); p[f'zona{tf}_n_demandas_frescas'] = float(len(Dm))
    wk = D1.loc[date].wk if date in D1.index else None; mo = D1.loc[date].mo if date in D1.index else None
    if wk is None: return None
    # abertura semanal/mensal: 1a barra D1 do periodo (a de hoje inclui hoje; usa o open, conhecido)
    p['dist_abertura_semana_atr'] = (op - W.loc[wk].o) / atr; p['dist_abertura_mes_atr'] = (op - M.loc[mo].o) / atr
    p['acima_abertura_semana'] = float(op > W.loc[wk].o); p['acima_abertura_mes'] = float(op > M.loc[mo].o)
    pw = W.loc[wk - 1] if (wk - 1) in W.index else None; pm = M.loc[mo - 1] if (mo - 1) in M.index else None
    for nm, q in (('semana', pw), ('mes', pm)):
        if q is None: continue
        P = (q.h + q.l + q.c) / 3; R1 = 2 * P - q.l; S1 = 2 * P - q.h; R2 = P + (q.h - q.l); S2 = P - (q.h - q.l)
        p[f'dist_pivot_{nm}_atr'] = (op - P) / atr; p[f'dist_R1_{nm}_atr'] = (R1 - op) / atr; p[f'dist_S1_{nm}_atr'] = (op - S1) / atr
        p[f'dist_R2_{nm}_atr'] = (R2 - op) / atr; p[f'acima_pivot_{nm}'] = float(op > P); p[f'dist_fech_{nm}_ant_atr'] = (op - q.c) / atr
    # toque recente: o preco ja testou o nivel acima hoje antes da entrada?  (primeiro toque = rejeicao potencial)
    return p


cache = {}; rows = []
for i, rw in X.iterrows():
    k = (rw.data, rw.slot)
    if k not in cache: cache[k] = feats(rw.data, rw.slot)
    ft = cache[k]
    rows.append(ft if ft is not None else {})
N = pd.DataFrame(rows, index=X.index); XN = pd.concat([X[['slot', 'alvo', 'data', 'fail', 'atr_diario_pts']], N], axis=1)
XN = XN.dropna(subset=['dist_abertura_semana_atr']); XN['ano'] = XN.data.dt.year
XN.to_pickle(OUT + 'falhas_sr_X.pkl')
FE = [c for c in N.columns]
print('linhas', len(XN), 'features novas', len(FE))


def bh(p):
    p = np.asarray(p, float); n = np.isfinite(p).sum(); out = np.full(len(p), np.nan); ok = np.where(np.isfinite(p))[0]
    o = ok[np.argsort(p[ok])]; q = p[o] * n / (np.arange(len(o)) + 1); q = np.minimum.accumulate(q[::-1])[::-1]; out[o] = np.minimum(q, 1); return out


def auc_p(v, y):
    m = np.isfinite(v); v, y = v[m], y[m]
    if y.sum() < 5 or (~y).sum() < 5: return np.nan, np.nan, int(y.sum()), len(y)
    u = stats.mannwhitneyu(v[y], v[~y], alternative='two-sided'); return u.statistic / (y.sum() * (~y).sum()), u.pvalue, int(y.sum()), len(y)


# 1) por combinacao: bruto + descoberta/validacao
res = []
for (slot, T), x in XN.groupby(['slot', 'alvo']):
    x = x.sort_values('data'); cut = x.data.iloc[int(len(x) * 0.6)]; A, V = x[x.data < cut], x[x.data >= cut]
    for fe in FE:
        al, pl, nf, nn = auc_p(x[fe].to_numpy(float), x.fail.to_numpy(bool)); a, pa, _, _ = auc_p(A[fe].to_numpy(float), A.fail.to_numpy(bool)); b, pb, _, _ = auc_p(V[fe].to_numpy(float), V.fail.to_numpy(bool))
        res.append(dict(slot=slot, alvo=T, feature=fe, falhas=nf, n=nn, auc_total=al, p_total=pl, auc_desc=a, p_desc=pa, auc_valid=b, p_valid=pb))
Rz = pd.DataFrame(res); Rz['q_bh'] = bh(Rz.p_total.to_numpy()); Rz['confirma'] = (Rz.p_desc < 0.05) & (Rz.p_valid < 0.10) & (np.sign(Rz.auc_desc - .5) == np.sign(Rz.auc_valid - .5))
Rz.to_csv(OUT + 'falhas_sr_testes.csv', index=False, float_format='%.4f')
print('testes', len(Rz), '| p<0.05 bruto:', int((Rz.p_total < 0.05).sum()), '(acaso ~%.0f)' % (0.05 * Rz.p_total.notna().sum()), '| q<0.10:', int((Rz.q_bh < 0.10).sum()), '| confirma desc+valid:', int(Rz.confirma.sum()))

# 2) estratificado combinacao x ano x tercil de ATR (controle) + bootstrap por data
XN['atr_t'] = XN.groupby('ano').atr_diario_pts.transform(lambda s: pd.qcut(s.rank(method='first'), 3, labels=['baixo', 'medio', 'alto']))
cells = [(k, g) for k, g in XN.groupby(['slot', 'alvo', 'ano', 'atr_t'], observed=True) if g.fail.sum() >= 3 and (~g.fail).sum() >= 10]
est = []
for fe in FE:
    zs = []; den = 0.0; aucs = []; ws = []
    for k, g in cells:
        v = g[fe].to_numpy(float); y = g.fail.to_numpy(bool); m = np.isfinite(v)
        if y[m].sum() < 3 or (~y[m]).sum() < 5 or np.nanstd(v[m]) == 0: continue
        n1, n0 = y[m].sum(), (~y[m]).sum(); u = stats.mannwhitneyu(v[m][y[m]], v[m][~y[m]]); zs.append(u.statistic - n1 * n0 / 2); den += n1 * n0 * (n1 + n0 + 1) / 12; aucs.append(u.statistic / (n1 * n0)); ws.append(n1 * n0)
    if den > 0:
        z = np.sum(zs) / np.sqrt(den); est.append(dict(feature=fe, auc_estrat=float(np.average(aucs, weights=ws)), z=z, p=2 * (1 - stats.norm.cdf(abs(z))), celulas=len(aucs)))
E = pd.DataFrame(est).sort_values('p'); E['q_bh'] = bh(E.p.to_numpy())
rng = np.random.default_rng(11); dates = np.array(sorted(XN.data.unique())); grp = {d: g for d, g in XN.groupby('data')}
top = list(E.feature.head(12)); bs = {f: [] for f in top}
for b in range(150):
    Z = pd.concat([grp[d] for d in rng.choice(dates, len(dates), replace=True)])
    for fe in top:
        a_ = []; w_ = []
        for (slot, T), x in Z.groupby(['slot', 'alvo']):
            a, _, nf, _ = auc_p(x[fe].to_numpy(float), x.fail.to_numpy(bool))
            if np.isfinite(a): a_.append(a); w_.append(nf)
        bs[fe].append(np.average(a_, weights=w_) if a_ else np.nan)
E['auc_bruto_ic_lo'] = [np.nanpercentile(bs[f], 2.5) if f in bs else np.nan for f in E.feature]; E['auc_bruto_ic_hi'] = [np.nanpercentile(bs[f], 97.5) if f in bs else np.nan for f in E.feature]
E.to_csv(OUT + 'falhas_sr_estratificado.csv', index=False, float_format='%.4f')
pd.set_option('display.width', 220)
print('\nESTRATIFICADO (combinacao x ano x ATR):'); print(E.round(4).head(22).to_string(index=False))

# 3) regras simples: taxa de falha com/sem proximidade (bruto e dentro do mesmo ano)
def tab(nome, mask):
    a = XN[mask]; b = XN[~mask]
    anos = ' | '.join(f"{y}: {100 * a[a.ano == y].fail.mean():.1f}% vs {100 * b[b.ano == y].fail.mean():.1f}%" for y in (2024, 2025, 2026) if (a.ano == y).sum() > 30)
    print(f"{nome:62s} perto: n={len(a):5d} falha={100 * a.fail.mean():5.2f}% | longe: n={len(b):5d} {100 * b.fail.mean():5.2f}% || {anos}")
print('\nREGRAS SIMPLES (perto vs longe; por ano):')
tab('topo de swing D1 (90d) a <=0.5 ATR acima', XN.swingD1_topo_acima_atr <= 0.5)
tab('topo de swing D1 (90d) a <=1.0 ATR acima', XN.swingD1_topo_acima_atr <= 1.0)
tab('topo de swing H4 (15d) a <=0.5 ATR acima', XN.swingH4_topo_acima_atr <= 0.5)
tab('2+ topos de swing D1 ate 1 ATR (zona de resistencia)', XN.swingD1_n_topos_ate_1atr >= 2)
tab('zona de OFERTA fresca D1 a <=1 ATR acima', XN.zonaD1_oferta_ate_1atr >= 1)
tab('zona de OFERTA fresca H4 a <=1 ATR acima', XN.zonaH4_oferta_ate_1atr >= 1)
tab('dentro de zona de oferta (D1)', XN.zonaD1_dentro_oferta == 1)
tab('dentro de zona de oferta (H4)', XN.zonaH4_dentro_oferta == 1)
tab('dentro de zona de DEMANDA (H4)', XN.zonaH4_dentro_demanda == 1)
tab('preco acima da abertura da semana', XN.acima_abertura_semana == 1)
tab('preco acima da abertura do mes', XN.acima_abertura_mes == 1)
tab('R1 semanal a <=0.5 ATR acima', XN.dist_R1_semana_atr <= 0.5)
tab('R1 mensal a <=0.5 ATR acima', XN.dist_R1_mes_atr <= 0.5)
tab('preco acima do pivot mensal', XN.acima_pivot_mes == 1)
