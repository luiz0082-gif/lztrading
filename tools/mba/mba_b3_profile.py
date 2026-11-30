#!/usr/bin/env python3
"""MBA_B3 - perfil intradia (atividade, volatilidade, volume, spread) e TABELA DE ALCANCE por janela de entrada, horizonte e distancia em pontos.

  python tools/mba/mba_b3_profile.py --cache <cache> --sym WINSN --out docs/relatorios/mba/b3/profile

1) Perfil por janela de 30 min: amplitude media da barra M1 (pts), |retorno 1 min| medio, volume real mediano por minuto (e % do volume do dia),
   spread medido (contrato liquido), estabilidade descoberta x validacao (correlacao do perfil entre os dois periodos).
2) ALCANCE (so trajetoria do preco, sem custo, sem resultado financeiro): para entrada em qualquer minuto da janela (media dos minutos),
   % de dias em que o preco, a partir da abertura do minuto, TOCOU +k (COMPRA) / -k (VENDA) / qualquer um dos dois, dentro de h minutos,
   h em {5,15,30,60,120}. O horizonte tem que caber antes das 17:55 (senao a observacao e censurada e NAO conta).
   Taxa-base = media sobre todas as janelas. Intervalo de confianca de Wilson por dia (n = dias x minutos nao e independente: usa-se n = dias).
"""
import argparse, os, sys
import numpy as np, pandas as pd
sys.path.insert(0, os.path.dirname(__file__))
from mba_b3_slots import CFG, hhmm, wilson
import warnings
warnings.filterwarnings("ignore")
sys.stdout.reconfigure(encoding="utf-8")
EXIT = 534


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cache", required=True); ap.add_argument("--sym", required=True); ap.add_argument("--out", required=True)
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    z = np.load(os.path.join(a.cache, f"mat_{a.sym}.npz"))
    O, H, L, C, V = z["O"], z["H"], z["L"], z["C"], z["V"]
    ok, split, miss = z["ok"], z["split"], z["miss"]
    cfg = CFG[a.sym]
    ks = cfg["ks"]
    nd = O.shape[0]
    W = 30
    # ---- 1) perfil
    rng1 = np.where(ok[:, None], H - L, np.nan)
    r1 = np.where(ok[:, None], np.abs(np.diff(C, axis=1, prepend=np.nan)), np.nan)
    vol = np.where(ok[:, None], V, np.nan)
    vtot = np.nansum(vol[:, :EXIT + 1], axis=1, keepdims=True)
    rows = []
    prof = {}
    for w0 in range(0, 570, W):
        sl = slice(w0, min(570, w0 + W))
        rec = dict(sym=cfg["name"], janela=f"{hhmm(w0)}-{hhmm(min(569, w0 + W - 1))}")
        for nm, mk in (("todos", ok), ("d", ok & (split == 0)), ("v", ok & (split == 1))):
            rec[f"amplitude_M1_{nm}"] = float(np.nanmean(rng1[mk][:, sl]))
            rec[f"abs_ret1_{nm}"] = float(np.nanmean(r1[mk][:, sl]))
            rec[f"volume_min_mediana_{nm}"] = float(np.nanmedian(vol[mk][:, sl]))
        rec["pct_volume_do_dia"] = float(np.nanmean(np.nansum(vol[ok][:, sl], axis=1) / vtot[ok][:, 0]) * 100) if w0 <= EXIT else np.nan
        rec["pct_minutos_sem_negocio"] = float(np.nanmean(miss[ok][:, sl]) * 100)
        rec["spread_medido"] = float(np.nanmean(z["spread_prof"][sl]))
        rows.append(rec)
        prof[w0] = (rec["amplitude_M1_d"], rec["amplitude_M1_v"])
    P = pd.DataFrame(rows)
    c = np.corrcoef(P["amplitude_M1_d"].iloc[:18], P["amplitude_M1_v"].iloc[:18])[0, 1]
    P.to_csv(os.path.join(a.out, f"{a.sym}_perfil_30min.csv"), index=False, encoding="utf-8")
    print(f"{cfg['name']}: perfil de amplitude (janelas 09:00-18:00) correlacao descoberta x validacao = {c:.3f}")
    pd.set_option("display.width", 220)
    print(P[["janela", "amplitude_M1_todos", "abs_ret1_todos", "volume_min_mediana_todos", "pct_volume_do_dia", "pct_minutos_sem_negocio", "spread_medido"]].round(2).to_string(index=False))
    # ---- 2) alcance
    HZs = [5, 15, 30, 60, 120]
    out = []
    for h in HZs:
        for w0 in range(0, 510, W):
            slots = [s for s in range(w0, min(w0 + W, 511)) if s + h - 1 <= EXIT]
            if not slots: continue
            for per, mk in (("todos", ok), ("descoberta", ok & (split == 0)), ("validacao", ok & (split == 1))):
                # por dia: fracao dos minutos da janela em que tocou (media) => taxa por dia; n = dias
                up_hit = {k: [] for k in ks}; dn_hit = {k: [] for k in ks}; ei_hit = {k: [] for k in ks}
                U = []; D_ = []
                for s in slots:
                    o = O[:, s]
                    u = np.nanmax(H[:, s:s + h], axis=1) - o
                    d_ = o - np.nanmin(L[:, s:s + h], axis=1)
                    U.append(u); D_.append(d_)
                U = np.array(U); D_ = np.array(D_)                     # [slots, dias]
                for k in ks:
                    pu = np.nanmean(U >= k, axis=0); pd_ = np.nanmean(D_ >= k, axis=0); pe = np.nanmean((U >= k) | (D_ >= k), axis=0)
                    m = mk & np.isfinite(pu)
                    n = int(m.sum())
                    if n < 30: continue
                    out.append(dict(sym=cfg["name"], horizonte_min=h, janela_entrada=f"{hhmm(w0)}-{hhmm(slots[-1])}", periodo=per, alvo=k, dias=n,
                                    pct_compra=100 * np.nanmean(pu[m]), pct_venda=100 * np.nanmean(pd_[m]), pct_qualquer=100 * np.nanmean(pe[m]),
                                    pct_compra_min95=100 * wilson(np.nanmean(pu[m]) * n, n)[0], pct_compra_max95=100 * wilson(np.nanmean(pu[m]) * n, n)[1],
                                    mediana_amp_alta=float(np.nanmedian(np.nanmean(U, axis=0)[m])), mediana_amp_baixa=float(np.nanmedian(np.nanmean(D_, axis=0)[m]))))
    R = pd.DataFrame(out)
    R.to_csv(os.path.join(a.out, f"{a.sym}_alcance_janelas.csv"), index=False, encoding="utf-8")
    print("alcance:", len(R), "linhas")
    # leitura rapida: alvo mediano da grade, h=30 e h=60, todos os periodos
    k_mid = ks[3]
    for h in (30, 60):
        t = R[(R.horizonte_min == h) & (R.alvo == k_mid) & (R.periodo == "todos")][["janela_entrada", "dias", "pct_compra", "pct_venda", "pct_qualquer"]]
        print(f"\nalcance de {k_mid} pts em {h} min (todos os dias):")
        print(t.round(1).to_string(index=False))


if __name__ == "__main__":
    main()
