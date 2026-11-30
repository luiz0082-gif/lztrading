r"""MicroMomentum v2.60 ouro (IC) - varredura SISTEMATICA (28/11), mesmo metodo do sweep.py:
um valor de cada configuracao por vez -> combinacoes das melhorias -> repete -> grade completa das mais sensiveis
-> sorteio dirigido (todos os valores, peso pelo resultado). Prazo sabado 28/11 21:30.
Copia corrigida C:\IC_QFX_Tester\...\MicroMomentum_v260_GOPT.ex5 (relogio do tick). Ranking por 0,01 (mm260_search.fitness: lucro medio,
pior janela, queda/float). Janelas 0=16-27/11 1=02-13/11 2=19-31/10 4=agosto (o que quebrou a busca 1); finalistas tambem em 3=01/09-17/10.
Log: tools/gopt/mm260b/varredura.log; resultados json em tools/gopt/mm260b/."""
import os, json, time, random, itertools, threading, datetime as dt
import mm260_search as M
import mm260b_search as B

OUT = B.OUT2; END = dt.datetime(2026, 11, 28, 22, 55)   # usuario: ate 23:00; roda depois da fila da Clear (memoria)
PERS = [0, 1, 2, 3, 4]   # 28/11 06:40: a janela 3 ja rodava junto (XPer 0..4); agora conta na nota
M.RUNS = 200
SP = {k: v for k, v in M.SP.items() if k != 'InpLotSize'}   # ranking ja e por 0,01: lote so escala o risco
for k in SP: SP[k] = list(dict.fromkeys(str(x) for x in SP[k]))
DB = {}
LOG = os.path.join(OUT, 'varredura.log')


def log(m):
    l = dt.datetime.now().strftime('%d/%m %H:%M:%S ') + m; print(l, flush=True); open(LOG, 'a', encoding='utf-8').write(l + '\n')


def left(): return (END - dt.datetime.now()).total_seconds() / 60


def ev(cases, what, pers=PERS):
    new = [c for c in cases if M.key(c) not in DB or not all(p in DB[M.key(c)][1] for p in pers)]
    new = list({M.key(c): c for c in new}.values())
    if new:
        t0 = time.time(); r = M.evaluate(new, pers, max(20, min(left() + 10, 120)))   # teto 2 h (um agente sozinho com a fila travava)
        for i, c in enumerate(new):
            d = dict(DB.get(M.key(c), (None, {}))[1]); d.update(r.get(i, {}))
            ok = all(p in d for p in PERS)
            DB[M.key(c)] = (M.fitness(d, PERS) if ok else -1e9, d, c)
        json.dump([(v[0], v[2], v[1]) for v in sorted(DB.values(), key=lambda x: -x[0])[:400]], open(os.path.join(OUT, 'varredura.json'), 'w'))
        log(f'{what}: {len(new)} casos em {(time.time() - t0) / 60:.1f} min | total {len(DB)}')
    return [DB[M.key(c)] for c in cases]


def setv(c, k, v): c = dict(c); c[k] = str(v); return M.fix(c)


def fmt(d, pers=PERS): return M.fmt(d, [p for p in pers if p in d])


