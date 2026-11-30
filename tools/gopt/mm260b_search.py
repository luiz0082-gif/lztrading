r"""MicroMomentum v2.60 no XAUUSD (IC) - busca 2 (28/11), foco na posicao presa. Prazo: sabado 28/11 ~21:30.
Usa a copia de teste JA CORRIGIDA (MicroMomentum_v260_GOPT.ex5 com relogio do tick, GX_Ms) em C:\IC_QFX_Tester. NAO recompilar via gopt.py.
Checklist (tools/gopt/CHECKLIST_PRE_TESTE.md): sanidade feita em 27/11 (mesma config 2x = identico).
Reaproveita mm260_search (espaco, ranking por 0,01, fitness com queda/float). Mudancas:
 - pontos de partida: presets IC + 5 presets de teste (meta/posicoes) + 10 finalistas da busca 1 (rodaram com o relogio errado);
 - mais peso nas saidas anti-preso (escape, tempo maximo) e nos filtros de entrada (contra-tendencia, empilhamento, teto de impulso);
 - aprovacao exige as 5 janelas: 0=16-27/11 1=02-13/11 2=19-31/10 3=01/09-17/10 4=agosto.
Resultados em tools/gopt/mm260b/ (json + log)."""
import os, sys, json, random, time, threading, datetime as dt
import mm260_search as M

OUT2 = os.path.join(M.H, 'mm260b'); os.makedirs(OUT2, exist_ok=True)
M.RUNS = 100   # arquivos run/res da busca 2 comecam em 101 (nao sobrescreve a busca 1)
END = dt.datetime(2026, 11, 28, 21, 30)
T, F = M.T, M.F

# foco anti-preso: valores extra (duplicados = mais chance no sorteio)
M.SP.update({
    'InpEscapeSec': [0, 4, 8, 20, 60, 120, 300, 8, 20], 'InpCTEscapeSec': [0, 2, 4, 8, 20], 'InpEscapeArmMoney': [0.1, 0.3, 1, 3, 10],
    'InpEscapeMinMoney': [0, 0.1, 0.5], 'InpMaxHoldSec': [0, 60, 300, 1800, 7200],
    'InpStackGateMoney': [0, 0.5, 1, 5, 20], 'InpStackMinGapMs': [0, 1000, 5000, 30000, 120000],
    'InpCTImpulseMult': [1, 1.5, 2, 3, 5], 'InpMaxImpulsePts': [0, 100, 200, 400, 800], 'InpMaxOpenPositions': [1, 2, 3, 4, 6],
})


def seeds2():
    out = list(M.BASES)
    pdir = M.PDIR
    for i, nm in enumerate(['1_meta30_pos6', '2_meta20_pos6', '3_meta20_pos3', '4_meta15_pos6', '5_meta15_pos3']):
        p = os.path.join(pdir, f'MicroMomentum_v260_IC_teste_{nm}.set')
        if not os.path.exists(p): continue
        c = dict(M.CODE)
        for l in open(p, encoding='utf-16').read().replace(chr(13), '').split(chr(10)):
            if '=' in l and not l.startswith(';'):
                k, v = l.split('=', 1)
                if k in c: c[k] = v.split('||')[0]
        out.append(M.fix(c))
    try:
        fin = json.load(open(os.path.join(M.OUT, 'final.json')))['fin']
        out += [M.fix(dict(x['c'])) for x in fin]
    except Exception as e: M.log('sem finalistas da busca 1:', e)
    return out


def left(t): return (t - dt.datetime.now()).total_seconds() / 60
def at(h, m, d=28): return dt.datetime(2026, 11, d, h, m)
def save(n, o): json.dump(o, open(os.path.join(OUT2, n), 'w'))


