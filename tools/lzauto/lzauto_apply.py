"""
lzauto_apply.py - aplica o painel padrao LZ (Modelo 1/2) + CSV padrao (LZAuto) em EAs
existentes, sem tocar na logica de negociacao.

Para cada .mq5:
  - pula se ja usa LZPanelM1/M2 (no arquivo ou em include local) ou se ja tem LZAuto;
  - detecta handlers globais (OnInit/OnDeinit/OnTick/OnTimer/OnChartEvent), magic,
    versao (#property version), toggle de SL e limite diario;
  - escolhe modelo/tema por familia (MicroMomentum = Modelo 1 padrao);
  - grava backup em MQL5/Experts/_backup_pre_painel_auto/<TERMINAL>/<caminho>;
  - insere o bloco LZAuto na 1a linha e o include final na ultima, mantendo a codificacao.

Uso:
  python lzauto_apply.py --term IC --data <pasta_dados> [--only arquivo_rel] [--dry]
Saida: JSON com o que foi feito por arquivo (stdout).
"""
import argparse, json, os, random, re, shutil, sys, hashlib

REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
BACKUP_ROOT = os.path.join(REPO, 'MQL5', 'Experts', '_backup_pre_painel_auto')

# EAs que mantem o painel proprio por decisao do usuario (22/11/2026)
KEEP_OWN_PANEL = ('vectraguard', 'vectrabridge', 'hftshadow', 'b3_dom_recorder', 'mba_b3_ea')   # nao operam ou painel proprio

SKIP_DIRS = ('examples', 'advisors', 'free robots', 'market', '_backup', 'backup', 'lzpanel', '_lza_test')

# ---- temas -----------------------------------------------------------------------
# Modelo 1: (nome, destaque, fundo, barra, linha)
M1_THEMES = [
    ("Safira",   "96,165,250",  "9,13,24",  "12,18,32", "25,34,54"),
    ("Ametista", "178,132,255", "14,10,22", "19,14,30", "35,27,52"),
    ("Ciano",    "56,214,230",  "7,16,19",  "10,22,26", "20,40,46"),
    ("Ambar",    "245,166,35",  "17,13,7",  "24,18,10", "44,34,20"),
    ("Prata",    "186,196,210", "12,13,16", "17,19,23", "32,35,42"),
    ("Coral",    "255,138,101", "18,12,10", "26,16,13", "46,30,25"),
    ("Indigo",   "129,140,248", "10,11,24", "14,15,32", "28,30,56"),
    ("Lima",     "190,227,74",  "11,15,8",  "15,21,11", "29,38,21"),
    ("Bronze",   "205,150,95",  "16,12,9",  "22,17,12", "40,31,23"),
    ("Magenta",  "232,121,249", "17,9,19",  "23,12,26", "42,24,46"),
]
# Modelo 2: (nome, destaque, fundo, quadro, botao, vazio)
M2_THEMES = [
    ("Oceano",   "56,189,248",  "11,18,28", "17,27,40", "20,31,46", "30,44,62"),
    ("Brasa",    "251,146,60",  "24,16,12", "34,23,17", "38,26,19", "52,37,28"),
    ("Jade",     "52,211,153",  "10,22,19", "15,32,27", "17,36,31", "27,50,43"),
    ("Orquidea", "217,70,239",  "22,12,26", "31,18,37", "35,20,42", "50,30,58"),
    ("Aco",      "148,163,184", "16,18,22", "24,27,33", "27,31,38", "40,45,54"),
    ("Ouro",     "234,179,8",   "22,19,10", "31,27,15", "35,31,17", "50,44,26"),
    ("Cereja",   "244,63,94",   "24,11,15", "34,17,22", "38,19,25", "54,29,36"),
    ("Celeste",  "125,211,252", "12,20,28", "18,29,40", "21,33,45", "32,47,62"),
    ("Violeta",  "139,92,246",  "16,12,28", "24,18,40", "27,20,45", "40,31,62"),
    ("Menta",    "110,231,183", "11,21,18", "17,30,26", "19,34,29", "29,48,42"),
]

