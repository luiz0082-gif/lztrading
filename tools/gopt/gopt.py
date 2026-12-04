"""Busca de combinacoes (todas as variaveis juntas) com o testador do MT5.

Cria uma copia _GOPT do EA: os inputs viram variaveis; cada passagem le o caso XCase do arquivo
Common\\Files\\GOPT_<tag>_cases.txt (uma linha = k=v|k=v...) e roda so a janela XPer.
Cada passagem grava Common\\Files\\GOPT_<tag>_<caso>_<janela>.txt (resultado parcial nunca se perde).

uso:
  gopt.py build <term> <ea_rel> <tag> <janelas>      ex.: janelas = 2026.11.02-2026.11.11,2026.11.16-2026.11.26
  gopt.py run   <term> <tag> <simbolo> <tf> <pers ex 0,1> <timeout_min> [casos.txt]
  gopt.py open  <term>
"""
import os, re, sys, glob, shutil, subprocess, time, json

AP = os.path.expandvars(r'%APPDATA%\MetaQuotes\Terminal')
COMMON = AP + r'\Common\Files'
HERE = os.path.dirname(os.path.abspath(__file__))
TERM = {
    'ic': ('010E047102812FC0C18890992854220E', r'C:\Program Files\MetaTrader 5 IC Markets Global'),
    'clear': ('698B86206820B42976F30D28CAC50412', r'C:\Program Files\Clear Investimentos MT5 Terminal'),
    # icq: copia portatil isolada do IC (nao mexe no terminal aberto do usuario)
    'icq': (r'C:\IC_QFX_Tester', r'C:\IC_QFX_Tester'),
    # clq: copia portatil isolada da Clear (28/11; sem graficos/EAs; nao fecha a Clear do usuario)
    'clq': (r'C:\Clear_GOPT', r'C:\Clear_GOPT'),
}
# ic: atraso 130 ms (igual aos testes anteriores), US$ 10 mil 1:500; clear: sem atraso, R$ 100 mil
ENV = {'icq': (130, 'Deposit=10000|Currency=USD|Leverage=500|'), 'ic': (130, 'Deposit=10000|Currency=USD|Leverage=500|'), 'clear': (10, 'Deposit=100000|Currency=BRL|Leverage=100|'), 'clq': (10, 'Deposit=100000|Currency=BRL|Leverage=100|')}
CONV = {'bool': '(v=="true")', 'int': '(int)StringToInteger(v)', 'uint': '(uint)StringToInteger(v)', 'long': 'StringToInteger(v)',
        'ulong': '(ulong)StringToInteger(v)', 'double': 'StringToDouble(v)', 'string': 'v', 'datetime': 'StringToTime(v)'}


def ps(c): return subprocess.run(['powershell', '-NoProfile', '-Command', c], capture_output=True, text=True).stdout.strip()


def tdir(term): return os.path.join(AP, TERM[term][0])


def pflag(term): return ['/portable'] if os.path.isabs(TERM[term][0]) else []


def inputs_of(src):
    """[(tipo, nome, valor_padrao)] dos inputs do fonte."""
    return [(t, n, v.strip()) for t, n, v in re.findall(r'^\s*s?input\s+([\w:]+)\s+(\w+)\s*=\s*("[^"]*"|[^;]+);', src, re.M)]


