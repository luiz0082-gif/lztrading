"""Fila da varredura sistematica (sweep.py) na copia isolada C:\\Clear_GOPT. Prazo: sabado 28/11 21:30 (usuario: ate 23:00).
Log: tools/gopt/r3.log"""
import os, sys, time, traceback, contextlib, io
os.environ.setdefault('GOPT_DELAY', '100')
import sweep

P = os.path.expandvars(r'%APPDATA%\MetaQuotes\Terminal\698B86206820B42976F30D28CAC50412\MQL5\Presets') + '\\'
END = time.mktime(time.strptime('2026-11-28 21:30', '%Y-%m-%d %H:%M'))
JOBS = [   # tag, minutos de varredura, presets de partida, env
    ('qvx', 180, ['QuantumVortex_B3_Pro_v103_eff025.set', 'QuantumVortex_B3_Pro_v103_eff022.set'], {}),
    ('vb3', 240, ['VectraB3_v102_WIN_TESTE_USUARIO_ONWIN.set', 'VectraB3_v102_WIN_TESTE_USUARIO_ONWIN2.set', 'VectraB3_v102_WIN_SET_USUARIO.set',
                  'VectraB3_v100_WIN_ESCADA_LUCRO.set', 'VectraB3_v100_WIN_IGUAL_MM.set'], {}),
    ('pam1s', 180, ['PA_WIN_M1_GOPT1_c1542_7.set', 'PA_WIN_M1_GOPT2_c1542_13.set', 'PA_WIN_M1_GOPT3_c1542.set'], {'SWEEP_MINOPD': '20'}),
    ('pam5b', 80, ['PA_WIN_M5_GOPT1_c1498_3.set', 'PA_WIN_M5_GOPT2_c1498_8.set'], {}),
    ('phb5', 80, ['PHBOT_WIN_M1_GOPT1_c1564_24.set'], {}),
    # 28/11: MicroTrend saiu; MicroMomentum B3 v1.30 em 3 modos (usuario: "explorar ate o talo")
    ('mm130n', 100, ['MicroMomentum_B3_v112_WIN_GOPT1_TP20_trail_semstop.set', 'MicroMomentum_B3_v112_WIN_TP_PURO.set', 'MicroMomentum_B3_v112_WIN_SABADO.set', 'MicroMomentum_B3_v112_WIN_SABADO 2.set', 'micromomentum_b3_v112_win_sabado 1.set', 'MicroMomentum_B3_v120_WIN_SABADO.set', 'MicroMomentum_B3_v114_WIN_SABADO_ESTAGNACAO.set', 'MicroMomentum_B3_v121_WIN_SABADO_ESTAGNACAO.set', 'MicroMomentum_B3_v122_WIN_SABADO_SLJANELA.set'], {}),
    ('mm130a', 120, ['MicroMomentum_B3_v120_WIN_ESCADA.set', 'MicroMomentum_B3_v120_WIN_GOPT1_TP20_trail_semstop.set', 'MicroMomentum_B3_v112_WIN_GOPT1_TP20_trail_semstop.set', 'MicroMomentum_B3_v112_WIN_SABADO.set', 'MicroMomentum_B3_v112_WIN_SABADO 2.set', 'micromomentum_b3_v112_win_sabado 1.set', 'MicroMomentum_B3_v120_WIN_SABADO.set', 'MicroMomentum_B3_v114_WIN_SABADO_ESTAGNACAO.set', 'MicroMomentum_B3_v121_WIN_SABADO_ESTAGNACAO.set', 'MicroMomentum_B3_v122_WIN_SABADO_SLJANELA.set'], {}),
    ('mm130r', 150, ['MicroMomentum_B3_v120_WIN_ESCADA.set', 'MicroMomentum_B3_v112_WIN_GOPT1_TP20_trail_semstop.set', 'MicroMomentum_B3_v112_WIN_SABADO.set', 'MicroMomentum_B3_v112_WIN_SABADO 2.set', 'micromomentum_b3_v112_win_sabado 1.set', 'MicroMomentum_B3_v120_WIN_SABADO.set', 'MicroMomentum_B3_v114_WIN_SABADO_ESTAGNACAO.set', 'MicroMomentum_B3_v121_WIN_SABADO_ESTAGNACAO.set', 'MicroMomentum_B3_v122_WIN_SABADO_SLJANELA.set'], {}),
]

if __name__ == '__main__':
    only = sys.argv[1:]
    for i, (tag, mins, sets, env) in enumerate(JOBS):
        if only and tag not in only: continue
        rest = sum(m for t, m, _, _ in JOBS[i + 1:] if not only or t in only)
        avail = (END - time.time()) / 60 - 25 * (len(JOBS) - i)
        m = max(30, min(mins, avail - rest * 0.5)) if avail < mins + rest else mins
        if (END - time.time()) / 60 < 40:
            open(sweep.os.path.join(sweep.H, 'r3.log'), 'a', encoding='utf-8').write(time.strftime('%d/%m %H:%M:%S ') + f'[{tag}] PRAZO: nao iniciado\n'); continue
        if tag.startswith('mm130') and not os.path.exists(os.path.join(sweep.H, 'mm130', 'sanity_ok')):
            import subprocess   # checklist: mesma config 2x tem que dar identico antes da varredura
            r = subprocess.run([sys.executable, 'sanity.py', 'mm130', '-', '0', '40'], cwd=sweep.H, capture_output=True, text=True)
            ok = 'IDENTICO' in r.stdout
            open(os.path.join(sweep.H, 'r3.log'), 'a', encoding='utf-8').write(time.strftime('%d/%m %H:%M:%S ') + f'[mm130] SANIDADE: {"IDENTICO" if ok else "FALHOU"} ' + r.stdout.strip().split(chr(10))[-2][:300] + chr(10))
            if not ok: continue
            os.makedirs(os.path.join(sweep.H, 'mm130'), exist_ok=True); open(os.path.join(sweep.H, 'mm130', 'sanity_ok'), 'w').write('ok')
        old = {k: os.environ.get(k) for k in env}; os.environ.update(env)
        try: sweep.main(tag, m, [P + s for s in sets])
        except Exception:
            open(os.path.join(sweep.H, 'r3.log'), 'a', encoding='utf-8').write(f'[{tag}] ERRO\n' + traceback.format_exc())
        for k, v in old.items():
            if v is None: os.environ.pop(k, None)
            else: os.environ[k] = v
    open(os.path.join(sweep.H, 'r3.log'), 'a', encoding='utf-8').write(time.strftime('%d/%m %H:%M:%S ') + 'FILA TERMINADA\n')
