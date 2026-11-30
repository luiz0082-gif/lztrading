#!/usr/bin/env python3
"""MBA_B3 - padroes ESTRUTURAIS intradia (condicao conhecida no instante da entrada -> resultado ate o horizonte).

  python tools/mba/mba_b3_struct.py --cache <cache> --sym WINSN --out docs/relatorios/mba/b3/struct

Cada hipotese = (familia, parametros, direcao SEGUIR/REVERTER, instante de entrada t0, horizonte). Uma observacao por dia.
  entrada = abertura da barra M1 do minuto t0 (so usa barras ja fechadas antes de t0); saida = fechamento do horizonte (min fixos) ou 17:55.
  resultado liquido = sinal*(saida-entrada) - custo (WIN 10 pts, WDO 1.0 pt: cenario base). Dias de rolagem excluidos das familias de gap.
  excesso = sinal*(retorno - retorno incondicional medio do periodo): remove a tendencia/deriva do periodo.
Familias: GAP (abertura vs fechamento anterior), OR (retorno dos primeiros N min), PREV (dia anterior: retorno intradia e posicao do fechamento),
MOM (retorno desde a abertura ate t0), VWAP (desvio do preco vs VWAP da sessao em ATRs diarios), ORB (rompimento da faixa de abertura),
LATE (tarde na direcao da manha), VOL (volume real anomalo do minuto anterior).
Descoberta 60% / validacao 40%. FAIXA A: FDR(BH) q<=0.05 na descoberta + validacao t>=1.65; FAIXA B: descoberta t_excesso>=3 + validacao t>=1.65.
Placebo: permutar o sinal entre os dias (mantem a frequencia da condicao, destroi a ligacao com o resultado) N vezes.
"""
import argparse, os, sys, itertools
import numpy as np, pandas as pd
sys.path.insert(0, os.path.dirname(__file__))
from mba_b3_slots import tstats, bh, CFG, hhmm

import warnings
warnings.filterwarnings("ignore")
sys.stdout.reconfigure(encoding="utf-8")
EXIT = 534


class Day:
    def __init__(self, cache, sym):
        z = np.load(os.path.join(cache, f"mat_{sym}.npz"))
        self.z = z
        self.O, self.H, self.L, self.C, self.V = z["O"], z["H"], z["L"], z["C"], z["V"]
        self.ok, self.split, self.roll, self.dow = z["ok"], z["split"], z["roll"], z["dow"]
        self.days = z["days"]
        nd = self.O.shape[0]
        self.nd = nd
        first = z["first"]
        self.o0 = np.array([self.O[i, first[i]] if first[i] >= 0 else np.nan for i in range(nd)])
        self.cl = self.C[:, EXIT]                                          # preco das 17:55
        self.rng_day = np.nanmax(self.H[:, :EXIT + 1], axis=1) - np.nanmin(self.L[:, :EXIT + 1], axis=1)
        # ATR diario (media dos ultimos 14 dias utilizaveis, SEM o dia atual)
        self.atr = np.full(nd, np.nan)
        for i in range(nd):
            prev = [j for j in range(max(0, i - 40), i) if self.ok[j]][-14:]
            if len(prev) >= 10:
                self.atr[i] = np.nanmean(self.rng_day[prev])
        # dia anterior utilizavel
        self.prev = np.full(nd, -1)
        last = -1
        for i in range(nd):
            self.prev[i] = last
            if self.ok[i]: last = i
        pv = self.prev
        self.prev_ret = np.where(pv >= 0, self.cl[np.maximum(pv, 0)] - self.o0[np.maximum(pv, 0)], np.nan)      # retorno intradia do dia anterior
        hi = np.nanmax(self.H[:, :EXIT + 1], axis=1); lo = np.nanmin(self.L[:, :EXIT + 1], axis=1)
        self.prev_clv = np.where(pv >= 0, (self.cl[np.maximum(pv, 0)] - lo[np.maximum(pv, 0)]) / np.maximum(hi[np.maximum(pv, 0)] - lo[np.maximum(pv, 0)], 1e-9), np.nan)
        self.prev_rng = np.where(pv >= 0, self.rng_day[np.maximum(pv, 0)], np.nan)
        prev_close_full = np.array([self.C[pv[i], EXIT] if pv[i] >= 0 else np.nan for i in range(nd)])
        self.gap = self.o0 - prev_close_full
        # VWAP da sessao ate cada minuto (barras fechadas)
        typ = (self.H + self.L + self.C) / 3.0
        pvv = np.where(np.isfinite(typ), typ * self.V, 0.0); vv = np.where(np.isfinite(typ), self.V, 0.0)
        self.vwap = np.cumsum(pvv, axis=1) / np.maximum(np.cumsum(vv, axis=1), 1.0)
        # volume mediano por minuto do dia (todos os dias) p/ razao de volume
        self.vmed = np.nanmedian(np.where(self.ok[:, None], self.V, np.nan), axis=0)

    def result(self, sig, t0, hz):
        """sig [nd] em {-1,0,1}; devolve retorno bruto sinal*(saida-entrada) e retorno bruto da compra (para o excesso)."""
        t0a = np.broadcast_to(np.asarray(t0), (self.nd,))
        idx = np.arange(self.nd)
        ent = self.O[idx, t0a]
        if hz is None:
            ex = self.C[idx, EXIT]
            okh = t0a < EXIT
        else:
            te = t0a + hz - 1
            okh = te <= EXIT
            ex = self.C[idx, np.minimum(te, EXIT)]
        buy = np.where(okh & self.ok, ex - ent, np.nan)
        return sig * buy, buy