def build(term, ea_rel, tag, wins):
    d = tdir(term) + r'\MQL5\Experts'
    srcf = os.path.join(d, ea_rel)
    s = open(srcf, encoding='utf-8', errors='ignore', newline='').read().replace('\r\n', '\n')
    ins = inputs_of(s)
    s = re.sub(r'^\s*s?input\s+group\s.*$', '', s, flags=re.M)
    s = re.sub(r'^(\s*)s?input\s+([\w:]+\s+\w+\s*=)', r'\1\2', s, flags=re.M)
    set_lines = ''
    for t, n, _ in ins:
        conv = CONV.get(t, f'({t})StringToInteger(v)')
        set_lines += f'   if(k=="{n}") {{ {n}={conv}; return true; }}\n'
    w0 = ','.join(f"D'{a}'" for a, b in wins); w1 = ','.join(f"D'{b}'" for a, b in wins)
    head = f'''
input int XCase = 1;
input int XPer = 0;
#define GX_B3 {os.environ.get('GOPT_B3', '1')}
#define GX_BIG {os.environ.get('GOPT_BIG', '1000')}   // R$ por contrato numa unica operacao = preco impossivel
datetime gx_W0[] = {{{w0}}};
datetime gx_W1[] = {{{w1}}};
datetime gx_w0 = 0, gx_w1 = 0; bool gx_stop = false; int gx_maxPos = 0; double gx_peak = 0, gx_dd = 0, gx_minFloat = 0;
bool XSet(const string k, const string v)
  {{
{set_lines}   return false;
  }}
bool XLoad()
  {{
   if(XPer < 0 || XPer >= ArraySize(gx_W0)) return false;
   gx_w0 = gx_W0[XPer]; gx_w1 = gx_W1[XPer];
   int h = FileOpen("GOPT_{tag}_cases.txt", FILE_READ | FILE_SHARE_READ | FILE_TXT | FILE_ANSI | FILE_COMMON);
   for(int r = 0; h == INVALID_HANDLE && r < 50; r++) {{ Sleep(100); h = FileOpen("GOPT_{tag}_cases.txt", FILE_READ | FILE_SHARE_READ | FILE_TXT | FILE_ANSI | FILE_COMMON); }}
   if(h == INVALID_HANDLE) {{ Print("GOPT sem arquivo de casos ", GetLastError()); return false; }}
   string line = "";
   for(int i = 1; i <= XCase && !FileIsEnding(h); i++) line = FileReadString(h);
   FileClose(h);
   if(StringLen(line) < 3) {{ Print("GOPT caso vazio ", XCase); return false; }}
   string kv[]; int nk = StringSplit(line, '|', kv);
   for(int q = 0; q < nk; q++)
     {{
      int e = StringFind(kv[q], "="); if(e < 1) return false;
      if(!XSet(StringSubstr(kv[q], 0, e), StringSubstr(kv[q], e + 1))) {{ Print("GOPT input desconhecido ", kv[q]); return false; }}
     }}
   return true;
  }}
bool XGate()
  {{
   if(gx_stop) return true;
   datetime t = TimeCurrent();
   if(t < gx_w0) return true;
   if(t >= gx_w1) {{ gx_stop = true; TesterStop(); return true; }}
   gx_maxPos = MathMax(gx_maxPos, PositionsTotal());
   double eq = AccountInfoDouble(ACCOUNT_EQUITY), bal = AccountInfoDouble(ACCOUNT_BALANCE);
   if(eq > gx_peak) gx_peak = eq;
   if(gx_peak - eq > gx_dd) gx_dd = gx_peak - eq;
   if(eq - bal < gx_minFloat) gx_minFloat = eq - bal;
   return false;
  }}
double OnTester()
  {{
   double eot = 0, comm = 0, vol = 0, closed = 0, big = 0; int neot = 0, outs = 0, win = 0, nbig = 0;
   double day[]; ArrayResize(day, 0); long dkey[]; ArrayResize(dkey, 0);
   if(HistorySelect(0, TimeCurrent() + 86400))
      for(int i = 0; i < HistoryDealsTotal(); i++)
        {{
         ulong d = HistoryDealGetTicket(i);
         long typ = HistoryDealGetInteger(d, DEAL_TYPE); if(typ != DEAL_TYPE_BUY && typ != DEAL_TYPE_SELL) continue;
         double p = HistoryDealGetDouble(d, DEAL_PROFIT), c = HistoryDealGetDouble(d, DEAL_COMMISSION) + HistoryDealGetDouble(d, DEAL_SWAP);
         comm += c; vol += HistoryDealGetDouble(d, DEAL_VOLUME);
         long k = (long)HistoryDealGetInteger(d, DEAL_TIME) / 86400; int j = ArraySize(dkey) - 1;
         if(j < 0 || dkey[j] != k) {{ j++; ArrayResize(dkey, j + 1); ArrayResize(day, j + 1); dkey[j] = k; day[j] = 0; }}
         day[j] += p + c;
         if(HistoryDealGetInteger(d, DEAL_ENTRY) != DEAL_ENTRY_OUT) continue;
         outs++; if(p > 0) win++;
         {{ double dv = HistoryDealGetDouble(d, DEAL_VOLUME); MqlDateTime tq; TimeToStruct((datetime)HistoryDealGetInteger(d, DEAL_TIME), tq); int hm = tq.hour * 60 + tq.min;
           if((dv > 0 && MathAbs(p) / dv > GX_BIG) || (GX_B3 && (hm < 9 * 60 || hm >= 18 * 60 + 20))) {{ big += p; nbig++; }} }}   // op suspeita: preco impossivel ou fora do pregao
         if(StringFind(HistoryDealGetString(d, DEAL_COMMENT), "end of test") >= 0) {{ eot += p; neot++; }} else closed += p;
        }}
   int neg = 0; double worst = 0;
   for(int j = 0; j < ArraySize(day); j++) {{ if(day[j] < 0) neg++; if(day[j] < worst) worst = day[j]; }}
   int h = FileOpen(StringFormat("GOPT_{tag}_%d_%d.txt", XCase, XPer), FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON);
   if(h != INVALID_HANDLE)
     {{
      FileWriteString(h, StringFormat("%d;%d;%.2f;%d;%d;%.3f;%.2f;%.2f;%.2f;%d;%.2f;%.2f;%.2f;%d;%d;%d;%.2f;%.2f;%d",
         XCase, XPer, TesterStatistics(STAT_PROFIT), outs, win, TesterStatistics(STAT_PROFIT_FACTOR), gx_dd, gx_minFloat,
         eot, neot, closed, comm, vol, gx_maxPos, ArraySize(day), neg, worst, big, nbig));
      FileClose(h);
     }}
   return TesterStatistics(STAT_PROFIT);
  }}
'''
    # cabecalho antes do primeiro handler; injecoes no inicio dos handlers
    m = re.search(r'^(int|void)\s+On(Init|Tick|Timer|Deinit|TradeTransaction|ChartEvent)\s*\(', s, re.M)
    s = s[:m.start()] + head + '\n' + s[m.start():]
    def inject(name, code, must):
        nonlocal s
        mm = re.search(r'^(int|void)\s+' + name + r'\s*\(\s*(void)?\s*\)\s*\{', s, re.M)
        if not mm:
            assert not must, name; return
        s = s[:mm.end()] + code + s[mm.end():]
    inject('OnInit', ' if(!XLoad()) return INIT_PARAMETERS_INCORRECT; ', True)
    inject('OnTick', ' if(XGate()) return; ', True)
    inject('OnTimer', ' if(gx_stop || TimeCurrent() < gx_w0) return; ', False)
    assert 'double OnTester' in s and s.count('double OnTester') == 1, 'EA ja tem OnTester'
    name = os.path.splitext(ea_rel)[0] + '_GOPT'
    out = os.path.join(d, name + '.mq5')
    open(out, 'w', encoding='utf-8', newline='').write(s.replace('\n', '\r\n'))
    log = os.path.expandvars(rf'%TEMP%\gopt_{tag}.log')
    subprocess.run(f'"{TERM[term][1]}\\MetaEditor64.exe" {"/portable " if pflag(term) else ""}/compile:"{out}" /log:"{log}"')
    t = open(log, encoding='utf-16').read()
    print([x for x in t.split('\n') if ' error' in x or 'Result' in x][-8:])
    assert ' 0 errors' in t or 'Result: 0 errors' in t, 'compilacao falhou'
    json.dump({'term': term, 'expert': name + '.ex5', 'wins': wins, 'inputs': ins}, open(os.path.join(HERE, f'{tag}.meta.json'), 'w'), indent=1)
    print('ok', out)


