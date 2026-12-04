"""Varredura SISTEMATICA (sem sorteio) - rodada 3, 28/11/2026. Pedido do usuario: "nao quero sorteio, testa de verdade".
Metodo (coordenadas + grade):
  1. pontos de partida = padrao do EA + presets do usuario/rodadas anteriores; o melhor vira a base;
  2. passada: testa TODOS os valores de TODAS as configuracoes, uma por vez, a partir da base (valores da lista + pontos medios);
  3. combina as mudancas que melhoraram (acumuladas 1..12 e pares das 6 melhores); a melhor vira a nova base;
  4. repete 2-3 ate nao melhorar ou acabar o tempo do EA;
  5. grade completa (todas as combinacoes) das 3-4 configuracoes que mais mexeram no resultado;
  6. finalistas distintas: teste individual em 30 dias e fora da amostra, com relatorio HTML (tools/gopt/<tag>/single/).
Cada caso roda nas janelas 0,1,2 (16-26/11, 03-14/11, 20-31/10). Nota: quantas janelas negativas, depois lucro liquido / max(300, -pior dia).
  python sweep.py <tag> <minutos> [presets.set ...]"""
import os, sys, json, time, itertools
os.environ.setdefault('GOPT_DELAY', '100')
import lab, sanity

H = os.path.dirname(os.path.abspath(__file__))
PERS = [0, 1, 2]


class Run:
    def __init__(s, tag, minutes):
        s.tag = tag; s.end = time.time() + minutes * 60; s.n = 0; s.db = {}
        s.journal=lab.journal(tag); s.dir = str(s.journal.out / 'sweep'); os.makedirs(s.dir, exist_ok=True)
        s.logf = os.path.join(s.dir, 'sweep.log'); s.sp = dens(lab.SPECS[tag]['sp'])

    def log(s, m):
        line = time.strftime('%d/%m %H:%M:%S ') + f'[{s.tag}] ' + m
        print(line, flush=True); open(s.logf, 'a', encoding='utf-8').write(line + '\n')

    def left(s): return (s.end - time.time()) / 60

    def evaluate(s, cases, what):
        """roda os casos ainda nao vistos nas janelas PERS; devolve [(nota, resumo)] na ordem"""
        new = []
        for c in cases:
            k = lab.line(c)
            if (k not in s.db or s.db[k][1] is None) and k not in [lab.line(x) for x in new]: new.append(c)
        if new:
            s.n += 1; f = os.path.join(s.dir, f'v{s.n:03d}.txt'); run = new if len(new) > 1 else new * 2
            open(f, 'w').write('\n'.join(lab.line(c) for c in run) + '\n')
            out = os.path.join(s.dir, f'v{s.n:03d}.csv'); t0 = time.time()
            tmo = max(0, min(s.left()-5, 12*60))
            try: lab.run(s.tag, f, PERS, tmo, out)
            except Exception as e: s.log(f'ERRO na rodada {what}: {e}')
            rows, _ = lab.rank([out], expected_pers=PERS) if os.path.exists(out) else ([], [])
            got = {r['case']: r for r in rows}
            for i, c in enumerate(new):
                r = got.get(i + 1)
                s.db[lab.line(c)] = (score(r), r)
            json.dump({k: v[0] for k, v in s.db.items()}, open(os.path.join(s.dir, 'notas.json'), 'w'))
            s.log(f'{what}: {len(new)} casos em {(time.time() - t0) / 60:.1f} min | completos {len(got)} | total testado {len(s.db)}')
        return [s.db[lab.line(c)] for c in cases]


def score(r):
    if not r: return -1e9
    if r['ops'] == 0: return -1e8   # nao opera: nunca vira base
    sc = -1000 * r['neg'] + r['score']
    mo = float(os.environ.get('SWEEP_MINOPD', 0))   # minimo de operacoes/dia como penalidade suave (nao descarta)
    if mo and r['opd'] < mo: sc -= 3000 + 200 * (mo - r['opd'])
    return sc


def fmt(r):
    if not r: return 'sem resultado (incompleto ou filtrado)'
    return (' / '.join(f'{x:+7.0f}' for x in r['prof']) + f' | pior dia {r["worst"]:+6.0f} | ops {r["ops"]} ({r["opd"]:.0f}/dia) '
            f'acerto {r["wr"]:.0%} | suspeitas {r.get("nbig", 0)}')


def dens(sp):
    """lista de cada configuracao + pontos medios entre valores numericos vizinhos (varredura mais fina)"""
    out = {}
    for k, v in sp.items():
        if all(isinstance(x, (int, float)) and not isinstance(x, bool) for x in v) and len(v) > 1 and k not in ('InpTPMode', 'InpSLMode', 'InpAllowTimeBase', 'InpSizingMode', 'InpSignalTF', 'InpTFTendencia', 'InpModoLote', 'InpDirMode', 'InpLadderMode', 'InpLadderTop'):
            vs = sorted(set(v)); full = []
            for a, b in zip(vs, vs[1:]):
                full.append(a); m = (a + b) / 2
                m = int(round(m)) if all(isinstance(x, int) for x in (a, b)) else round(m, 3)
                if m not in (a, b): full.append(m)
            full.append(vs[-1]); out[k] = full
        else: out[k] = list(dict.fromkeys(v))
    return out


