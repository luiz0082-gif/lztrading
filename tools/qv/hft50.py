"""Gera QuatroVelas_HFT_FX_TESTE (mesma logica; inputs viram variaveis por caso) e roda casos x periodos numa so otimizacao na IC.
uso: hft50.py <fase> <arquivo_casos.json> <periodos ex. 0,1>"""
import re, os, sys, json, subprocess, glob, shutil, time
H = os.path.dirname(os.path.abspath(__file__)); R = os.path.dirname(os.path.dirname(H))
D = os.path.expandvars(r'%APPDATA%\MetaQuotes\Terminal\010E047102812FC0C18890992854220E')
EXE = r'C:\Program Files\MetaTrader 5 IC Markets Global'
COMMON = os.path.expandvars(r'%APPDATA%\MetaQuotes\Terminal\Common\Files')
PER = [('2026.10.28', '2026.11.11'), ('2026.11.11', '2026.11.26'), ('2026.10.14', '2026.10.28')]   # B, A, C


def build(cases):
    s = open(R + '/MQL5/Experts/QuatroVelas_HFT_FX/QuatroVelas_HFT_FX.mq5', newline='').read().replace('\r\n', '\n')
    s = s.replace('#define EA_NAME "QuatroVelas_HFT_FX"', '#define EA_NAME "QuatroVelas_HFT_FX_TESTE"')
    s = re.sub(r'^input group .*$', '', s, flags=re.M)
    s = s.replace('_Period', 'g_tf')
    names = re.findall(r'^input (\w+)\s+(Inp\w+)', s, re.M)
    s = re.sub(r'^input (\w+\s+Inp\w+)', r'\1', s, flags=re.M)
    setters = ''
    for t, n in names:
        conv = {'bool': '(v=="true")', 'int': '(int)StringToInteger(v)', 'long': 'StringToInteger(v)', 'double': 'StringToDouble(v)'}[t]
        setters += f'   if(k=="{n}") {{ {n}={conv}; return true; }}\n'
    arr = ',\n'.join('"' + ';'.join(f'{k}={v}' for k, v in {**{'InpShowPanel': 'false', 'InpCsv': 'false', 'InpUseDailyLoss': 'false'}, **c}.items()) + '"' for c in cases)
    head = f'''input int XCase = 1;
input int XPer = 0;
ENUM_TIMEFRAMES g_tf = PERIOD_M1;
datetime g_w0 = 0, g_w1 = 0; int g_maxPos = 0; bool g_stopSent = false;
string g_cases[] = {{{arr}}};
'''
    s = s.replace('#define QV_COUNT 4', head.rstrip('\n') + '\n#define QV_COUNT 4', 1)
    s = s.replace('int OnInit()\n  {\n', f'''bool XSet(const string k, const string v)
  {{
   if(k=="TF") {{ g_tf = v=="5" ? PERIOD_M5 : v=="15" ? PERIOD_M15 : v=="2" ? PERIOD_M2 : PERIOD_M1; return true; }}
{setters}   return false;
  }}

int OnInit()
  {{
   if(XCase < 1 || XCase > ArraySize(g_cases)) return INIT_PARAMETERS_INCORRECT;
   string kv[]; int nk = StringSplit(g_cases[XCase-1], ';', kv);
   for(int q = 0; q < nk; q++) {{ string a[]; if(StringSplit(kv[q], '=', a) != 2 || !XSet(a[0], a[1])) return INIT_PARAMETERS_INCORRECT; }}
   g_w0 = XPer==0 ? D'{PER[0][0]}' : XPer==1 ? D'{PER[1][0]}' : D'{PER[2][0]}';
   g_w1 = XPer==0 ? D'{PER[0][1]}' : XPer==1 ? D'{PER[1][1]}' : D'{PER[2][1]}';
''', 1)
    a = 'void OnTick() {'
    assert s.count(a) == 1
    s = s.replace(a, '''double OnTester()
  {
   double eot = 0; int neot = 0, win = 0, outs = 0;
   if(HistorySelect(0, TimeCurrent() + 86400))
      for(int i = HistoryDealsTotal() - 1; i >= 0; i--)
        {
         ulong d = HistoryDealGetTicket(i); if(HistoryDealGetInteger(d, DEAL_ENTRY) != DEAL_ENTRY_OUT) continue;
         double p = HistoryDealGetDouble(d, DEAL_PROFIT); outs++; if(p > 0) win++;
         if(StringFind(HistoryDealGetString(d, DEAL_COMMENT), "end of test") >= 0) { eot += p; neot++; }
        }
   int h = FileOpen(StringFormat("QVH50_%d_%d.txt", XCase, XPer), FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON);
   if(h != INVALID_HANDLE)
     {
      FileWriteString(h, StringFormat("%d;%d;%.2f;%.0f;%.3f;%.2f;%d;%d;%.2f;%d;%.2f", XCase, XPer, TesterStatistics(STAT_PROFIT), TesterStatistics(STAT_TRADES),
         TesterStatistics(STAT_PROFIT_FACTOR), TesterStatistics(STAT_EQUITY_DDREL_PERCENT), win, neot, eot, g_maxPos, TesterStatistics(STAT_MAX_LOSSTRADE)));
      FileClose(h);
     }
   return TesterStatistics(STAT_PROFIT);
  }

void OnTick() {
   if(TimeCurrent() < g_w0 || g_stopSent) return;
   if(TimeCurrent() >= g_w1) { g_stopSent = true; TesterStop(); return; }
   g_maxPos = MathMax(g_maxPos, PositionsTotal());''', 1)
    s = s.replace('void OnTimer()\n  {\n', 'void OnTimer()\n  {\n   if(TimeCurrent() < g_w0 || g_stopSent) return;\n', 1)
    dd = D + r'\MQL5\Experts\QuatroVelas_HFT_FX'
    f = dd + r'\QuatroVelas_HFT_FX_TESTE.mq5'
    open(f, 'w', newline='').write(s.replace('\n', '\r\n'))
    log = os.path.expandvars(r'%TEMP%\qvh50.log')
    subprocess.run(f'"{EXE}\\MetaEditor64.exe" /compile:"{f}" /log:"{log}"')
    t = open(log, encoding='utf-16').read()
    print([x for x in t.split('\n') if 'error' in x or 'warning' in x or 'Result' in x][-6:])
    assert '0 errors' in t


