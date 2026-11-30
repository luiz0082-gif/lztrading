"""Caso base do FluxMatrix = inputs salvos no grafico ao vivo da IC (chart02.chr). So desliga log/painel/CSV (nao mexe nas operacoes)."""
import os, json
H = os.path.dirname(os.path.abspath(__file__))
f = os.path.expandvars(r'%APPDATA%\MetaQuotes\Terminal\010E047102812FC0C18890992854220E\MQL5\Profiles\Charts\Default\chart02.chr')
t = open(f, 'rb').read().decode('utf-16').replace('\r', '')
blk = t[t.index('name=FluxMatrix_PRO'):]; blk = blk[blk.index('<inputs>') + 8: blk.index('</inputs>')]
live = dict(l.split('=', 1) for l in blk.split('\n') if l.startswith('Inp'))
meta = json.load(open(os.path.join(H, 'fmx.meta.json'))); names = [n for _, n, _ in meta['inputs']]
base = {k: live[k] for k in names if k in live}
print('faltam no grafico:', [n for n in names if n not in live])
base.update({'InpVerboseLogs': 'false', 'InpShowPanel': 'false', 'InpEnableCsvTelemetry': 'false', 'InpCsvBarsEveryBar': 'false'})
json.dump(base, open(os.path.join(H, 'fmx_live.json'), 'w'), indent=0)
open(os.path.join(H, 'fmx_base_cases.txt'), 'w').write('|'.join(f'{k}={v}' for k, v in base.items()) + '\n')
print(len(base), 'inputs')
