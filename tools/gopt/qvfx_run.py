"""QuatroVelas_FX no ouro com prazo curto (usuario: ate 23:30): varredura nas janelas 0 e 1 e finalistas em paralelo
(otimizacao do tester nas janelas 3 = 30 dias e 4 = 01/09-17/10) em vez do teste individual um por um."""
import os, sys, csv, time
import sweep, lab

sweep.PERS = [0, 1]


def fast_single(tag, f, nf, per, frm, to, pre, tf=None):
    out = os.path.join(lab.H, tag, f'fin_{pre}.csv')
    lab.run(tag, f, [per], max(5, (END - time.time()) / 60), out)
    N = open(nf).read().split('\n'); res = []
    for r in csv.DictReader(open(out), delimiter=';'):
        i = int(r['case']) - 1
        net = float(r['profit']) - max(0.0, float(r['eot']))
        res.append(f"{N[i]:12s} lucro {net:+8.0f} ops {r['outs']:>5s} pf {float(r['pf']):.2f} pior dia {float(r['worstday']):+6.0f} "
                   f"dias neg {r['negdays']}/{r['days']} pior em aberto {float(r['minfloat']):+.0f} aberto no fim {float(r['eot']):+.0f}")
    open(os.path.join(lab.H, tag, 'single', pre + '_resumo.txt'), 'a').write('\n'.join(res) + '\n')


END = time.mktime(time.strptime('2026-11-28 23:28', '%Y-%m-%d %H:%M'))
os.makedirs(os.path.join(lab.H, 'qvfx', 'single'), exist_ok=True)
lab.single = fast_single
sweep.lab.single = fast_single
sweep.main('qvfx', float(sys.argv[1]), [])
