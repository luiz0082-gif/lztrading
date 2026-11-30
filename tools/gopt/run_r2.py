"""Rodada 2 (27/11): pedidos do usuario. WINZ26_R, atraso 100 ms, ranking pelo liquido (custo R$0,50/contrato ida+volta,
sem 'end of test' e sem ops suspeitas: preco impossivel ou fora do pregao).
  PH BOT M5 e M15 | PriceAction M1 >= 20 ops/dia | PriceAction M5 lucro maior"""
import lab, os, time
os.environ['GOPT_DELAY'] = '100'
JOBS = [('phb5', 2000, 31, 25, {}, {}), ('phb15', 2000, 32, 25, {}, {}),
        ('pam1s', 2000, 34, 30, dict(tmo2=12, tmo4=30, nb=24, nfin=6), {'LAB_MINOPD': '20'}),
        ('pam5b', 2000, 35, 30, dict(tmo2=12, tmo4=30, nb=24, nfin=6), {})]
for tag, n, seed, tmo1, kw, env in JOBS:
    for k in ('LAB_PAYOFF', 'LAB_MINOPD'): os.environ.pop(k, None)
    os.environ.update(env)
    print('=====', tag, time.strftime('%H:%M'), flush=True)
    try: lab.full(tag, n, seed, tmo1, **kw)
    except Exception as e: print('ERRO', tag, repr(e), flush=True)
    print('=====', tag, 'fim', time.strftime('%H:%M'), flush=True)
print('===== FIM', time.strftime('%H:%M'), flush=True)
