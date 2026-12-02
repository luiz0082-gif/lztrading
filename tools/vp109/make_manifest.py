"""Manifesto EXTERNO de uma execucao VP109 (secao 4.1): hashes SHA-256 do MQ5/EX5/preset, branch e commit do git e o ambiente do teste.
O EA grava o manifesto interno (VP109_manifest_*.csv); este script grava o que o EA nao consegue calcular (hash/commit/modelagem do tester).
Uso: python tools/vp109/make_manifest.py --tag T1 --symbol WINZ26 --from 2026-10-14 --to 2026-11-11 --model "Every tick based on real ticks"
       --ticks-origin "WINZ26_R 44.509.484 ticks" --latency-ms 100 --deposit 700 --currency BRL --leverage 1:1 --costs "RT=0,00 (COST_UNKNOWN)" --preset VP109_03_TRADE_BASELINE_V108"""
import argparse, hashlib, subprocess, os, csv, datetime
ap = argparse.ArgumentParser()
for a in ('tag', 'symbol', 'from', 'to', 'model', 'ticks-origin', 'latency-ms', 'deposit', 'currency', 'leverage', 'costs', 'preset'):
    ap.add_argument('--' + a, required=True)
ap.add_argument('--ticks-hash', default='nao informado')
a = vars(ap.parse_args())
D = 'MQL5/Experts/VantagePulse_B3'
def sha(p):
    h = hashlib.sha256(); h.update(open(p, 'rb').read()); return h.hexdigest()
def git(*x): return subprocess.run(['git'] + list(x), capture_output=True, text=True).stdout.strip()
rows = [('tag', a['tag']), ('data_geracao', datetime.datetime.now().isoformat(timespec='seconds')), ('branch', git('rev-parse', '--abbrev-ref', 'HEAD')), ('commit', git('rev-parse', 'HEAD')),
        ('git_dirty_vp109', git('status', '--short', '--', D + '/VantagePulse_B3_VP109.mq5') or 'limpo'),
        ('mq5', D + '/VantagePulse_B3_VP109.mq5'), ('mq5_sha256', sha(D + '/VantagePulse_B3_VP109.mq5')),
        ('ex5_sha256', sha(D + '/VantagePulse_B3_VP109.ex5')), ('preset', a['preset']), ('preset_sha256', sha(D + '/presets/' + a['preset'] + '.set')),
        ('baseline_v108_sha256', sha(D + '/VantagePulse_B3_v1.08.mq5')), ('simbolo', a['symbol']), ('periodo', a['from'] + ' a ' + a['to']),
        ('modelagem', a['model']), ('origem_dos_ticks', a['ticks_origin']), ('hash_dos_ticks', a['ticks_hash']), ('latencia_simulada_ms', a['latency_ms']),
        ('deposito', a['deposit']), ('moeda', a['currency']), ('alavancagem', a['leverage']), ('custos', a['costs'])]
out = os.path.join(D, 'auditoria', 'vp109'); os.makedirs(out, exist_ok=True)
fn = os.path.join(out, 'VP109_run_manifest_%s.csv' % a['tag'])
with open(fn, 'w', newline='', encoding='utf-8') as f:
    w = csv.writer(f, delimiter=';'); w.writerow(['key', 'value']); w.writerows(rows)
print('gravado', fn)
for k, v in rows: print(k, '=', v)