def family_of(path):
    stem = os.path.splitext(os.path.basename(path))[0]
    stem = re.sub(r'\s*\(\d+\)$', '', stem)
    stem = re.sub(r'(?i)[_ ]?v\d[\w.]*$', '', stem)
    stem = re.sub(r'(?i)_(REC|ALAV|ALAV_REC|NewTrail.*|FINAL|TEL6.*|HFT|configurado|padrao.*)$', '', stem)
    stem = re.sub(r'(?i)_(REC|ALAV)$', '', stem)
    return stem.lower()

def is_mm(path):
    return os.path.basename(path).lower().startswith('micromomentum')

import colorsys
FAMILIES = []   # preenchida em main() com todas as familias (todas as corretoras)

def _rgb(h, s, v):
    r, g, b = colorsys.hsv_to_rgb((h % 360) / 360.0, s, v)
    return "%d,%d,%d" % (round(r * 255), round(g * 255), round(b * 255))

def theme_for(fam):
    """Cor de destaque unica por familia: matiz espalhado pelo angulo de ouro (137,5 graus)
    a partir de uma ordem embaralhada (semente fixa), fundo escuro tingido do mesmo matiz.
    Modelo 1 ou 2 sorteado por familia. A mesma familia fica igual em todas as corretoras."""
    order = sorted(set(FAMILIES))
    random.Random(2026).shuffle(order)
    i = order.index(fam) if fam in order else int(hashlib.md5(fam.encode()).hexdigest(), 16) % 97
    hue = (17 + i * 137.508) % 360
    if 40 <= hue <= 52:          # evita o dourado da familia MM
        hue += 14
    model = random.Random(int(hashlib.md5(fam.encode()).hexdigest(), 16)).choice([1, 2])
    acc = _rgb(hue, 0.62, 0.98)
    name = "matiz %03d" % int(hue)
    if model == 1:
        return 1, (name, acc, _rgb(hue, 0.45, 0.085), _rgb(hue, 0.42, 0.115), _rgb(hue, 0.38, 0.20))
    return 2, (name, acc, _rgb(hue, 0.40, 0.11), _rgb(hue, 0.36, 0.16), _rgb(hue, 0.34, 0.18), _rgb(hue, 0.30, 0.25))

# ---- leitura com codificacao -------------------------------------------------------
def read_text(p):
    raw = open(p, 'rb').read()
    if raw.startswith(b'\xff\xfe'):
        return raw[2:].decode('utf-16-le'), 'utf-16-le-bom'
    if raw.startswith(b'\xef\xbb\xbf'):
        return raw[3:].decode('utf-8'), 'utf-8-bom'
    try:
        return raw.decode('utf-8'), 'utf-8'
    except UnicodeDecodeError:
        return raw.decode('cp1252'), 'cp1252'

def write_text(p, s, enc):
    if enc == 'utf-16-le-bom':
        data = b'\xff\xfe' + s.encode('utf-16-le')
    elif enc == 'utf-8-bom':
        data = b'\xef\xbb\xbf' + s.encode('utf-8')
    elif enc == 'utf-8':
        data = s.encode('utf-8')
    else:
        data = s.encode('cp1252', errors='replace')
    open(p, 'wb').write(data)

INC_RE = re.compile(r'^\s*#include\s+(["<])([^">]+)[">]', re.M)
INCLUDE_ROOT = [None]
STD_INC = ('trade', 'arrays', 'indicators', 'canvas', 'controls', 'charts', 'chartobjects', 'files', 'generic',
           'math', 'object.mqh', 'strings', 'tools', 'expert', 'lz')

def local_includes(path, seen=None):
    seen = seen if seen is not None else set()
    out = []
    try:
        txt, _ = read_text(path)
    except Exception:
        return out
    for m in INC_RE.finditer(txt):
        name = m.group(2).replace('\\', '/').strip()
        if m.group(1) == '<':
            if INCLUDE_ROOT[0] is None or name.split('/')[0].lower() in STD_INC:
                continue
            inc = os.path.normpath(os.path.join(INCLUDE_ROOT[0], name))
        else:
            inc = os.path.normpath(os.path.join(os.path.dirname(path), name))
        if inc in seen or not os.path.isfile(inc):
            continue
        seen.add(inc)
        out.append(inc)
        out += local_includes(inc, seen)
    return out

