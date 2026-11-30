"""Fila WDO (28/11 noite -> 29/11 09:30): QuantumFlux, MicroMomentum B3 v1.30 (normal/escada/REC) e QuatroVelas HFT B3 no WDO$N_Q
(ticks reais ate 23/11), copia isolada C:\\Clear_GOPT. Espera o QuatroVelas_FX (ouro) terminar. Uma busca por vez (memoria).
Antes de cada EA: sanidade (mesma config 2x = identico). Log: tools/gopt/r3.log"""
import os, sys, time, subprocess, traceback
H = os.path.dirname(os.path.abspath(__file__))
os.environ.update({'LAB_TERM': 'clq', 'LAB_SYM': 'WDO$N_Q', 'GOPT_DELAY': '100', 'LAB_COST': '1.0'})
for k in ('LAB_FX', 'GOPT_ENV', 'LAB_DEPOSIT'): os.environ.pop(k, None)
import sweep

LOG = os.path.join(H, 'r3.log')
END = time.mktime(time.strptime('2026-11-29 09:30', '%Y-%m-%d %H:%M'))
P = os.path.expandvars(r'%APPDATA%\MetaQuotes\Terminal\698B86206820B42976F30D28CAC50412\MQL5\Presets') + '\\'
S = os.path.join(H, 'wdo_seeds') + '\\'
JOBS = [   # tag, gtag (sanidade), minutos, presets
    ('qfw', 'qfw', 150, [S + 'WDOx40_PADRAO_QFLUX.set', S + 'WDOx40_QFLUX_WIN_M1_R3_GOPT1_R3d.set', S + 'WDOx40_QFLUX_WIN_M1_R3_GOPT2_R3a.set', S + 'WDOx40_QFLUX_WIN_M1_R3_GOPT3_R3b.set']),
    ('mm13wn', 'mm13w', 80, [S + 'WDOd25_MM130_WIN_NORMAL_R3_GOPT1_F1.set']),
    ('mm13wa', 'mm13w', 100, [S + 'WDOd25_MM130_WIN_ESCADA_R3_GOPT1_F2.set', S + 'WDOd25_MM130_WIN_NORMAL_R3_GOPT1_F1.set']),
    ('mm13wr', 'mm13w', 120, [S + 'WDOd25_MM130_WIN_REC_R3_GOPT1_F2.set', S + 'WDOd25_MM130_WIN_ESCADA_R3_GOPT1_F2.set']),
    ('qvhw', 'qvhw', 80, [P + 'QVHB3_WIN_M1_GOPT1_repique_trail150_40_semstop.set', P + 'QVHB3_WIN_M1_GOPT2_repique_alvoR40_perdadia500_semstop.set']),
]


def log(m): open(LOG, 'a', encoding='utf-8').write(time.strftime('%d/%m %H:%M:%S ') + m + '\n')


if __name__ == '__main__':
    while False and 'FIM varredura' not in ''.join(l for l in open(LOG, encoding='utf-8') if '[qvfx]' in l) and time.time() < END - 9 * 3600:
        time.sleep(30)
    log('--- FILA WDO: inicio (QuantumFlux, MM v1.30 x3, QuatroVelas HFT) no WDO$N_Q ---')
    sane = set()
    for i, (tag, gt, mins, sets) in enumerate(JOBS):
        left = (END - time.time()) / 60
        rest = sum(m for _, _, m, _ in JOBS[i + 1:])
        if left < 35: log(f'[{tag}] PRAZO: nao iniciado'); continue
        m = mins if left - 20 * (len(JOBS) - i) >= mins + rest else max(25, (left - 20 * (len(JOBS) - i)) * mins / max(1, mins + rest))
        if gt not in sane:
            r = subprocess.run([sys.executable, 'sanity.py', gt, '-', '0', '40'], cwd=H, capture_output=True, text=True)
            ok = 'IDENTICO' in r.stdout
            last = [l for l in r.stdout.strip().split('\n') if l.startswith('{')][-1:] or [r.stdout[-300:] + r.stderr[-300:]]
            log(f'[{gt}] SANIDADE WDO: {"IDENTICO" if ok else "FALHOU"} {last[0][:300]}')
            if not ok: continue
            sane.add(gt)
        try: sweep.main(tag, m, sets)
        except Exception: log(f'[{tag}] ERRO\n' + traceback.format_exc())
    log('FILA WDO TERMINADA')
