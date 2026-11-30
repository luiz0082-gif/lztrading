"""Rodada 3 (28/11/2026): fila de buscas na copia isolada C:\\Clear_GOPT (WINZ26_R, ticks reais, atraso 100 ms, custo R$0,50/contrato).
Cada busca: sorteio -> janela J0 (16-26/11) -> J1 (03-14/11) + J2 (20-31/10) -> vizinhas -> finalistas em 30 dias (27/10-26/11) e fora (14-24/10),
com relatorio HTML de cada finalista em tools/gopt/<tag>/single/. Log: tools/gopt/r3.log
  python run_r3.py [tags...]"""
import os, sys, time, traceback, io, contextlib
os.environ.setdefault('GOPT_DELAY', '100')
import lab

H = os.path.dirname(os.path.abspath(__file__))
LOG = os.path.join(H, 'r3.log')
DEADLINE = time.mktime(time.strptime('2026-11-28 21:30', '%Y-%m-%d %H:%M'))   # nao comeca job novo depois disso (usuario: ate 23:00)

JOBS = {   # tag: (n sorteados, timeout J0 min, env extra)
    'qvx': (1500, 240, {}),
    'vb3': (1200, 300, {}),
    'pam1s': (1500, 240, {'LAB_MINOPD': '20'}),
    'pam5b': (1200, 240, {}),
    'phb5': (1500, 240, {}),
    'phb15': (1000, 240, {}),
    'mtw': (1500, 240, {}),
}


class Tee(io.TextIOBase):
    def __init__(self, *s): self.s = s
    def write(self, x):
        for s in self.s: s.write(x); s.flush()
        return len(x)


def log(msg):
    with open(LOG, 'a', encoding='utf-8') as f: f.write(time.strftime('%d/%m %H:%M:%S ') + msg + '\n')


if __name__ == '__main__':
    tags = sys.argv[1:] or list(JOBS)
    for t in tags:
        if time.time() > DEADLINE: log(f'PRAZO: {t} nao iniciado'); continue
        n, tmo, env = JOBS[t]; old = {k: os.environ.get(k) for k in env}; os.environ.update(env)
        log(f'=== INICIO {t}: {n} combinacoes, J0 ate {tmo} min')
        t0 = time.time()
        with open(LOG, 'a', encoding='utf-8') as f, contextlib.redirect_stdout(Tee(sys.__stdout__, f)):
            try: lab.full(t, n, 2811 + len(t), tmo)
            except Exception: traceback.print_exc(file=f)
        log(f'=== FIM {t} em {(time.time() - t0) / 60:.0f} min')
        for k, v in old.items():
            if v is None: os.environ.pop(k, None)
            else: os.environ[k] = v
    log('FILA TERMINADA')
