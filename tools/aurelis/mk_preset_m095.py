import json, os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE); import aur_batch as A
inp = A.base_inputs(); inp.update(json.load(open(os.path.join(HERE, 'best_over_m1.json'))))
hdr = ('; AURELIS_B3 v1.11 - preset ESTUDO M095 (M1, 1 contrato, WINZ26). Gerado por tools/aurelis/mk_preset_r038.py\r\n'
       '; Base = inputs do backtest do usuario + 22 overrides da melhor das 100 combinacoes M1 (tools/aurelis/relatorio_m1_100.csv)\r\n'
       '; Resultado no tester (custo zero, ticks reais, deposito 5000): 14/10-13/11 +R$5.021, 1119 ops, PF 1,64; fora da amostra 14-23/10 +R$1.243; deposito 700\r\n'
       '; ATENCAO: melhor de 100 na mesma janela (otimista); so 8 dias fora da amostra; usar em DEMO. Rodar em grafico M1; 26/10 sozinho = +R$2.221.\r\n')
dst = os.path.join(HERE, '..', '..', 'MQL5', 'Experts', 'AURELIS_B3', 'presets', 'AURELIS_B3_WIN_M1_M095_ESTUDO.set')
open(dst, 'wb').write(b'\xef\xbb\xbf' + (hdr + ''.join('%s=%s\r\n' % kv for kv in inp.items())).encode('utf-8'))
print(os.path.abspath(dst), len(inp))