def strip_comments(s):
    s = re.sub(r'/\*.*?\*/', lambda m: '\n' * m.group(0).count('\n'), s, flags=re.S)
    s = re.sub(r'//[^\n]*', '', s)
    return s

def detect(path):
    main, enc = read_text(path)
    texts = [main]
    for inc in local_includes(path):
        try:
            texts.append(read_text(inc)[0])
        except Exception:
            pass
    allsrc = strip_comments('\n'.join(texts))
    info = {'enc': enc}
    if re.search(r'LZPanelM[12](Host)?\.mqh', '\n'.join(texts)):
        info['skip'] = 'ja tem painel M1/M2'
        return main, info
    if 'LZAuto_Begin' in main:
        info['skip'] = 'ja tem LZAuto'
        return main, info
    if len(main.strip()) == 0:
        info['skip'] = 'arquivo vazio'
        return main, info
    h = {}
    for name in ('OnInit', 'OnDeinit', 'OnTick', 'OnTimer', 'OnChartEvent'):
        m = re.search(r'^(int|void)\s+' + name + r'\s*\(([^)]*)\)', allsrc, re.M)
        if m:
            h[name] = (m.group(1), m.group(2).strip())
    info['handlers'] = {k: v[0] for k, v in h.items()}
    info['oninit_void'] = 'OnInit' in h and h['OnInit'][0] == 'void'
    info['ondeinit_noarg'] = 'OnDeinit' in h and h['OnDeinit'][1] in ('', 'void')
    # magic
    mg = re.search(r'^\s*(?:sinput|input)\s+(?:const\s+)?(?:long|ulong|int|uint)\s+(\w*magic\w*)\s*=', allsrc, re.M | re.I)
    if not mg:
        mg = re.search(r'^\s*#define\s+(\w*MAGIC\w*)\s+\d+', allsrc, re.M | re.I)
    info['magic'] = mg.group(1) if mg else None
    v = re.search(r'#property\s+version\s+"([^"]+)"', main)
    info['version'] = v.group(1) if v else ''
    sl = re.search(r'^\s*(?:sinput|input)\s+bool\s+((?:Inp|In|I)?_?(?:Use|Usar|Enable|Ativar|Ativa)_?(?:Stop_?Loss|SL|StopLoss|Stop))\s*=', allsrc, re.M | re.I)
    info['sl'] = sl.group(1) if sl else None
    dl = re.search(r'^\s*(?:sinput|input)\s+double\s+(\w*(?:Daily|Diari[oa]|Dia)\w*(?:Loss|Perda|DD|Drawdown)\w*|\w*Max\w*(?:Daily|Dia)\w*(?:Loss|Perda)\w*)\s*=', allsrc, re.M | re.I)
    info['daily'] = dl.group(1) if dl else None
    return main, info