def evaluate_rules(D, rules, cost):
    """rules: lista de dicts(nome, sig [nd], t0, hz). Devolve DataFrame com estatisticas e vetores de sinal para o placebo."""
    rows, series = [], []
    sp = D.split
    for r in rules:
        s = r["sig"]
        y, buy = D.result(s, r["t0"], r["hz"])
        trade = (s != 0) & np.isfinite(y)
        # retorno incondicional medio do periodo (para o excesso), por split
        mu = {k: np.nanmean(np.where(sp == k, buy, np.nan)) for k in (0, 1)}
        mu_arr = np.where(sp == 0, mu[0], mu[1])
        net = np.where(trade, y - cost, np.nan)
        exc = np.where(trade, s * (buy - mu_arr), np.nan)
        rec = dict(familia=r["fam"], regra=r["nome"], direcao=r["dir"], entrada=r["entrada"], horizonte="17:55" if r["hz"] is None else f"{r['hz']}min")
        for nm, k in (("d", 0), ("v", 1)):
            m = (sp == k)
            n, mean, sd, t, p = tstats(net[None, :], m)
            n2, mx, sx, tx, px = tstats(exc[None, :], m)
            rec.update({f"n_{nm}": int(n[0]), f"liq_{nm}": mean[0], f"t_{nm}": t[0], f"p_{nm}": p[0], f"exc_{nm}": mx[0], f"t_exc_{nm}": tx[0],
                        f"pct_fav_{nm}": float(np.nanmean(np.where(m & trade, (y > 0), np.nan))) if (m & trade).any() else np.nan})
        rows.append(rec); series.append((s, r["t0"], r["hz"]))
    df = pd.DataFrame(rows)
    df["q_d"] = bh(df["p_d"].to_numpy())
    df["A"] = (df.q_d <= 0.05) & (df.liq_d > 0) & (df.t_exc_d >= 2) & (df.exc_d > 0) & (df.liq_v > 0) & (df.t_v >= 1.65) & (df.exc_v > 0)
    df["B"] = (df.liq_d > 0) & (df.t_exc_d >= 3) & (df.exc_d > 0) & (df.liq_v > 0) & (df.t_v >= 1.65) & (df.exc_v > 0) & (df.n_d >= 40) & (df.n_v >= 25)
    return df, series


