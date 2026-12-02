"""Gera os .set do VantagePulse VP109 a partir dos valores EXATOS dos inputs do .mq5 (defaults) + overrides explicitos.
Todo preset lista TODOS os inputs (nada herdado). Uso: python tools/vp109/gen_presets.py"""
import re, os
SRC = 'MQL5/Experts/VantagePulse_B3/VantagePulse_B3_VP109.mq5'
OUT = 'MQL5/Experts/VantagePulse_B3/presets'
enum = {'VP_MODE_DIAGNOSTIC_ONLY': '0', 'VP_MODE_SHADOW_SIGNALS': '1', 'VP_MODE_TRADE_ONE_EXPERIMENT': '2',
        'VP_SIG_BASELINE_MOMENTUM': '0', 'VP_SIG_IMPULSE_EXHAUSTION_FADE': '1', 'VP_SIG_PULLBACK_CONTINUATION': '2',
        'VP_STOP_OFF': '0', 'VP_STOP_POINTS': '1', 'VP_STOP_MONEY': '2'}
src = open(SRC, encoding='utf-8').read()
inputs = []
for m in re.finditer(r'^input\s+([A-Za-z_][A-Za-z0-9_]*)\s+(Inp[A-Za-z0-9_]+)\s*=\s*([^;]+);', src, re.M):
    t, n, v = m.groups(); v = v.strip()
    if t == 'string': v = v.strip('"')
    inputs.append((n, enum.get(v, v)))
names = [n for n, _ in inputs]
TRADE = {'InpOperationMode': '2'}
LEGACY_OFF = {'InpUseTrailing': 'false', 'InpUseTimeExit': 'false', 'InpUseOppositeSignalExit': 'false'}
presets = {
  'VP109_01_DIAGNOSTIC_BASELINE': {},
  'VP109_02_SHADOW_ALL_FAMILIES': {'InpOperationMode': '1'},
  'VP109_03_TRADE_BASELINE_V108': dict(TRADE),
  'VP109_04_EXIT_RETENTION': dict(TRADE, **LEGACY_OFF, InpUseRetentionExit='true', InpTrailArmPoints='12', InpProfitRetentionPercent='60'),
  'VP109_05_EXIT_STAGNATION': dict(TRADE, **LEGACY_OFF, InpUseStagnationExit='true', InpStagnationMs='1500'),
  'VP109_06_EXIT_COMBINED': dict(TRADE, **LEGACY_OFF, InpUseRetentionExit='true', InpUseStagnationExit='true', InpTrailArmPoints='12', InpProfitRetentionPercent='60', InpStagnationMs='1500'),
  'VP109_07_TRADE_FADE': dict(TRADE, InpSignalMode='1'),
  'VP109_08_TRADE_PULLBACK': dict(TRADE, InpSignalMode='2'),
}
os.makedirs(OUT, exist_ok=True)
for name, ov in presets.items():
    bad = set(ov) - set(names)
    assert not bad, bad
    lines = ['; %s - VantagePulse VP109 (%s) - parametros iniciais, NAO testados; custos em 0 = COST_UNKNOWN' % (name, 'VP-B3-SPEC-109')]
    for n, v in inputs: lines.append('%s=%s' % (n, ov.get(n, v)))
    open(os.path.join(OUT, name + '.set'), 'w', encoding='ascii', newline='\r\n').write('\n'.join(lines) + '\n')
    print(name, len(inputs), 'inputs;', len(ov), 'overrides')