def build_block(info, fam, term):
    lines = ['//+------------------------------------------------------------------+',
             '//| LZAuto: painel padrao LZ + CSV padrao (nao altera a negociacao)  |',
             '//| Gerado por tools/lzauto/lzauto_apply.py. Remover este bloco e a  |',
             '//| ultima linha (#include <LZ/LZAuto_End.mqh>) desfaz a mudanca.    |',
             '//+------------------------------------------------------------------+']
    for k in ('OnInit', 'OnDeinit', 'OnTick', 'OnTimer', 'OnChartEvent'):
        if k in info['handlers']:
            lines.append('#define LZA_HAS_' + k.upper())
    if info['oninit_void']:
        lines.append('#define LZA_ONINIT_VOID')
    if info['ondeinit_noarg']:
        lines.append('#define LZA_ONDEINIT_NOARG')
    if info['magic']:
        lines.append('#define LZA_MAGIC_EXPR ' + info['magic'])
    if info['sl']:
        lines.append('#define LZA_SL_EXPR ' + info['sl'])
    if info['daily']:
        lines.append('#define LZA_DAILY_EXPR ' + info['daily'])
    lines.append('#define LZA_EA_VER "%s"' % info['version'].replace('"', ''))
    lines.append('#define LZ_UI_DEFAULT_CURRENCY "%s"' % ('R$ ' if term == 'CLEAR' else '$ '))
    if is_mm(fam):
        info['model'] = 1; info['theme'] = 'MM padrao (Aurum)'
    else:
        model, th = theme_for(fam)
        info['model'] = model; info['theme'] = th[0]
        if model == 1:
            lines += ["#define LZM1_GOLD C'%s'" % th[1], "#define LZM1_BG C'%s'" % th[2],
                      "#define LZM1_BAR C'%s'" % th[3], "#define LZM1_LINE C'%s'" % th[4]]
        else:
            lines += ['#define LZA_MODEL2', "#define LZ_UI_DEFAULT_ACCENT C'%s'" % th[1],
                      "#define LZM2_BG C'%s'" % th[2], "#define LZM2_TILE C'%s'" % th[3],
                      "#define LZM2_BTN C'%s'" % th[4], "#define LZM2_EMPTY C'%s'" % th[5]]
    lines.append('#include <LZ/LZAuto_Begin.mqh>')
    lines.append('//--- fim do bloco LZAuto ------------------------------------------')
    return '\n'.join(lines) + '\n'

def list_eas(experts):
    out = []
    for root, dirs, files in os.walk(experts):
        rel = os.path.relpath(root, experts).lower()
        if any(part.startswith(sd) for part in rel.split(os.sep) for sd in SKIP_DIRS):
            continue
        for f in files:
            if f.lower().endswith('.mq5') and 'backup' not in f.lower() and not f.lower().startswith(KEEP_OWN_PANEL):
                out.append(os.path.join(root, f))
    return sorted(out)

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--term', required=True)
    ap.add_argument('--data', required=True)
    ap.add_argument('--only', default=None)
    ap.add_argument('--dry', action='store_true')
    ap.add_argument('--families', default=None, help='arquivo texto com todas as familias (1 por linha)')
    a = ap.parse_args()
    experts = os.path.join(a.data, 'MQL5', 'Experts')
    INCLUDE_ROOT[0] = os.path.join(a.data, 'MQL5', 'Include')
    files = [os.path.join(experts, a.only)] if a.only else list_eas(experts)
    if a.families and os.path.isfile(a.families):
        FAMILIES.extend(x.strip() for x in open(a.families) if x.strip())
    else:
        FAMILIES.extend(family_of(p) for p in list_eas(experts))
    res = []
    for p in files:
        rel = os.path.relpath(p, experts)
        try:
            main_txt, info = detect(p)
        except Exception as e:
            res.append({'file': rel, 'error': str(e)}); continue
        if 'skip' in info:
            res.append({'file': rel, 'skip': info['skip']}); continue
        block = build_block(info, family_of(p) if not is_mm(p) else os.path.basename(p), a.term)
        new = block + main_txt.rstrip() + '\n\n//--- LZAuto (fim) ---\n#include <LZ/LZAuto_End.mqh>\n'
        if not a.dry:
            bk = os.path.join(BACKUP_ROOT, a.term, rel)
            os.makedirs(os.path.dirname(bk), exist_ok=True)
            if not os.path.exists(bk):
                shutil.copy2(p, bk)
            write_text(p, new, info['enc'])
        res.append({'file': rel, 'model': info['model'], 'theme': info['theme'], 'family': family_of(p),
                    'magic': info['magic'], 'version': info['version'], 'sl': info['sl'], 'daily': info['daily'],
                    'handlers': sorted(info['handlers'].keys()), 'enc': info['enc']})
    json.dump(res, sys.stdout, indent=1, ensure_ascii=True)

if __name__ == '__main__':
    main()