def build_rules(D, pctl_cache):
    rules = []
    nd = D.nd
    idx = np.arange(nd)
    def add(fam, nome, sig, t0, hz, dr, entrada=None):
        rules.append(dict(fam=fam, nome=nome, sig=sig.astype(float), t0=t0, hz=hz, dir=dr, entrada=entrada or hhmm(t0 if np.ndim(t0) == 0 else int(np.nanmedian(t0)))))
    HZS = [15, 30, 60, None]
    okd = D.ok & (D.split == 0)
    # ---------------- GAP (exclui rolagem) ----------------
    g = np.where(D.roll | ~np.isfinite(D.gap), np.nan, D.gap)
    gp = np.abs(g[okd & np.isfinite(g)])
    q1, q2 = np.nanpercentile(gp, [33.3, 66.7])
    for lab, lo, hi in (("todos", 0, np.inf), ("pequeno", 0, q1), ("medio", q1, q2), ("grande", q2, np.inf)):
        m = np.isfinite(g) & (np.abs(g) >= lo) & (np.abs(g) < hi)
        base = np.where(m, np.sign(g), 0)
        for t0 in (0, 15, 30):
            for hz in HZS:
                add("GAP", f"gap {lab}", base, t0 + 0, hz, "SEGUIR")
                add("GAP", f"gap {lab}", -base, t0, hz, "REVERTER")
    # ---------------- OR: retorno dos primeiros N min ----------------
    for N in (5, 15, 30, 60):
        ret = D.C[:, N - 1] - D.o0
        mid = np.nanmedian(np.abs(ret[okd]))
        for lab, m in (("todos", np.isfinite(ret)), ("grande", np.isfinite(ret) & (np.abs(ret) >= mid))):
            sg = np.where(m, np.sign(ret), 0)
            for hz in HZS:
                add("OR", f"retorno {N}min {lab}", sg, N, hz, "SEGUIR")
                add("OR", f"retorno {N}min {lab}", -sg, N, hz, "REVERTER")
    # ---------------- PREV: dia anterior ----------------
    for lab, sg0 in (("retorno intradia", np.sign(D.prev_ret)), ("fechamento no topo/fundo", np.where(D.prev_clv > 0.67, 1.0, np.where(D.prev_clv < 0.33, -1.0, 0.0)))):
        for t0 in (0, 15, 30, 60):
            for hz in HZS:
                s0 = np.where(np.isfinite(sg0), sg0, 0)
                add("PREV", lab, s0, t0, hz, "SEGUIR")
                add("PREV", lab, -s0, t0, hz, "REVERTER")
    # dia anterior de range grande / pequeno (condicao de volatilidade) -> direcao do gap do dia
    rq = np.nanpercentile(D.prev_rng[okd], [33.3, 66.7])
    # ---------------- MOM: retorno desde a abertura ate t0 ----------------
    for t0 in (60, 120, 180, 240, 300, 360):
        ret = D.C[:, t0 - 1] - D.o0
        sg = np.where(np.isfinite(ret), np.sign(ret), 0)
        for hz in (30, 60, None):
            add("MOM", "retorno desde a abertura", sg, t0, hz, "SEGUIR")
            add("MOM", "retorno desde a abertura", -sg, t0, hz, "REVERTER")
    # ---------------- VWAP: desvio em ATRs diarios ----------------
    for t0 in (60, 120, 180, 240, 300, 360):
        z = (D.C[:, t0 - 1] - D.vwap[:, t0 - 1]) / D.atr
        for th in (0.15, 0.25, 0.40):
            sg = np.where(np.isfinite(z) & (np.abs(z) >= th), np.sign(z), 0)
            for hz in (15, 30, 60):
                add("VWAP", f"|desvio|>={th} ATR", sg, t0, hz, "SEGUIR")
                add("VWAP", f"|desvio|>={th} ATR", -sg, t0, hz, "REVERTER")
    # ---------------- LATE: tarde na direcao da manha ----------------
    for t_a, t_b in ((0, 360), (0, 300), (180, 360)):
        ret = D.C[:, t_b - 1] - D.O[:, t_a if t_a > 0 else 0]
        ret = np.where(np.isfinite(ret), ret, np.nan)
        sg = np.where(np.isfinite(ret), np.sign(ret), 0)
        for hz in (30, 60, None):
            add("LATE", f"direcao {hhmm(t_a)}-{hhmm(t_b)}", sg, t_b, hz, "SEGUIR")
            add("LATE", f"direcao {hhmm(t_a)}-{hhmm(t_b)}", -sg, t_b, hz, "REVERTER")
    # ---------------- VOL: volume real anomalo no minuto anterior ----------------
    for t0 in (60, 120, 180, 240, 300, 420):
        vr = D.V[:, t0 - 1] / np.maximum(D.vmed[t0 - 1], 1)
        dirb = np.sign(D.C[:, t0 - 1] - D.O[:, t0 - 1])
        for th in (2.0, 3.0):
            sg = np.where(np.isfinite(vr) & (vr >= th), dirb, 0)
            for hz in (5, 15, 30):
                add("VOL", f"volume>={th}x mediana", sg, t0, hz, "SEGUIR")
                add("VOL", f"volume>={th}x mediana", -sg, t0, hz, "REVERTER")
    # ---------------- ORB: rompimento da faixa de abertura (entrada no rompimento) ----------------
    return rules