def main():
    random.seed(2811); threading.Thread(target=M.low_priority, daemon=True).start()
    BASES = seeds2(); M.BASES[:] = BASES
    M.log(f'busca 2: {len(BASES)} pontos de partida (presets IC, 5 presets de teste, finalistas da busca 1)')
    seen = {}; total = 0; gen = 0; size = 120; rate = None
    A_END = at(11, 0)
    while left(A_END) > 3:   # ---- fase A: janela 0 ----
        elite = sorted(seen.values(), key=lambda x: -x['sc'])[:40]
        batch, keys = [], set(seen)
        if gen == 0:
            for b in BASES:
                if M.key(b) not in keys: batch.append(dict(b)); keys.add(M.key(b))
        while len(batch) < size:
            u = random.random()
            if len(elite) < 10 or u < (0.5 if gen < 3 else 0.25): c = M.rand() if random.random() < 0.5 else M.mut(random.choice(BASES), 0.15)
            elif u < 0.6: c = M.mut(M.cross(*random.sample([e['c'] for e in elite], 2)), 0.05)
            else: c = M.mut(random.choice(elite[:15])['c'], random.choice([0.03, 0.08, 0.15]))
            if M.key(c) not in keys: keys.add(M.key(c)); batch.append(c)
        t0 = time.time(); res = M.evaluate(batch, [0], min(left(A_END), 60)); el = (time.time() - t0) / 60
        for i, d in res.items():
            if 0 in d: seen[M.key(batch[i])] = dict(c=batch[i], d=d, sc=M.fitness(d, [0]))
        total += len(res); gen += 1
        rate = len(res) / max(0.1, el); size = int(max(60, min(1500, rate * min(45.0, max(5.0, left(A_END) - 1)) * 0.92)))
        best = max(seen.values(), key=lambda x: x['sc'])
        M.log(f'A ger {gen}: {len(res)}/{len(batch)} em {el:.1f} min | total {total} | positivos {sum(M.net(x["d"][0]) > 0 for x in seen.values())} '
              f'| melhor lote {best["c"]["InpLotSize"]} {M.fmt(best["d"], [0])}')
        save('faseA.json', sorted(seen.values(), key=lambda x: -x['sc'])[:500])
    # ---- fase B: top distintas em J1, J2 ----
    top = sorted(seen.values(), key=lambda x: -x['sc']); sel, sig = [], set()
    for x in top:
        k = (round(M.net(x['d'][0]), 1), x['d'][0]['outs'])
        if k not in sig: sig.add(k); sel.append(x)
    sel = sel[:400]
    res = M.evaluate([x['c'] for x in sel], [1, 2], max(30, left(at(14, 0)))); three = []
    for i, d in res.items():
        if 1 in d and 2 in d:
            dd = {**sel[i]['d'], **d}; three.append(dict(c=sel[i]['c'], d=dd, sc=M.fitness(dd, [0, 1, 2])))
    total += sum(len(v) for v in res.values()); three.sort(key=lambda x: -x['sc']); save('faseB.json', three)
    M.log(f'fase B: {len(three)} em 3 janelas; positivas nas 3: {sum(all(M.net(x["d"][p]) > 0 for p in (0, 1, 2)) for x in three)}')
    for x in three[:5]: M.log('  B lote', x['c']['InpLotSize'], M.fmt(x['d'], [0, 1, 2]))
    # ---- fase C: as melhores 120 nas janelas longas 3 e 4 (o que derrubou a busca 1) ----
    cand = three[:120]
    r = M.evaluate([x['c'] for x in cand], [3, 4], max(30, left(at(17, 0))))
    five = []
    for i, d in r.items():
        if 3 in d and 4 in d:
            dd = {**cand[i]['d'], **d}; five.append(dict(c=cand[i]['c'], d=dd, sc=M.fitness(dd, [0, 1, 2, 3, 4])))
    five.sort(key=lambda x: -x['sc']); save('faseC.json', five)
    M.log(f'fase C: {len(five)} nas 5 janelas; positivas nas 5: {sum(all(M.net(x["d"][p]) > 0 for p in range(5)) for x in five)}')
    for x in five[:8]: M.log('  C lote', x['c']['InpLotSize'], M.fmt(x['d'], [0, 1, 2, 3, 4]))
    # ---- fase D: vizinhas das 6 melhores nas 5 janelas, ate o prazo ----
    rnd = 0
    while five and left(END) > 25:
        rnd += 1; keys = {M.key(x['c']) for x in five}; neigh = []
        want = int(max(30, min(300, (rate or 15) * min(90, left(END) - 15) / 5.5)))
        while len(neigh) < want:
            a = random.choice(five[:6])['c']
            c = M.mut(a, random.choice([0.03, 0.06])) if random.random() < 0.75 else M.mut(M.cross(a, random.choice(five[:6])['c']), 0.02)
            if M.key(c) not in keys: keys.add(M.key(c)); neigh.append(c)
        r = M.evaluate(neigh, [0, 1, 2, 3, 4], max(10, left(END) - 10)); total += sum(len(v) for v in r.values())
        for i, d in r.items():
            if all(p in d for p in range(5)): five.append(dict(c=neigh[i], d=d, sc=M.fitness(d, [0, 1, 2, 3, 4])))
        five.sort(key=lambda x: -x['sc']); save('faseD.json', five[:300])
        M.log(f'D rodada {rnd}: positivas nas 5: {sum(all(M.net(x["d"][p]) > 0 for p in range(5)) for x in five)} de {len(five)}')
        for x in five[:5]: M.log('  D lote', x['c']['InpLotSize'], M.fmt(x['d'], [0, 1, 2, 3, 4]))
    M.log('FIM busca 2 | passagens:', total)


if __name__ == '__main__':
    try: main()
    finally: M.kill_mine()
