"""Checklist pre-teste (tools/gopt/CHECKLIST_PRE_TESTE.md), item 3: roda a MESMA configuracao 2x na mesma janela
e exige resultado identico. Tambem converte um .set do usuario em linha de caso (valores do .set sobre os padroes do EA).
  python sanity.py <tag> <arquivo.set|-> <janela> [timeout_min]
Saida: tools/gopt/<tag>/sanity_<janela>.csv e o veredito no console."""
import os, re, sys, json, csv
import gopt as G

H = os.path.dirname(os.path.abspath(__file__))
OFF = {'InpShowHUD', 'InpEnableTelemetry', 'InpShowDashboard', 'InpCsvEnabled', 'InpCsvMarketState', 'InpDiagnosticMode', 'InpShowPanel',
       'InpTelemetry', 'InpPanelEnabled', 'InpCsvTelemetryEnabled', 'InpMostrarPainel', 'InpLogDiagnostico', 'InpLogFunilCadaVela',
       'InpLogPersistente', 'InpDrawArrows', 'InpEnableTelemetryCSV', 'InpLogEveryTick', 'InpDrawMarks', 'InpApplyTheme', 'InpLzaCsv', 'InpLzaTicks'}


def enums_of(src):
    E = {}
    for name, body in re.findall(r'enum\s+(\w+)\s*\{(.*?)\}', src, re.S):
        v = -1
        for item in re.sub(r'//[^\n]*', '', body).split(','):
            item = item.strip()
            if not item: continue
            if '=' in item: k, x = item.split('=', 1); k = k.strip(); v = int(x.strip(), 0)
            else: k = item; v += 1
            E[k] = str(v)
    return E


def case_from(tag, setf):
    m = json.load(open(os.path.join(H, f'{tag}.meta.json')))
    src = open(os.path.join(G.tdir(m['term']), 'MQL5', 'Experts', m['expert'].replace('.ex5', '.mq5')), encoding='utf-8', errors='ignore').read()
    E = enums_of(src)
    c = {}
    for t, n, v in m['inputs']:
        if t == 'color': continue
        v = v.strip('"'); c[n] = E.get(v, v)
    if setf and setf != '-':
        raw = open(setf, 'rb').read()
        txt = raw.decode('utf-16') if raw[:2] in (b'\xff\xfe', b'\xfe\xff') else raw.decode('utf-8-sig', errors='ignore')
        for l in txt.replace('\r', '').split('\n'):
            if '=' in l and not l.startswith(';'):
                k, v = l.split('=', 1)
                if k in c: c[k] = E.get(v.split('||')[0], v.split('||')[0])
    for k in OFF:
        if k in c: c[k] = 'false'
    return c


if __name__ == '__main__':
    tag, setf, per = sys.argv[1], sys.argv[2], int(sys.argv[3]); tmo = float(sys.argv[4]) if len(sys.argv) > 4 else 30
    m = json.load(open(os.path.join(H, f'{tag}.meta.json')))
    c = case_from(tag, setf); ln = '|'.join(f'{k}={v}' for k, v in c.items())
    f = os.path.join(H, f'{tag}_sanity.txt'); open(f, 'w').write(ln + '\n' + ln + '\n')
    G.run(m['term'], tag, os.environ.get('LAB_SYM', 'WINZ26_R'), os.environ.get('LAB_TF', m.get('tf') or 'M1'), [per], tmo, f)
    rep = os.path.join(H, tag, f'gopt_{tag}_{per}.csv'); out = os.path.join(H, tag, f'sanity_{per}.csv')
    os.replace(rep, out)
    R = list(csv.DictReader(open(out), delimiter=';'))
    for r in R: print(r)
    keys = ['profit', 'outs', 'win', 'dd', 'minfloat', 'eot']
    ok = len(R) == 2 and all(R[0][k] == R[1][k] for k in keys)
    print('SANIDADE', tag, 'IDENTICO' if ok else 'DIFERENTE / INCOMPLETO')