def link_of(tag, k):
    """30/11: chave liga/desliga que controla o valor k (ex.: InpStopLossPts -> InpUseStopLoss). Explicito em SPECS[tag]['link']
    ou pelo nome (prefixo comum >= 5 letras entre k sem 'Inp' e a chave bool sem 'InpUse'/'InpUsar')."""
    S = lab.SPECS[tag]; L = S.get('link', {})
    if k in L: return L[k]
    if k.startswith(('InpUse', 'InpUsar')) or k in S.get('pairs', {}): return None
    kk = k[3:]; best = None
    for b, vals in S['sp'].items():
        if b == k or set(map(str, vals)) - {'true', 'false'} or not b.startswith(('InpUse', 'InpUsar')): continue
        bb = b[6:] if b.startswith('InpUse') and not b.startswith('InpUsar') else b[7:]
        n = 0
        while n < min(len(kk), len(bb)) and kk[n] == bb[n]: n += 1
        if n >= 5 and (best is None or n > best[0]): best = (n, b)
    return best[1] if best else None


def setv(tag, c, k, v, link=False):
    """link=True (passada valor a valor): mudar uma distancia/valor liga junto a chave que o controla, senao o teste nao faz efeito
    (erro ate 30/11: distancias de stop testadas com o stop desligado)."""
    c = dict(c); pr = lab.SPECS[tag].get('pairs', {})
    if k in pr: c[pr[k][0]], c[pr[k][1]] = str(v[0]), str(v[1])
    else: c[k] = str(v)
    b = link_of(tag, k) if link else None
    if b and b in c: c[b] = 'true'
    fx = lab.SPECS[tag].get('fix')
    return fx(c) if fx else c


def cur(tag, c, k):
    pr = lab.SPECS[tag].get('pairs', {})
    return (int(c[pr[k][0]]), int(c[pr[k][1]])) if k in pr else c.get(k)