def ps(c): return subprocess.run(['powershell', '-NoProfile', '-Command', c], capture_output=True, text=True).stdout.strip()


def main():
    fase, cf, pers = sys.argv[1], sys.argv[2], [int(x) for x in sys.argv[3].split(',')]
    cases = json.load(open(cf)); build([c['p'] for c in cases])
    if '--build' in sys.argv: return
    out = os.path.join(H, 'hftfx'); os.makedirs(out, exist_ok=True)
    for f in glob.glob(COMMON + r'\QVH50_*.txt'): os.remove(f)
    print(ps(f"$p=Get-Process terminal64 -EA SilentlyContinue|?{{$_.Path -eq '{EXE}\\terminal64.exe'}}; if($p){{[void]$p.CloseMainWindow(); $p.WaitForExit(90000)}}else{{'nao estava aberta'}}"))
    assert not ps(f"Get-Process terminal64 -EA SilentlyContinue|?{{$_.Path -eq '{EXE}\\terminal64.exe'}}|select -Expand Id")
    time.sleep(3)
    lo, hi = min(pers), max(pers)
    open(D + r'\MQL5\Profiles\Tester\qvh50.set', 'w', encoding='utf-16').write(f'XCase=1||1||1||{len(cases)}||Y\n' + (f'XPer={lo}\n' if lo == hi else f'XPer={lo}||{lo}||1||{hi}||Y\n'))
    rep = 'qvh50_' + fase
    ini = os.path.expandvars(r'%TEMP%\qvh50.ini')
    frm = min(PER[p][0] for p in pers)
    open(ini, 'w', encoding='utf-16').write(f'[Tester]\nExpert=QuatroVelas_HFT_FX\\QuatroVelas_HFT_FX_TESTE.ex5\nExpertParameters=qvh50.set\nSymbol=XAUUSD\nPeriod=M1\nModel=4\nExecutionMode=130\nOptimization=1\nOptimizationCriterion=0\nFromDate={frm}\nToDate=2026.11.26\nForwardMode=0\nDeposit=10000\nCurrency=USD\nLeverage=500\nUseLocal=1\nUseRemote=0\nUseCloud=0\nVisual=0\nReport={rep}\nReplaceReport=1\nShutdownTerminal=1\n')
    t = time.time()
    q = subprocess.Popen([EXE + r'\terminal64.exe', '/config:' + ini], creationflags=0x00000008)
    try: q.wait(5400)
    except subprocess.TimeoutExpired: print('TEMPO'); return
    print('min', (time.time() - t) / 60)
    for f in glob.glob(D + rf'\{rep}*') + glob.glob(D + r'\Tester\cache\QuatroVelas_HFT_FX_TESTE*'): shutil.copy(f, out)
    rows = [open(f).read().strip() for f in glob.glob(COMMON + r'\QVH50_*.txt')]
    open(os.path.join(out, rep + '.csv'), 'w').write('case;per;profit;trades;pf;dd;win;neot;eot;maxpos;maxloss\n' + '\n'.join(rows))
    shutil.copy(D + r'\MQL5\Experts\QuatroVelas_HFT_FX\QuatroVelas_HFT_FX_TESTE.mq5', os.path.join(out, rep + '.mq5'))
    print('linhas', len(rows), 'esperado', len(cases) * len(pers))
    subprocess.Popen([EXE + r'\terminal64.exe'], creationflags=0x00000008); print('IC reaberta')
    os.remove(ini); os.remove(D + r'\MQL5\Profiles\Tester\qvh50.set')


main()