def main():
    threading.Thread(target=M.low_priority, daemon=True).start()
    seeds = B.seeds2()
    for s in seeds: s['InpLotSize'] = '0.01'
    jf = os.path.join(OUT, 'varredura.json')
    if os.path.exists(jf):   # retomada: o que ja foi testado nao roda de novo
        for sc, c, d in json.load(open(jf)):
            d = {int(k): v for k, v in d.items()}
            DB[M.key(c)] = (M.fitness(d, PERS) if all(p in d for p in PERS) else -1e9, d, c)
        best = max(DB.values(), key=lambda x: x[0]); seeds = [best[2]] + seeds
        log(f'RETOMADA: {len(DB)} configuracoes ja testadas carregadas; melhor nas 5 janelas: {fmt(best[1])}')
    log(f'INICIO varredura MM ouro: {len(SP)} configuracoes, {sum(len(v) for v in SP.values())} valores, {len(seeds)} pontos de partida')
    res = ev(seeds, 'pontos de partida')
    bi = max(range(len(seeds)), key=lambda i: res[i][0]); base, bsc = seeds[bi], res[bi][0]
    log(f'base: {fmt(res[bi][1])}')
    sens, rank = {}, {}; rnd = 0
    while left() > 75:
        rnd += 1; cases, tg = [], []
        for k, vals in SP.items():
            for v in vals:
                if v == base.get(k): continue
                cases.append(setv(base, k, v)); tg.append((k, v))
        res = ev(cases, f'passada {rnd} (cada valor de cada configuracao)')
        by = {}
        for (k, v), (sc, d, _) in zip(tg, res): by.setdefault(k, []).append((sc, v, d))
        for k, l in by.items():
            ok = [x[0] for x in l if x[0] > -1e8] + [bsc]; sens[k] = max(ok) - min(ok)
            rank[k] = [v for _, v, _ in sorted([(bsc, base.get(k), None)] + l, key=lambda x: -x[0])]
        imp = sorted(((max(l, key=lambda x: x[0]), k) for k, l in by.items()), key=lambda x: -x[0][0])
        imp = [(k, x[1], x[0]) for x, k in imp if x[0] > bsc]
        log(f'passada {rnd}: {len(imp)} melhoram sozinhas: ' + ', '.join(f'{k}={v}' for k, v, _ in imp[:12]))
        if not imp: break
        combo, c = [], dict(base)
        for k, v, _ in imp[:12]: c = setv(c, k, v); combo.append(c)
        for (k1, v1, _), (k2, v2, _) in itertools.combinations(imp[:6], 2): combo.append(setv(setv(base, k1, v1), k2, v2))
        res = ev(combo, f'passada {rnd}: combinacoes das melhorias')
        cand = list(zip(res, combo)) + [((imp[0][2], None, None), setv(base, imp[0][0], imp[0][1]))]
        (sc, d, _), c = max(cand, key=lambda x: x[0][0])
        if sc <= bsc: break
        base, bsc = c, sc; log(f'nova base: {fmt(DB[M.key(base)][1])}')
    if left() > 40 and sens:   # grade completa das mais sensiveis
        top = [k for k, _ in sorted(sens.items(), key=lambda x: -x[1])]
        for n in (4, 3, 2):
            g = top[:n]; size = 1
            for k in g: size *= len(SP[k])
            if size <= 500: break
        log(f'grade completa: {" x ".join(f"{k}({len(SP[k])})" for k in g)} = {size}')
        cases = []
        for vals in itertools.product(*[SP[k] for k in g]):
            c = dict(base)
            for k, v in zip(g, vals): c = setv(c, k, v)
            cases.append(c)
        ev(cases, 'grade completa')
    if left() > 40 and rank:   # sorteio dirigido: todos os valores, peso pelo resultado
        random.seed(2811); cases, keys = [], set(DB)
        for _ in range(20000):
            if len(cases) >= int(max(40, min(300, (left() - 30) * 1.5))): break
            c = dict(base)
            for k, vs in rank.items():
                if random.random() < 0.5:
                    u = random.random(); v = vs[0] if u < 0.4 or len(vs) == 1 else vs[1] if u < 0.65 or len(vs) == 2 else random.choice(vs[2:])
                    c = setv(c, k, v)
            if M.key(c) not in keys: keys.add(M.key(c)); cases.append(c)
        ev(cases, f'sorteio dirigido ({len(cases)})')
    fin = sorted(DB.values(), key=lambda x: -x[0])[:10]   # finalistas: tambem a janela 3 (01/09-17/10)
    if left() > 5: ev([x[2] for x in fin], 'finalistas na janela 01/09-17/10', [3])
    log('FINALISTAS (por 0,01; janelas 16-27/11 / 02-13/11 / 19-31/10 / 01/09-17/10 / agosto):')
    for i, x in enumerate(fin):
        sc, d, c = DB[M.key(x[2])]
        log(f'  F{i + 1}: ' + M.fmt(d, [p for p in (0, 1, 2, 3, 4) if p in d]))
    json.dump([DB[M.key(x[2])][2] for x in fin], open(os.path.join(OUT, 'finalistas_varredura.json'), 'w'))
    log('FIM varredura MM ouro')


if __name__ == '__main__':
    try: main()
    finally: M.kill_mine()