def main(tag, minutes, sets):
    R = Run(tag, minutes)
    seeds = [('BASE_DE_BUSCA', lab.base(tag))] # Original baseline separately verified by Journal
    fixed = {k: str(v) for k, v in lab.SPECS[tag]['fixed'].items()}
    for p in sets:
        try:
            c = sanity.case_from(lab.SPECS[tag].get('gtag', tag), p); c = {k: c.get(k, v) for k, v in lab.base(tag).items()}; c.update(fixed)
            seeds.append((os.path.basename(p), c))
        except Exception as e: R.log(f'preset {p} ignorado: {e}')
    R.log(f'INICIO varredura: {len(R.sp)} configuracoes, {sum(len(v) for v in R.sp.values())} valores, {len(seeds)} pontos de partida, {minutes} min')
    res = R.evaluate([c for _, c in seeds], 'pontos de partida')
    for (nm, _), (sc, r) in zip(seeds, res): R.log(f'  {nm}: {fmt(r)}')
    bi = max(range(len(seeds)), key=lambda i: res[i][0]); base, bsc = seeds[bi][1], res[bi][0]
    R.log(f'base: {seeds[bi][0]}')
    sens = {}; top2 = {}; rnd = 0
    while R.left() > 20:
        rnd += 1; cases, tags = [], []
        for k, vals in R.sp.items():
            for v in vals:
                if str(v) == str(cur(tag, base, k)): continue
                cases.append(setv(tag, base, k, v, link=True)); tags.append((k, v))
        res = R.evaluate(cases, f'passada {rnd} (cada valor de cada configuracao)')
        by = {}
        for (k, v), (sc, r) in zip(tags, res): by.setdefault(k, []).append((sc, v, r))
        for k, l in by.items():
            ok = [x[0] for x in l if x[0] > -1e8] + [bsc]; sens[k] = max(ok) - min(ok)
            top2[k] = [v for _, v, _ in sorted([(bsc, cur(tag, base, k), None)] + l, key=lambda x: -x[0])]   # todos, do melhor ao pior
        imp = sorted([(max(l, key=lambda x: x[0]), k) for k, l in by.items()], key=lambda x: -x[0][0])
        imp = [(k, x[1], x[0]) for x, k in imp if x[0] > bsc]
        R.log(f'passada {rnd}: {len(imp)} configuracoes melhoram a base sozinhas: ' + ', '.join(f'{k}={v}' for k, v, _ in imp[:12]))
        if not imp: R.log('nenhuma mudanca isolada melhora: base estavel'); break
        combo, ctag, c = [], [], dict(base)
        for k, v, _ in imp[:12]:
            c = setv(tag, c, k, v); combo.append(c); ctag.append(f'acumula ate {k}={v}')
        for (k1, v1, _), (k2, v2, _) in itertools.combinations(imp[:6], 2):
            combo.append(setv(tag, setv(tag, base, k1, v1), k2, v2)); ctag.append(f'par {k1}={v1} + {k2}={v2}')
        res = R.evaluate(combo, f'passada {rnd}: combinacoes das melhorias')
        cand = [(sc, c, t, r) for (sc, r), c, t in zip(res, combo, ctag)] + [(imp[0][2], setv(tag, base, imp[0][0], imp[0][1]), f'so {imp[0][0]}={imp[0][1]}', None)]
        best = max(cand, key=lambda x: x[0])
        if best[0] <= bsc: R.log('combinacoes nao superam a base'); break
        base, bsc = best[1], best[0]
        R.log(f'nova base ({best[2]}): {fmt(R.db[lab.line(base)][1])}')
        if R.left() < 60: break
    # grade completa das configuracoes mais sensiveis
    if R.left() > 15 and sens:
        top = [k for k, _ in sorted(sens.items(), key=lambda x: -x[1])]
        g = []
        for n in (4, 3, 2):
            g = top[:n]; size = 1
            for k in g: size *= len(R.sp[k])
            if size <= 700: break
        R.log(f'grade completa: {" x ".join(f"{k}({len(R.sp[k])})" for k in g)} = {size} combinacoes')
        cases = []
        for vals in itertools.product(*[R.sp[k] for k in g]):
            c = dict(base)
            for k, v in zip(g, vals): c = setv(tag, c, k, v)
            cases.append(c)
        R.evaluate(cases, 'grade completa')
    # sorteio DIRIGIDO (pedido do usuario): TODOS os valores podem entrar (um valor ruim sozinho pode ser bom combinado),
    # mas com peso pelo resultado da varredura: 1o melhor 40%, 2o 25%, o resto divide 35%
    if R.left() > 15 and top2:
        import random
        random.seed(2811); keys = set(R.db); cases = []
        for _ in range(20000):
            if len(cases) >= int(max(60, min(400, R.left() * 4))): break
            c = dict(base)
            for k, vs in top2.items():
                if random.random() < 0.5:
                    u = random.random()
                    v = vs[0] if u < 0.4 or len(vs) == 1 else vs[1] if u < 0.65 or len(vs) == 2 else random.choice(vs[2:])
                    c = setv(tag, c, k, v)
            if lab.line(c) not in keys: keys.add(lab.line(c)); cases.append(c)
        R.log(f'sorteio dirigido: {len(cases)} combinacoes (todos os valores, peso maior para os melhores da varredura)')
        res = R.evaluate(cases, 'sorteio dirigido')
        b = max(zip(res, cases), key=lambda x: x[0][0], default=None)
        if b and b[0][0] > bsc: base, bsc = b[1], b[0][0]; R.log(f'sorteio dirigido melhorou a base: {fmt(b[0][1])}')
    # finalistas distintas
    allr = sorted(((sc, k, r) for k, (sc, r) in R.db.items() if r), key=lambda x: -x[0])
    fin, sig = [], set()
    for sc, k, r in allr:
        s = tuple(round(x) for x in r['prof'])
        if s in sig: continue
        sig.add(s); fin.append((k, r))
        if len(fin) >= 8: break
    R.log('melhores nas 3 janelas (liquido de custo):')
    for i, (k, r) in enumerate(fin): R.log(f'  F{i + 1}: {fmt(r)}')
    ff = os.path.join(R.dir, f'{tag}_fin.txt')
    open(ff, 'w').write('\n'.join([k for k, _ in fin] + [lab.line(lab.base(tag))]) + '\n')
    open(ff + '.names', 'w').write('\n'.join([f'F{i + 1}' for i in range(len(fin))] + ['PADRAO_EA']))
    if os.environ.get('SWEEP_NOFIN') == '1':   # 30/11 noite: finalistas so perto do horario (night_run.py)
        R.log(f'FIM varredura sem finalistas ({len(R.db)} configuracoes testadas)'); return
    W = lab.meta(tag)['wins']
    # Legacy lab.single runs instrumented EX5, not original; do not label as original validation.
    queue={"status":"PENDING_ORIGINAL_VALIDATION","cases":[lab.parse(k) for k,_ in fin],"windows":[W[3],W[4]]}
    (R.journal.out/"original_validation_queue.json").write_text(json.dumps(queue,indent=2),encoding="utf-8")
    R.journal.export()
    R.log("Finalistas exportadas; executar original em 30d e OOS via backend validado dentro do prazo.")
    R.log(f'FIM varredura ({len(R.db)} configuracoes testadas)')


if __name__ == '__main__':
    main(sys.argv[1], float(sys.argv[2]), sys.argv[3:])