def close(term):
    exe = TERM[term][1] + r'\terminal64.exe'
    print(ps(f"$p=Get-Process terminal64 -EA SilentlyContinue|?{{$_.Path -eq '{exe}'}}; if($p){{[void]$p.CloseMainWindow(); 'fechou: '+$p.WaitForExit(120000)}}else{{'ja fechada'}}"))
    assert not ps(f"Get-Process terminal64 -EA SilentlyContinue|?{{$_.Path -eq '{exe}'}}|select -Expand Id"), 'terminal nao fechou'


def open_term(term):
    subprocess.Popen([TERM[term][1] + r'\terminal64.exe'], creationflags=0x00000008); print('reaberta', term)


def run(term, tag, sym, tf, pers, timeout_min, cases_file=None):
    meta = json.load(open(os.path.join(HERE, f'{tag}.meta.json')))
    cf = cases_file or os.path.join(HERE, f'{tag}_cases.txt')
    lines = [l for l in open(cf).read().split('\n') if l.strip()]
    shutil.copy(cf, COMMON + rf'\GOPT_{tag}_cases.txt')
    for f in glob.glob(COMMON + rf'\GOPT_{tag}_*_*.txt'): os.remove(f)
    close(term); time.sleep(3)
    d = tdir(term); lo, hi = min(pers), max(pers)
    # cache do tester: mesma copia + mesmo numero de passagens = le do cache e nao roda OnTester (sem resultado)
    out0 = os.path.join(HERE, tag, 'cache'); os.makedirs(out0, exist_ok=True)
    for f in glob.glob(d + r'\Tester\cache\\' + os.path.basename(meta['expert']).replace('.ex5', '') + '*'):
        shutil.move(f, os.path.join(out0, f'{int(time.time())}_' + os.path.basename(f)))
    st = (f'XCase=1||1||1||{len(lines)}||Y\n' if len(lines) > 1 else 'XCase=1\n') +(f'XPer={lo}\n' if lo == hi else f'XPer={lo}||{lo}||1||{hi}||Y\n')
    open(d + r'\MQL5\Profiles\Tester\gopt.set', 'w', encoding='utf-16').write(st)
    frm = min(meta['wins'][p][0] for p in pers); to = max(meta['wins'][p][1] for p in pers)
    # ToDate inclusivo no MT5: usa o dia da janela final (a copia para sozinha no fim da janela)
    rep = f'gopt_{tag}_{"".join(map(str, pers))}'
    ini = os.path.expandvars(rf'%TEMP%\gopt_{tag}.ini')
    exp = meta['expert'].replace('/', '\\')
    open(ini, 'w', encoding='utf-16').write(f'[Tester]\nExpert={exp}\nExpertParameters=gopt.set\nSymbol={sym}\nPeriod={tf}\nModel=4\nExecutionMode={os.environ.get("GOPT_DELAY", ENV[term][0])}\n'
        f'Optimization=1\nOptimizationCriterion=0\nFromDate={frm}\nToDate={to}\nForwardMode=0\n' + os.environ.get('GOPT_ENV', ENV[term][1]).replace('|', '\n') + f'UseLocal=1\nUseRemote=0\nUseCloud=0\nVisual=0\n'
        f'Report={rep}\nReplaceReport=1\nShutdownTerminal=1\n')
    t0 = time.time()
    aff = os.environ.get('GOPT_AFFINITY')   # 30/11: abre o tester ja limitado a esses nucleos (menos agentes/memoria)
    if aff:
        q = subprocess.Popen('cmd /c start "" /wait /belownormal /affinity ' + aff + ' "' + os.path.join(TERM[term][1], 'terminal64.exe') + '" ' + ' '.join(pflag(term)) + ' "/config:' + ini + '"', creationflags=0x00000008)
    else:
        q = subprocess.Popen([TERM[term][1] + r'\terminal64.exe', *pflag(term), '/config:' + ini], creationflags=0x00000008)
    try: q.wait(timeout_min * 60); ok = True
    except subprocess.TimeoutExpired: ok = False
    out = os.path.join(HERE, tag); os.makedirs(out, exist_ok=True)
    rows = []
    for f in glob.glob(COMMON + rf'\GOPT_{tag}_*_*.txt'):
        if f.endswith('_cases.txt'): continue
        rows.append(open(f).read().strip())
    hdr = 'case;per;profit;outs;win;pf;dd;minfloat;eot;neot;closed;comm;vol;maxpos;days;negdays;worstday;big;nbig'
    open(os.path.join(out, rep + '.csv'), 'w').write(hdr + '\n' + '\n'.join(sorted(rows, key=lambda r: [int(x) for x in r.split(';')[:2]])))
    shutil.copy(cf, os.path.join(out, rep + '_cases.txt'))
    for f in glob.glob(d + rf'\{rep}*'): shutil.copy(f, out)
    print(f'{rep}: {"terminou" if ok else "TEMPO ESGOTADO"} em {(time.time() - t0) / 60:.1f} min, linhas {len(rows)} de {len(lines) * (hi - lo + 1)}')
    if not ok:   # para o teste e deixa a plataforma fechada; resultados parciais ja salvos
        close(term)
    os.remove(ini)
    return ok


if __name__ == '__main__':
    a = sys.argv[1:]
    if a[0] == 'build': build(a[1], a[2], a[3], [tuple(w.split('-')) for w in a[4].split(',')])
    elif a[0] == 'run': run(a[1], a[2], a[3], a[4], [int(x) for x in a[5].split(',')], float(a[6]), a[7] if len(a) > 7 else None)
    elif a[0] == 'open': open_term(a[1])
    elif a[0] == 'close': close(a[1])