def orb_rules(D, cost):
    """ORB tem entrada no instante do rompimento (muda por dia): tratado a parte."""
    out = []
    for N in (15, 30, 60):
        hiN = np.nanmax(D.H[:, :N], axis=1); loN = np.nanmin(D.L[:, :N], axis=1)
        nd = D.nd
        t_ent = np.full(nd, -1); sig = np.zeros(nd)
        for i in range(nd):
            if not D.ok[i]: continue
            for t in range(N, 360):                                    # ate 15:00
                up = D.H[i, t] > hiN[i]; dn = D.L[i, t] < loN[i]
                if up and dn: break                                   # ambiguo: descarta
                if up: t_ent[i] = t; sig[i] = 1; break
                if dn: t_ent[i] = t; sig[i] = -1; break
        for dr, sgn in (("SEGUIR", 1), ("REVERTER", -1)):
            for hz in (30, 60, None):
                out.append(dict(fam="ORB", nome=f"rompimento da faixa de {N}min (ate 15:00)", sig=sgn * sig, t0=np.where(t_ent >= 0, t_ent, 0), hz=hz, dir=dr, entrada="no rompimento",
                                _price=np.where(sig > 0, hiN, loN), _valid=(t_ent >= 0)))
    return out


def eval_orb(D, rules, cost):
    """Entrada ao PRECO do nivel rompido (limite de realismo: sem slippage extra alem do custo)."""
    rows = []
    idx = np.arange(D.nd)
    for r in rules:
        t0 = r["t0"]
        ent = r["_price"]
        te = t0 + r["hz"] - 1 if r["hz"] else None
        if r["hz"] is None:
            ex = D.C[idx, EXIT]; okh = (t0 < EXIT)
        else:
            okh = (te <= EXIT); ex = D.C[idx, np.minimum(te, EXIT)]
        buy = np.where(okh & D.ok & r["_valid"], ex - ent, np.nan)
        y = r["sig"] * buy
        trade = np.isfinite(y) & (r["sig"] != 0)
        rec = dict(familia=r["fam"], regra=r["nome"], direcao=r["dir"], entrada=r["entrada"], horizonte="17:55" if r["hz"] is None else f"{r['hz']}min")
        net = np.where(trade, y - cost, np.nan)
        for nm, k in (("d", 0), ("v", 1)):
            m = (D.split == k)
            mu = np.nanmean(np.where(m, buy, np.nan))
            exc = np.where(trade, r["sig"] * (buy - mu), np.nan)
            n, mean, sd, t, p = tstats(net[None, :], m); n2, mx, sx, tx, px = tstats(exc[None, :], m)
            rec.update({f"n_{nm}": int(n[0]), f"liq_{nm}": mean[0], f"t_{nm}": t[0], f"p_{nm}": p[0], f"exc_{nm}": mx[0], f"t_exc_{nm}": tx[0],
                        f"pct_fav_{nm}": float(np.nanmean(np.where(m & trade, (y > 0), np.nan))) if (m & trade).any() else np.nan})
        rows.append(rec)
    return pd.DataFrame(rows)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cache", required=True); ap.add_argument("--sym", required=True); ap.add_argument("--out", required=True)
    ap.add_argument("--placebo", type=int, default=100)
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    D = Day(a.cache, a.sym)
    cfg = CFG[a.sym]; cost = cfg["costs"][1]
    rules = build_rules(D, None)
    df, series = evaluate_rules(D, rules, cost)
    orb = orb_rules(D, cost)
    dfo = eval_orb(D, orb, cost)
    # FDR conjunta (todas as hipoteses das duas tabelas)
    allp = np.r_[df["p_d"].to_numpy(), dfo["p_d"].to_numpy()]
    qa = bh(allp)
    df["q_d"] = qa[:len(df)]; dfo["q_d"] = qa[len(df):]
    for d_ in (df, dfo):
        d_["A"] = (d_.q_d <= 0.05) & (d_.liq_d > 0) & (d_.t_exc_d >= 2) & (d_.exc_d > 0) & (d_.liq_v > 0) & (d_.t_v >= 1.65) & (d_.exc_v > 0)
        d_["B"] = (d_.liq_d > 0) & (d_.t_exc_d >= 3) & (d_.exc_d > 0) & (d_.liq_v > 0) & (d_.t_v >= 1.65) & (d_.exc_v > 0) & (d_.n_d >= 40) & (d_.n_v >= 25)
    full = pd.concat([df, dfo], ignore_index=True)
    full.insert(0, "sym", cfg["name"])
    full.to_csv(os.path.join(a.out, f"{a.sym}_struct_completo.csv"), index=False, encoding="utf-8")
    nh = len(full)
    print(f"{cfg['name']}: hipoteses {nh}; custo base {cost}; dias utilizaveis desc/val {int((D.ok & (D.split == 0)).sum())}/{int((D.ok & (D.split == 1)).sum())}")
    print(f"  FAIXA A (FDR + validacao): {int(full.A.sum())} | FAIXA B (exploratoria): {int(full.B.sum())}")
    # placebo: permuta o sinal entre dias utilizaveis
    rng = np.random.default_rng(2026)
    okidx = np.nonzero(D.ok)[0]
    plA, plB = [], []
    for it in range(a.placebo):
        perm = rng.permutation(okidx)
        rules_p = []
        for r in rules:
            s = r["sig"].copy(); s[okidx] = r["sig"][perm]
            t0 = r["t0"]
            if np.ndim(t0) > 0: t0 = t0.copy(); t0[okidx] = r["t0"][perm]
            rules_p.append(dict(r, sig=s, t0=t0))
        dfp, _ = evaluate_rules(D, rules_p, cost)
        # ORB permutado
        orb_p = []
        for r in orb:
            s = r["sig"].copy(); s[okidx] = r["sig"][perm]
            t0 = r["t0"].copy(); t0[okidx] = r["t0"][perm]
            pr = r["_price"].copy(); pr[okidx] = r["_price"][perm]
            vv = r["_valid"].copy(); vv[okidx] = r["_valid"][perm]
            orb_p.append(dict(r, sig=s, t0=t0, _price=pr, _valid=vv))
        dfop = eval_orb(D, orb_p, cost)
        pp = np.r_[dfp["p_d"].to_numpy(), dfop["p_d"].to_numpy()]
        qp = bh(pp)
        for d_, qq in ((dfp, qp[:len(dfp)]), (dfop, qp[len(dfp):])):
            d_["q_d"] = qq
            d_["A"] = (d_.q_d <= 0.05) & (d_.liq_d > 0) & (d_.t_exc_d >= 2) & (d_.exc_d > 0) & (d_.liq_v > 0) & (d_.t_v >= 1.65) & (d_.exc_v > 0)
            d_["B"] = (d_.liq_d > 0) & (d_.t_exc_d >= 3) & (d_.exc_d > 0) & (d_.liq_v > 0) & (d_.t_v >= 1.65) & (d_.exc_v > 0) & (d_.n_d >= 40) & (d_.n_v >= 25)
        plA.append(int(dfp.A.sum() + dfop.A.sum())); plB.append(int(dfp.B.sum() + dfop.B.sum()))
    print(f"  placebo ({a.placebo}x): FAIXA A media {np.mean(plA):.2f} max {np.max(plA)} | FAIXA B media {np.mean(plB):.2f} max {np.max(plB)}")
    cand = full[full.A | full.B].sort_values("t_exc_d", ascending=False)
    cand.to_csv(os.path.join(a.out, f"{a.sym}_struct_candidatos.csv"), index=False, encoding="utf-8")
    pd.set_option("display.width", 250); pd.set_option("display.max_columns", 40)
    cols = ["familia", "regra", "direcao", "entrada", "horizonte", "n_d", "liq_d", "t_exc_d", "n_v", "liq_v", "t_v", "pct_fav_d", "pct_fav_v", "q_d", "A", "B"]
    if len(cand):
        print(cand[cols].head(25).round(3).to_string(index=False))
    else:
        print("  nenhuma hipotese passou na FAIXA A nem na B")
    # melhores por descoberta e o que aconteceu na validacao (para a leitura honesta)
    top = full.sort_values("t_exc_d", ascending=False).head(12)
    print("  12 maiores t_excesso na DESCOBERTA e o resultado na validacao:")
    print(top[cols].round(3).to_string(index=False))
    # replicacao geral
    c = full[["exc_d", "exc_v"]].corr().iloc[0, 1]
    print(f"  corr(excesso descoberta, excesso validacao) entre as {nh} hipoteses: {c:+.3f}")


if __name__ == "__main__":
    main()
