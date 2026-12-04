"""Bancada generica de busca (Clear, WIN) para os EAs de 26-27/11: phb, sgw, qfx, pab.
Usa gopt.py (copia _GOPT, casos em arquivo). Espacos de busca em SPECS; so inputs que o EA tem.
  lab.py sample <tag> <n> <seed>                 -> <tag>_s1.txt (caso 1 = padrao do EA)
  lab.py run <tag> <arq> <pers> <timeout> <saida.csv>
  lab.py rank <tag> <csvs> <arq> <top> [<saida>]  (ordena: janelas negativas, lucro/max(300,-pior dia); min ops)
  lab.py mutate <tag> <arq> <ids> <n> <seed> <saida>
  lab.py single <tag> <arq> <nomes> <per> <de> <ate> <prefixo> [tf]   (teste individual + relatorio HTML salvo)
  lab.py presets <tag> <arq> <nomes> <linhas> <magic0> <prefixo>  (exatamente os valores testados; painel volta ao padrao)"""
import os, sys, json, random, csv, collections, re, html, glob, shutil, subprocess, time
import gopt as G
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from campaign_journal import Journal
import research_memory as RM
H = os.path.dirname(os.path.abspath(__file__))
T, F = 'true', 'false'
SYM = os.environ.get('LAB_SYM', 'WINZ26_R')   # 27/11: WINZ26 da base da Clear tem ticks gerados (~54 mudancas/s uniformes)
TRM = os.environ.get('LAB_TERM', 'clq')   # 28/11: padrao = copia isolada da Clear
EXP = G.tdir(TRM) + r'\MQL5\Experts'

SPECS = {
    'phb': dict(
        fixed=dict(InpDrawArrows=F, InpShowPanel=F, InpHistBars=50, InpUseTime=T, InpRecoveryIgnoreTime=F),
        live=dict(InpDrawArrows=T, InpShowPanel=T, InpHistBars=1000),
        sp={'InpStopLoss': [50, 100, 150, 250, 400], 'InpTakeProfit': [50, 100, 150, 200, 300, 500],
            'InpUseRecovery': [T, F], 'InpRecoverBaseProfit': [T, F], 'InpMaxLevels': [1, 2, 3, 5], 'InpMaxLot': [1, 2, 3, 5, 10],
            'InpUseProtection': [T, F], 'InpProtectRecovery': [T, F], 'InpBETrigger': [20, 30, 50, 80, 120], 'InpBEProtect': [0, 5, 10, 20],
            'InpTrailStep': [5, 10, 15, 30], 'InpEMAPeriod': [5, 9, 13, 21], 'InpSMA1Period': [10, 20, 34], 'InpSMA2Period': [50, 100, 200],
            'InpVolPeriod': [10, 20, 40], 'InpVolMult': [1.0, 1.2, 1.5, 2.0, 3.0],
            'Start': [(9, 5), (9, 15), (9, 30), (10, 0)], 'End': [(12, 0), (16, 0), (17, 0)], 'InpMaxSpread': [0, 20]},
        pairs={'Start': ('InpStartHour', 'InpStartMin'), 'End': ('InpEndHour', 'InpEndMin')}),
    'sgw': dict(
        fixed={}, live={},
        sp={'InpDistancePoints': [30, 50, 75, 100, 150, 200, 300], 'InpInitialSLPoints': [50, 100, 150, 200, 300, 500],
            'InpTrailingStep': [10, 20, 30, 50, 80, 120], 'InpMaxLossBRL': [0, 20, 40, 80, 150], 'InpDailyTargetBRL': [0, 50, 100, 200, 400],
            'Start': [(9, 5), (9, 30), (10, 0)], 'End': [(12, 0), (16, 0), (17, 0)]},
        pairs={'Start': ('InpStartHour', 'InpStartMin'), 'End': ('InpEndHour', 'InpEndMin')}),
    'qfx': dict(
        fixed=dict(InpPanelEnabled=F, InpCsvTelemetryEnabled=F, InpUseHardBrokerTP=F, InpUseHardBrokerSL=F, InpTakeProfitMoney=0, InpMaxLossMoney=0,
                   InpEnablePartialTP=F, InpMaxPositions=1, InpContracts=1),
        live=dict(InpPanelEnabled=T, InpCsvTelemetryEnabled=T),
        sp={'InpMinEntryCooldownMs': [0, 500, 2000, 10000], 'InpTakeProfitPoints': [30, 50, 85, 120, 200], 'InpEarlyLockTriggerPts': [10, 20, 30],
            'InpProfitLockTriggerPts': [25, 35, 50, 80], 'InpProfitLockMaxPullbackPts': [5, 10, 15, 25], 'InpCostBufferPoints': [5, 10, 15],
            'InpExitOnFlowReversal': [T, F], 'InpExitOnAccelLoss': [T, F], 'InpEnableThesisInvalidation': [T, F], 'InpThesisInvalidGraceMs': [500, 1500, 3000],
            'InpInvalidationMinAdvPts': [10, 15, 25, 40], 'InpStructureBreakBufferPts': [10, 15, 30], 'InpStagnationSeconds': [0, 20, 45, 90],
            'InpMaxLossPoints': [0, 50, 100, 200], 'InpMaxHoldTimeSeconds': [0, 60, 180, 600], 'InpFastWindowMs': [400, 800, 1500],
            'InpSlowWindowMs': [2000, 3000, 6000], 'InpMinVelocityPtsSec': [10, 25, 40], 'InpMinAccelPtsSec2': [8, 18, 30], 'InpMinTradeFreqPerSec': [3, 6, 10],
            'InpMinDeltaImbalance': [0.25, 0.38, 0.5], 'InpAbsorptionVolMultiplier': [1.5, 2.0, 3.0], 'InpMinAbsorptionContracts': [10, 15, 30],
            'InpStructureLookbackTicks': [100, 200, 400], 'InpSweepMaxOvershootPts': [20, 30, 50], 'InpMaxExtensionPoints': [60, 110, 200],
            'InpMinScoreToEnter': [55, 62, 68, 75, 82], 'InpEnableS1_Acceleration': [T, F], 'InpEnableS2_MicroTrend': [T, F], 'InpEnableS3_Breakout': [T, F],
            'InpEnableS4_LiquiditySweep': [T, F], 'InpEnableS5_Absorption': [T, F], 'InpEnableS6_ShortReversal': [T, F], 'InpEnableS7_FlowImbalance': [T, F],
            'InpEnableAdaptiveWeights': [T, F], 'InpDailyLossLimitMoney': [0, 150, 300, 600], 'InpDailyProfitTargetMoney': [0, 300, 600],
            'InpMaxConsecutiveLosses': [0, 3, 4, 6], 'InpLossStreakPauseMinutes': [5, 10, 30], 'InpStartTime': ['09:05', '09:15', '09:30'],
            'InpEndNewEntriesTime': ['12:00', '16:00', '17:15'], 'InpMaxSpreadPoints': [15, 30]}),
}

PA = dict(
    enums={'InpTFTendencia': {'PERIOD_M5': '5', 'PERIOD_M15': '15', 'PERIOD_M30': '30', 'PERIOD_H1': '16385'},
           'InpModoLote': {'MODO_RISCO_DEFINE_LOTE': '0', 'MODO_LOTE_FIXO_STOP_EST': '1', 'MODO_LOTE_FIXO_STOP_MONEY': '2'}},
    fixed=dict(InpMostrarPainel=F, InpLogDiagnostico=F, InpLogFunilCadaVela=F, InpLogPersistente=F, InpContratos=1),
    live=dict(InpMostrarPainel=T, InpLogDiagnostico=T, InpLogFunilCadaVela=T, InpLogPersistente=T),
    sp={'InpTFTendencia': [5, 15, 30, 16385], 'InpPeriodoMM': [10, 20, 50], 'InpBarrasInclinacao': [3, 5, 10], 'InpInclinacaoMinATR': [0.05, 0.1, 0.2],
        'InpZonaPullbackATR': [0.3, 0.6, 1.0], 'InpPeriodoER': [10, 20, 40], 'InpERMinimo': [0.15, 0.22, 0.28, 0.35], 'InpATRMinimoRatio': [0.4, 0.6, 0.8],
        'InpATRMaximoRatio': [1.8, 2.5, 4.0], 'InpSombraMinRatio': [0.35, 0.5, 0.65], 'InpCorpoMaxRatio': [0.25, 0.35, 0.5], 'InpSombraOpostaMaxRatio': [0.15, 0.25, 0.4],
        'InpVelaMinATR': [0.2, 0.35, 0.5], 'InpVelaMaxATR': [1.5, 2.2, 3.5], 'InpJanelaSetupVelas': [1, 2, 3, 5], 'InpModoLote': [1, 2],
        'InpUsarStopLoss': [F, T], 'InpRiscoMoney': [50, 100, 200], 'InpAlvoMoney': [10, 16, 24, 40, 60], 'InpBreakevenMoney': [6, 10, 16],
        'InpBreakevenTravaMoney': [0, 2, 4], 'InpUsarTrailing': [T, F], 'InpTrailingStartMoney': [10, 18, 30], 'InpTrailingDistMoney': [5, 9, 15],
        'InpTrailingPassoMoney': [2, 3, 5], 'InpDeixarCorrerAposAlvo': [T, F], 'InpUsarTimeStop': [T, F], 'InpTimeStopVelas': [5, 8, 15],
        'InpTimeStopProgressoMin': [0.15, 0.25, 0.4], 'InpMetaGanhoDiaMoney': [0, 100, 150, 300], 'InpLimitePerdaDiaMoney': [0, 100, 200],
        'InpMaxOperacoesDia': [3, 6, 10, 20], 'InpMaxPerdasSeguidas': [2, 3, 5], 'InpCooldownSegundos': [0, 120, 300, 600],
        'InpMaxEntryDriftATR': [0.15, 0.25, 0.4], 'InpSpreadMaxPctStop': [12, 25], 'InpCustoMaxPctRisco': [20, 40],
        'Start': [(9, 5), (9, 30), (10, 0)], 'End': [(12, 0), (16, 0), (17, 0)], 'InpMinutosAntesFimSemNovas': [0, 30]},
    pairs={'Start': ('InpHoraInicio', 'InpMinutoInicio'), 'End': ('InpHoraFim', 'InpMinutoFim')})
SPECS['pam1'] = PA; SPECS['pam5'] = dict(PA, gtag='pam1')   # mesma copia _GOPT (le GOPT_pam1_cases.txt)


def meta(tag): return json.load(open(os.path.join(H, f'{tag}.meta.json')))


def base(tag):
    b = {}
    for t, n, v in meta(tag)['inputs']:
        if t == 'color': continue
        b[n] = SPECS[tag].get('enums', {}).get(n, {}).get(v, v.strip('"'))
    b.update({k: str(v) for k, v in SPECS[tag]['fixed'].items()}); return b


def expand(tag, g):
    c = base(tag); pr = SPECS[tag].get('pairs', {})
    for k, v in g.items():
        if k in pr: c[pr[k][0]], c[pr[k][1]] = str(v[0]), str(v[1])
        else: c[k] = str(v)
    fx = SPECS[tag].get('fix')
    return fx(c) if fx else c


def genes(tag, c):
    g = {}; pr = SPECS[tag].get('pairs', {})
    for k, vals in SPECS[tag]['sp'].items():
        if k in pr: g[k] = (int(c[pr[k][0]]), int(c[pr[k][1]]))
        else:
            cand = [v for v in vals if str(v) == c[k]]; g[k] = cand[0] if cand else vals[0]
    return g


def line(c): return '|'.join(f'{k}={v}' for k, v in c.items())
def parse(l): return dict(x.split('=', 1) for x in l.split('|'))
def lines(f): return [l for l in open(f).read().split('\n') if l.strip()]


def sample(tag, n, seed):
    random.seed(seed); sp = SPECS[tag]['sp']; out = [base(tag)]
    while len(out) < n: out.append(expand(tag, {k: random.choice(v) for k, v in sp.items()}))
    return out


def mutate(tag, c0, n, seed, rate=0.15):
    random.seed(seed); sp = SPECS[tag]['sp']; g0 = genes(tag, c0); out = []
    for _ in range(n):
        g = dict(g0)
        for k, v in sp.items():
            if random.random() < rate:
                i = v.index(g[k]) if g[k] in v else 0; g[k] = v[max(0, min(len(v) - 1, i + random.choice([-1, 1])))]
        out.append(expand(tag, g))
    return out


def load(csvs):
    R = collections.defaultdict(dict)
    for f in csvs:
        for r in csv.DictReader(open(f), delimiter=';'): R[int(r['case'])][int(r['per'])] = r
    return R


def rank(csvs, minops=0, expected_pers=None):
    """liquido = lucro - 'end of test' - ops suspeitas (preco impossivel/fora do pregao) - custo (LAB_COST R$ por contrato ida+volta).
    LAB_MINOPD = minimo de operacoes por dia (media nas janelas). LAB_PAYOFF=1 exige ganho medio >= perda media (aprox. via pf e acerto)."""
    cost = float(os.environ.get('LAB_COST', 0.5)); minopd = float(os.environ.get('LAB_MINOPD', 0)); payoff = os.environ.get('LAB_PAYOFF') == '1'
    R = load(csvs); pers = sorted(expected_pers if expected_pers is not None else {p for v in R.values() for p in v}); rows = []
    for c, d in R.items():
        if not set(pers)<=set(d): continue
        g = lambda p, k, dv=0.0: float(d[p].get(k) or dv)
        if os.environ.get('LAB_FX') == '1':   # forex/ouro: sem filtro de preco B3; posicao aberta no fim conta se for perda
            prof = [g(p, 'profit') - max(0.0, g(p, 'eot')) for p in pers]
        else:
            prof = [g(p, 'profit') - g(p, 'eot') - g(p, 'big') - cost * g(p, 'vol') / 2 for p in pers]
        worst = min(g(p, 'worstday') for p in pers)
        ops = sum(int(d[p]['outs']) for p in pers); days = sum(int(d[p]['days']) for p in pers)
        if ops < minops or (minopd and ops < minopd * max(1, days)): continue
        wr = sum(int(d[p]['win']) for p in pers) / max(1, ops)
        if payoff:
            pf = min(g(p, 'pf') for p in pers)
            if wr <= 0 or wr >= 1 or pf * (1 - wr) / wr < 1.0: continue   # ganho medio / perda media = pf*(1-acerto)/acerto
        rows.append(dict(neg=sum(x <= 0 for x in prof), score=sum(prof) / max(300, -worst), case=c, prof=prof, worst=worst, ops=ops,
                         wr=wr, mf=min(g(p, 'minfloat') for p in pers), opd=ops / max(1, days), nbig=sum(int(g(p, 'nbig')) for p in pers)))
    rows.sort(key=lambda r: (r['neg'], -r['score'])); return rows, pers


_JOURNALS={}
def journal(tag):
    if tag not in _JOURNALS:
        settings=json.loads(Path(os.environ["LAB_RESEARCH_MEMORY"]).read_text(encoding="utf-8-sig"))
        q=Journal(settings,os.environ["LAB_CAMPAIGN_OUTPUT"],"gopt")
        m=meta(tag)
        ex5=Path(G.tdir(TRM))/"MQL5"/"Experts"/m["expert"]
        if not G.pflag(TRM):raise RuntimeError("GOPT requires isolated portable terminal")
        sha=RM.digest(ex5)
        env=dict(x.split("=",1) for x in os.environ.get("GOPT_ENV",G.ENV[TRM][1]).split("|") if "=" in x)
        for i,w in enumerate(m["wins"]):
            if str(i) not in q.contexts:continue
            ctx=q.context(str(i),base(tag))
            expected={"ex5_hash":sha,"symbol":SYM,"timeframe":m.get("tf","M1"),"from":w[0],"to":w[1],
                      "deposit":float(env["Deposit"]),"currency":env["Currency"],"leverage":int(env["Leverage"]),
                      "delay":int(os.environ.get("GOPT_DELAY",G.ENV[TRM][0]))}
            for k,v in expected.items():
                if ctx[k]!=v:raise ValueError("GOPT identity mismatch: "+k)
        _JOURNALS[tag]=q
    return _JOURNALS[tag]

def run(tag, f, pers, tmo, out):
    """Consult persistent memory before the batch; archive every raw window result."""
    q=journal(tag)
    gt=SPECS[tag].get('gtag',tag)
    original=[parse(x) for x in lines(f)]
    if not original:return True
    requested=list(map(int,pers))
    if requested!=list(range(min(requested),max(requested)+1)):
        raise ValueError("GOPT requires contiguous period indices")
    batch=q.out/"gopt_batches"/(str(time.time_ns()))
    batch.mkdir(parents=True,exist_ok=False)
    records={}
    missing=[]
    for i,c in enumerate(original,1):
        for p in requested:
            r=q.reuse(str(p),c,"GOPT_SCREEN")
            if r is not None:records[i,p]=dict(r,case=str(i),per=str(p))
        if any((i,p) not in records for p in requested):missing.append(i)
    # Group by missing windows; use contiguous groups only, no rerunning cached periods.
    groups={}
    for i in missing:
        for p in requested:
            if (i,p) in records:continue
            groups.setdefault(p,[]).append(i)
    # Combine identical missing-case lists across adjacent windows to keep large batches.
    batches=[]
    for p,ids in sorted(groups.items()):
        if batches and batches[-1][1]==ids and p==batches[-1][0][-1]+1:batches[-1][0].append(p)
        else:batches.append(([p],ids))
    ok=True
    deadline=time.monotonic()+max(0,tmo)*60
    for j,(windows,ids) in enumerate(batches,1):
        folder=batch/str(j);folder.mkdir()
        cf=folder/"cases.txt"
        run_ids=ids if len(ids)>1 else ids*2
        cf.write_text("\n".join(line(original[i-1]) for i in run_ids)+"\n",encoding="utf-8")
        remaining=(deadline-time.monotonic()-130)/60
        if remaining<=0:
            ok=False
            for i in ids:
                for p in windows:q.record(str(p),original[i-1],"GOPT_SCREEN","PENDING",reason="Deadline budget")
            continue
        error=None
        try:
            success=G.run(TRM,gt,SYM,meta(tag).get("tf","M1"),windows,remaining,str(cf))
            ok=bool(success) and ok
        except Exception as e:
            error=str(e);ok=False
        rep=f'gopt_{gt}_{"".join(map(str,windows))}'
        raw=Path(H)/gt/(rep+".csv")
        archived=folder/"raw.csv"
        # Never read an old report after an exception.
        if error is None and raw.is_file():
            shutil.copy2(raw,archived)
            for artifact in (Path(H)/gt).glob(rep+"*"):
                if artifact.is_file():shutil.copy2(artifact,folder/artifact.name)
            with archived.open(newline="",encoding="utf-8-sig") as af:
                for r in csv.DictReader(af,delimiter=";"):
                    try: idx=int(r["case"]);p=int(r["per"])
                    except (ValueError,KeyError):continue
                    if idx<1 or idx>len(ids) or p not in windows:continue
                    i=ids[idx-1]
                    if (i,p) in records:continue
                    try:
                        import math
                        if any(not math.isfinite(float(r[k])) for k in ("profit","outs","pf","dd","vol","days","worstday")):continue
                    except (ValueError,KeyError):continue
                    records[i,p]=dict(r,case=str(i),per=str(p))
                    q.record(str(p),original[i-1],"GOPT_SCREEN","COMPLETED",r,archived)
        for i in ids:
            for p in windows:
                if (i,p) not in records:
                    q.record(str(p),original[i-1],"GOPT_SCREEN","MISSING",reason=error or "No valid result row")
                    ok=False
        q.export()
    fields="case;per;profit;outs;win;pf;dd;minfloat;eot;neot;closed;comm;vol;maxpos;days;negdays;worstday;big;nbig".split(";")
    with open(out,"w",newline="",encoding="utf-8") as of:
        wr=csv.DictWriter(of,fieldnames=fields,delimiter=";",extrasaction="ignore");wr.writeheader()
        for k in sorted(records):wr.writerow(records[k])
    q.export()
    return ok


def deals_of(htm):
    t = open(htm, encoding='utf-16').read(); d = []
    for r in re.findall(r'<tr[^>]*>(.*?)</tr>', t, re.S):
        c = [html.unescape(re.sub('<[^>]+>', '', x)).strip() for x in re.findall(r'<td[^>]*>(.*?)</td>', r, re.S)]
        if len(c) >= 13 and re.match(r'\d{4}\.\d\d\.\d\d', c[0]) and c[4] in ('in', 'out', 'in/out'): d.append(c)
    return d


def single(tag, f, nf, per, frm, to, pre, tf=None):
    L = lines(f); N = open(nf).read().split('\n'); m = meta(tag); tf = tf or m.get('tf', 'M1')
    d = G.tdir(TRM); out = os.path.join(H, tag, 'single'); os.makedirs(out, exist_ok=True)
    G.close(TRM); time.sleep(3); res = []
    for i, l in enumerate(L):
        open(G.COMMON + rf'\GOPT_{SPECS[tag].get("gtag", tag)}_cases.txt', 'w').write(l + '\n')
        open(os.path.join(d, 'MQL5', 'Profiles', 'Tester', 'gopt1.set'), 'w', encoding='utf-16').write(f'XCase=1\nXPer={per}\n')
        rep = f'{pre}_{N[i].replace(".", "_")}'; ini = os.path.expandvars(r'%TEMP%\lab1.ini')
        open(ini, 'w', encoding='utf-16').write('[Tester]\nExpert=' + m['expert'] + '\nExpertParameters=gopt1.set\nSymbol=' + SYM + '\nPeriod=' + tf + '\nModel=4\n'
            f'ExecutionMode={os.environ.get("GOPT_DELAY", 10)}\nOptimization=0\nFromDate={frm}\nToDate={to}\n' + os.environ.get('LAB_DEPOSIT', 'Deposit=100000|Currency=BRL|Leverage=100').replace('|', '\n') + f'\nVisual=0\nReport={rep}\nReplaceReport=1\nShutdownTerminal=1\n')
        subprocess.Popen([G.TERM[TRM][1] + r'\terminal64.exe', *G.pflag(TRM), '/config:' + ini]).wait(int(os.environ.get('LAB_WAIT', 900)))
        for g in glob.glob(os.path.join(d, rep + '*')): shutil.move(g, os.path.join(out, os.path.basename(g)))
        try: dl = deals_of(os.path.join(out, rep + '.htm'))
        except FileNotFoundError: print(N[i], 'SEM RELATORIO', flush=True); continue
        o = [x for x in dl if x[4] in ('out', 'in/out')]; pl = [float(x[10].replace(' ', '')) for x in o]
        day = collections.defaultdict(float)
        for x, p in zip(o, pl): day[x[0][:10]] += p
        g = sum(p for p in pl if p > 0); ls = -sum(p for p in pl if p < 0); mv = max([float(x[5]) for x in dl] or [0])
        ln = (f'{N[i]:12s} lucro {sum(pl):+8.0f} ops {len(pl):5d} acerto {sum(p > 0 for p in pl) / max(1, len(pl)):.0%} pf {g / max(1, ls):.2f} '
              f'pior op {min(pl or [0]):+6.0f} pior dia {min(day.values() or [0]):+6.0f} dias neg {sum(v < 0 for v in day.values())}/{len(day)} lote max {mv:g}')
        print(ln, flush=True); res.append(ln)
    open(os.path.join(out, pre + '_resumo.txt'), 'a').write('\n'.join(res) + '\n')


def presets(tag, f, nf, idx, magic0, pre, folder, magic_key):
    L = lines(f); N = open(nf).read().split('\n'); src = os.path.join(EXP, folder)
    code = {n: v.strip('"') for t, n, v in meta(tag)['inputs'] if t != 'color'}
    D = [G.tdir('clear') + r'\MQL5\Presets', G.tdir('clear') + r'\MQL5\Profiles\Tester', os.path.join(os.path.dirname(os.path.dirname(H)), 'MQL5', 'Experts', folder, 'presets')]
    live = {k: str(v) for k, v in SPECS[tag].get('live', {}).items()}
    for j, i in enumerate(idx):
        tested = parse(L[i - 1]); assert set(tested) <= set(code)
        v = {**{k: code[k] for k in code if k not in tested}, **tested, **live, magic_key: str(magic0 + j)}
        fname = f'{pre}_GOPT{j + 1}_{N[i - 1].replace(".", "_")}.set'
        for d in D:
            os.makedirs(d, exist_ok=True); q = os.path.join(d, fname)
            open(q, 'w', encoding='utf-16').write('\n'.join(f'{x}={y}' for x, y in v.items()) + '\n')
            back = parse_set(q); dif = {x for x in tested if back.get(x) != tested[x]}
            assert dif <= {magic_key, *live}, (q, dif)
        print('OK', fname, 'magic', magic0 + j, '| mudou so:', sorted(k for k in tested if v[k] != tested[k]))


def parse_set(q): return dict(l.split('=', 1) for l in open(q, encoding='utf-16').read().split('\n') if '=' in l)


def show(rows, pers, n, names=None):
    print(f'{len(rows)} casos completos em {pers}; positivos em todas: {sum(r["neg"] == 0 for r in rows)}')
    for r in rows[:n]:
        nm = (names[r['case'] - 1] if names else '')
        print(f'{nm:12s} caso {r["case"]:4d} | ' + ' / '.join(f'{x:+7.0f}' for x in r['prof']) + f' | pior dia {r["worst"]:+6.0f} | ops {r["ops"]:5d} ({r.get("opd", 0):.0f}/dia) acerto {r["wr"]:.0%} | suspeitas {r.get("nbig", 0)}')


if __name__ == '__main__':
    a = sys.argv[1:]; tag = a[1] if len(a) > 1 else None
    if a[0] == 'sample':
        out = os.path.join(H, f'{tag}_s1.txt'); open(out, 'w').write('\n'.join(line(c) for c in sample(tag, int(a[2]), int(a[3]))) + '\n'); print(out)
    elif a[0] == 'run': run(tag, a[2], [int(x) for x in a[3].split(',')], float(a[4]), a[5])
    elif a[0] == 'rank':
        rows, pers = rank(a[2].split(','), int(os.environ.get('MINOPS', 0)))
        nm = open(a[3] + '.names').read().split('\n') if os.path.exists(a[3] + '.names') else None
        show(rows, pers, int(a[4]), nm)
        if len(a) > 5:
            L = lines(a[3]); sel = [r['case'] for r in rows[:int(a[4])]]
            open(a[5], 'w').write('\n'.join(L[c - 1] for c in sel) + '\n')
            open(a[5] + '.names', 'w').write('\n'.join((nm[c - 1] if nm else f'c{c}') for c in sel))
    elif a[0] == 'mutate':
        L = lines(a[2]); nm = open(a[2] + '.names').read().split('\n') if os.path.exists(a[2] + '.names') else [f'c{i + 1}' for i in range(len(L))]
        out, names = [], []
        for i in [int(x) for x in a[3].split(',')]:
            c0 = parse(L[i - 1]); out.append(c0); names.append(nm[i - 1])
            for j, m in enumerate(mutate(tag, c0, int(a[4]), int(a[5]) + i)): out.append(m); names.append(f'{nm[i - 1]}.{j + 1}')
        open(a[6], 'w').write('\n'.join(line(c) for c in out) + '\n'); open(a[6] + '.names', 'w').write('\n'.join(names)); print(a[6], len(out))
    elif a[0] == 'single': single(tag, a[2], a[3], int(a[4]), a[5], a[6], a[7], a[8] if len(a) > 8 else None)
    elif a[0] == 'presets': presets(tag, a[2], a[3], [int(x) for x in a[4].split(',')], int(a[5]), a[6], a[7], a[8])


def pipe(tag, s1, s1csv, n2=60, k=5, nb=36, nfin=10, tmo2=20, tmo4=40, tf=None):
    """etapas 2..5 automaticas: top n2 em J1,J2 -> vizinhas das k melhores nas 3 janelas -> nfin finalistas (distintas) -> 30d e outubro individuais."""
    L = lines(s1); rows, _ = rank([s1csv]); sel = [r['case'] for r in rows[:n2]]
    f2 = os.path.join(H, f'{tag}_s2.txt'); open(f2, 'w').write('\n'.join(L[c - 1] for c in sel) + '\n')
    open(f2 + '.names', 'w').write('\n'.join(f'c{c}' for c in sel))
    R0 = {int(r['case']): r for r in csv.DictReader(open(s1csv), delimiter=';')}
    p0 = os.path.join(H, tag, 's2_p0.csv'); hdr = open(s1csv).readline().strip()
    open(p0, 'w').write(hdr + '\n' + '\n'.join(';'.join([str(i + 1)] + [R0[c][h] for h in hdr.split(';')[1:]]) for i, c in enumerate(sel)))
    c2 = os.path.join(H, tag, 's2_12.csv'); run(tag, f2, [1, 2], tmo2, c2)
    rows, pers = rank([p0, c2]); show(rows, pers, 12, open(f2 + '.names').read().split('\n'))
    N2 = open(f2 + '.names').read().split('\n'); L2 = lines(f2); out, names = [], []
    for r in rows[:k]:
        c0 = parse(L2[r['case'] - 1]); out.append(c0); names.append(N2[r['case'] - 1])
        for j, m in enumerate(mutate(tag, c0, nb, 900 + r['case'])): out.append(m); names.append(f'{N2[r["case"] - 1]}.{j + 1}')
    f4 = os.path.join(H, f'{tag}_s4.txt'); open(f4, 'w').write('\n'.join(line(c) for c in out) + '\n'); open(f4 + '.names', 'w').write('\n'.join(names))
    c4 = os.path.join(H, tag, 's4_012.csv'); run(tag, f4, [0, 1, 2], tmo4, c4)
    rows, pers = rank([c4]); N4 = names; show(rows, pers, 15, N4)
    fin, seen = [], set()
    for r in rows:
        key = tuple(round(x) for x in r['prof'])
        if key in seen: continue
        seen.add(key); fin.append(r['case'])
        if len(fin) >= nfin: break
    L4 = lines(f4); ff = os.path.join(H, f'{tag}_fin.txt')
    open(ff, 'w').write('\n'.join([L4[c - 1] for c in fin] + [line(base(tag))]) + '\n')
    open(ff + '.names', 'w').write('\n'.join([N4[c - 1] for c in fin] + ['PADRAO_EA']))
    W = meta(tag)['wins']   # 28/11: janelas vem do meta (30d = 3, fora = 4)
    single(tag, ff, ff + '.names', 3, W[3][0], W[3][1], 'S30', tf)
    single(tag, ff, ff + '.names', 4, W[4][0], W[4][1], 'SOUT', tf)


def full(tag, n, seed, tmo1, **kw):
    """busca completa: sorteio n -> janela curta J0 -> pipe (J1,J2, vizinhas, finalistas 30d + outubro)."""
    out = os.path.join(H, f'{tag}_s1.txt'); open(out, 'w').write('\n'.join(line(c) for c in sample(tag, n, seed)) + '\n')
    os.makedirs(os.path.join(H, tag), exist_ok=True); c1 = os.path.join(H, tag, 's1_0.csv')
    run(tag, out, [0], tmo1, c1); rows, pers = rank([c1]); show(rows, pers, 10)
    pipe(tag, out, c1, **kw)


# ---- rodada 2 (27/11): objetivos do usuario ----
# QuantumFlux: menos ops e melhores (ganho medio >= perda media), liquido de custo, atraso realista
SPECS['qfx2'] = dict(SPECS['qfx'], gtag='qfx', sp=dict(SPECS['qfx']['sp'], **{
    # demo 27/11: perdas = THESIS_INVALID_FLOW_REVERSAL ~3 s apos a entrada (-40 a -80 pts); ganhos = EARLY_COST_GUARD +10/+15 pts.
    # Busca foca nessa saida: limiar adverso e respiro bem maiores, invalidacao on/off; stop continua desligado (perfil do operador).
    'InpTakeProfitPoints': [60, 85, 120, 200, 300], 'InpMaxLossPoints': [0], 'InpProfitLockTriggerPts': [35, 50, 80, 120],
    'InpProfitLockMaxPullbackPts': [10, 15, 25, 40], 'InpEarlyLockTriggerPts': [20, 30, 50, 80], 'InpMinScoreToEnter': [68, 75, 82, 90],
    'InpCostBufferPoints': [10, 15, 25], 'InpEnableThesisInvalidation': [T, F], 'InpThesisInvalidGraceMs': [1500, 3000, 8000, 15000],
    'InpInvalidationMinAdvPts': [15, 40, 80, 150], 'InpStructureBreakBufferPts': [15, 30, 60], 'InpExitOnFlowReversal': [T, F],
    'InpMinEntryCooldownMs': [2000, 10000, 30000, 60000], 'InpMaxHoldTimeSeconds': [60, 180, 600], 'InpStagnationSeconds': [20, 45, 90]}))
# PriceAction M1 scalper (>= 20 ops/dia): filtros mais soltos, alvos curtos, mais entradas por dia
SPECS['pam1s'] = dict(PA, gtag='pam1', sp=dict(PA['sp'], **{
    'InpTFTendencia': [5, 15], 'InpERMinimo': [0.05, 0.1, 0.15, 0.22], 'InpATRMinimoRatio': [0.2, 0.4, 0.6], 'InpATRMaximoRatio': [2.5, 4.0, 8.0],
    'InpSombraMinRatio': [0.2, 0.35, 0.5], 'InpCorpoMaxRatio': [0.35, 0.5, 0.7], 'InpSombraOpostaMaxRatio': [0.25, 0.4, 0.6],
    'InpVelaMinATR': [0.1, 0.2, 0.35], 'InpVelaMaxATR': [2.2, 3.5, 6.0], 'InpJanelaSetupVelas': [1, 2, 3],
    'InpAlvoMoney': [6, 10, 16, 24], 'InpMaxOperacoesDia': [20, 30, 50, 100], 'InpCooldownSegundos': [0, 30, 60, 120],
    'InpMaxPerdasSeguidas': [3, 5, 10], 'InpMetaGanhoDiaMoney': [0, 150, 300], 'InpLimitePerdaDiaMoney': [0, 150, 300]}))
# PriceAction M5: lucro maior por operacao
SPECS['pam5b'] = dict(PA, gtag='pam1', sp=dict(PA['sp'], **{
    'InpAlvoMoney': [24, 40, 60, 100, 150], 'InpTrailingStartMoney': [18, 30, 50, 80], 'InpTrailingDistMoney': [9, 15, 25, 40],
    'InpDeixarCorrerAposAlvo': [T, F], 'InpMaxOperacoesDia': [6, 10, 20], 'InpMetaGanhoDiaMoney': [0, 300, 600], 'InpLimitePerdaDiaMoney': [0, 150, 300]}))
# PH BOT em M5 e M15 (mesma copia; o tempo grafico e escolha de teste, nao mexe no codigo)
SPECS['phb5'] = dict(SPECS['phb'], gtag='phb'); SPECS['phb15'] = dict(SPECS['phb'], gtag='phb')


# ---- rodada 3 (28/11): QuantumVortex, MicroTrend, VectraB3 (copia isolada C:\Clear_GOPT, WINZ26_R ticks reais) ----
# SL fica desligado (perfil do operador); painel/CSV desligados no teste e religados no preset (live).
SPECS['qvx'] = dict(
    enums={'InpSizingMode': {'SIZING_FIXED_LOT': '0', 'SIZING_SCORE_CONVICTION': '1', 'SIZING_RISK_PERCENT': '2'}},
    fixed=dict(InpShowHUD=F, InpEnableTelemetry=F, InpUseStopLoss=F, InpTpOnServer=F, InpForceEodClose=T, InpEodCloseHour=17, InpEodCloseMinute=30, InpBaseLots=1),
    live=dict(InpShowHUD=T, InpEnableTelemetry=T),
    sp={'InpWindowMs': [400, 600, 900, 1500, 2500], 'InpMinTicksWindow': [3, 5, 8, 12], 'InpMinDisplacementPts': [20, 30, 40, 60, 90],
        'InpMaxDisplacementPts': [0, 150, 220, 350], 'InpMinPathEfficiency': [0.15, 0.2, 0.25, 0.3, 0.4, 0.52], 'InpMinOFIRatio': [0.1, 0.22, 0.35, 0.5],
        'InpMinAccelFactor': [0.5, 0.85, 1.0, 1.3], 'InpMaxInternalPullback': [15, 28, 40, 60], 'InpMinEntryScore': [55, 62, 68, 75, 85],
        'InpAllowMeanRevSweep': [T, F], 'InpTrendBarsM1': [6, 12, 20, 30], 'InpRegimeTrendER': [0.25, 0.38, 0.5], 'InpATRPeriod': [7, 14, 28],
        'InpMaxSpreadPoints': [5, 10, 15], 'InpSessionWindow': ['09:05-17:25', '09:30-17:00', '09:05-12:00', '10:00-16:00', '13:00-17:25'],
        'InpCooldownMs': [0, 500, 1200, 3000, 10000], 'InpMaxTradesPerBar': [1, 2, 3, 5], 'InpSizingMode': [0, 1], 'InpMaxLotsPerTrade': [1, 3, 5],
        'InpMaxLossPerTradeMoney': [0, 40, 80, 150], 'InpTakeProfitPoints': [60, 100, 150, 250, 400], 'InpDynamicATRStops': [T, F],
        'InpTP_ATR_Mult': [0.8, 1.0, 1.45, 2.0, 3.0], 'InpDailyProfitTarget': [0, 150, 250, 500], 'InpMaxHoldSec': [0, 30, 60, 150, 300],
        'InpUseTrailing': [T, F], 'InpTrailArmPoints': [15, 25, 40, 70], 'InpTrailMinDistPoints': [5, 10, 20], 'InpTrailGivebackPct': [20, 35, 50, 70],
        'InpUseKinematicExhaust': [T, F], 'InpExhaustMinProfitPts': [5, 15, 30], 'InpTimeDecaySec': [0, 6, 12, 30, 60],
        'InpDailyMaxLoss': [0, 180, 400], 'InpMaxDrawdownPct': [0, 6], 'InpMaxConsecLosses': [0, 3, 5], 'InpLossPauseMinutes': [5, 15, 30]})
SPECS['mtw'] = dict(
    enums={'InpSignalTF': {'PERIOD_M1': '1', 'PERIOD_M2': '2', 'PERIOD_M5': '5'}},
    fixed=dict(InpShowDashboard=F, InpCsvEnabled=F, InpCsvMarketState=F, InpDiagnosticMode=F, InpUseStopLoss=F, InpServerOffsetHours=0, InpLotSize=1, InpUseTakeProfit=T),
    live=dict(InpShowDashboard=T, InpCsvEnabled=T, InpCsvMarketState=T, InpDiagnosticMode=T),
    sp={'InpSignalTF': [1, 2, 5], 'InpATRPeriod': [7, 14, 21], 'InpATRReferencePeriod': [30, 50, 100], 'InpFastEMAPeriod': [5, 9, 13],
        'InpSlowEMAPeriod': [21, 34, 50], 'InpBreakoutBufferPoints': [0, 5, 10, 20], 'InpMaxChasePoints': [5, 15, 30, 60],
        'InpMinATRPoints': [0, 25, 50, 100, 150, 226], 'InpATRExpansionFactor': [0.7, 0.9, 1.0, 1.2], 'InpMaxSpreadTicks': [0, 1, 2, 3],
        'InpB3StartHour': [9, 10], 'InpB3EndHour': [12, 16, 17], 'InpCloseAtSessionEnd': [T, F], 'InpMaxEntriesPerBar': [0, 1, 2, 3],
        'InpUseEmergencyExit': [T, F], 'InpEmergencyLossMoney': [15, 25, 50, 100], 'InpUseLossCooldown': [T, F], 'InpCooldownSecAfterLoss': [0, 30, 90, 300],
        'InpTakeProfitPoints': [40, 80, 120, 200, 300], 'InpUseTimeExit': [T, F], 'InpMaxHoldMinutes': [2, 4, 8, 15, 30],
        'InpUseInvalidationExit': [T, F], 'InpInvalidationPoints': [10, 20, 30, 60], 'InpUseBreakEven': [T, F], 'InpBreakEvenTriggerPoints': [20, 40, 60, 100],
        'InpBreakEvenOffsetPoints': [0, 5, 10], 'InpTrailAfterBreakEven': [T, F], 'InpTrailStartPoints': [30, 60, 100], 'InpTrailATRFactor': [0.5, 0.8, 1.2, 2.0],
        'InpMinTrailPoints': [10, 20, 40], 'InpUseDailyLossLimit': [T, F], 'InpMaxDailyLossMoney': [40, 100, 200], 'InpUseDailyTarget': [T, F],
        'InpDailyTargetMoney': [60, 150, 300], 'InpUseMaxTradesPerDay': [T, F], 'InpMaxTradesPerDay': [10, 30, 60]})
SPECS['vb3'] = dict(
    enums={'InpDirMode': {'DIR_BOTH': '0', 'DIR_BUY': '1', 'DIR_SELL': '2'}, 'InpLadderMode': {'LAD_OFF': '0', 'LAD_EVERY_ORDER': '1', 'LAD_ON_WIN': '2'},
           'InpLadderTop': {'TOP_RESTART': '0', 'TOP_STAY': '1'}, 'InpSLType': {'VT_POINTS': '1', 'VT_MONEY': '2'}, 'InpTPType': {'VT_POINTS': '1', 'VT_MONEY': '2'}},
    fixed=dict(InpShowPanel=F, InpTelemetry=F, InpUseStopLoss=F, InpUsePyramid=F, InpServerTP=F, InpLotStart=1, InpTPType=1, InpDailyLimitClose=F, InpUseDailyStop=T),
    live=dict(InpShowPanel=T, InpTelemetry=T, InpServerTP=T),
    sp={'InpDirMode': [0, 1, 2], 'InpImpulsePts': [30, 50, 80, 120], 'InpWindowMs': [500, 1000, 2000], 'InpMinTicks': [3, 4, 6, 10],
        'InpMaxPullbackPct': [20, 35, 50], 'InpMinImpulseVsSpread': [0, 1.5, 3.0], 'InpCooldownMs': [250, 1000, 3000], 'InpCooldownWinMs': [0, 250, 1000],
        'InpMaxTradesPerCandle': [2, 4, 8, 16], 'InpMaxSpreadPts': [5, 10, 20], 'InpStartTime': ['09:05', '09:30', '10:00'], 'InpEndTime': ['12:00', '16:00', '17:25'],
        'InpLadderMode': [0, 1, 2], 'InpLadderLevels': [3, 5, 10], 'InpLadderTop': [0, 1], 'InpMaxContractsOpen': [10, 20, 100],
        'InpTPPoints': [60, 100, 160, 250, 400], 'InpHoldProfitSec': [0, 30, 60, 120, 300], 'InpHoldProfitMoney': [0, 2, 5, 10],
        'InpUseTrailing': [T, F], 'InpTrailArmPts': [10, 15, 30, 60], 'InpTrailDistPts': [3, 6, 12, 25], 'InpTrailPctPeak': [20, 40, 60],
        'InpUseEscape': [T, F], 'InpEscapeSec': [4, 8, 20, 60], 'InpEscapeArmMoney': [1, 3, 10, 30], 'InpEscapeMinMoney': [0, 2],
        'InpUseDailyGoal': [T, F], 'InpDailyGoalMoney': [500, 1000, 3000], 'InpDailyStopMoney': [500, 1500, 3000]})


# ---- 28/11: MicroMomentum B3 v1.30 (WIN) em 3 modos: normal, alavancagem (escada) e recovery ----
# copia _GOPT com GetTickCount64 -> relogio do tick no testador; TP/SL virtuais (servidor dispara falso no tester da Clear);
# fechamento do dia 17:30 (regra do usuario para EAs B3); SL desligado; lote inicial 1.
_MM130_FIX = dict(InpShowPanel=F, InpEnableTelemetry=F, InpLogEveryTick=F, InpApplyTheme=F, InpDrawMarks=F, InpSLMode=0, InpServerSideStops=F,
                  InpEodCloseEnable=T, InpEodHour=17, InpEodMinute=30, InpLotSize=1, InpAllowWindowsEnable=T, InpAllowTimeBase=1, InpDailyStopEnable=T)
_MM130_SP = {
    'InpMinPointsDisplacement': [30, 40, 50, 70, 100, 150], 'InpMaxMilliseconds': [500, 1000, 2000], 'InpMinTicksInWindow': [3, 4, 6, 10],
    'InpMaxPullbackPct': [20, 35, 50], 'InpMinDispToSpread': [0, 1.5, 3], 'InpCooldownMs': [250, 1000, 3000], 'InpMaxTradesPerCandle': [2, 4, 8],
    'InpMaxOpenPositions': [1, 2, 3], 'InpAllowHedge': [T, F], 'InpDirMode': [0, 1, 2], 'InpTPMode': [1, 2], 'InpTPPoints': [60, 100, 160, 250, 400],
    'InpTPMoney': [10, 20, 40], 'InpRecoilEnable': [T, F], 'InpRecoilArmPts': [10, 20, 40], 'InpRecoilPoints': [8, 15, 30], 'InpRecoilPctPeak': [0, 30],
    'InpTrailEnable': [T, F], 'InpTrailArmPts': [10, 15, 30, 60], 'InpTrailDistPts': [3, 6, 12, 25], 'InpTrailPctPeak': [20, 40, 60],
    'InpRecoilMinProfit': [0, 2, 5], 'InpMaxHoldSec': [0, 60, 120, 300], 'InpMaxHoldMinMoney': [0, 5, 10], 'InpEscapeSec': [0, 4, 8, 20],
    'InpCTEscapeSec': [0, 2, 4], 'InpEscapeArmMoney': [1, 3, 10, 30], 'InpEscapeMinMoney': [0, 2], 'InpTrendEnable': [T, F], 'InpTrendBars': [5, 10, 20],
    'InpTrendMinER': [0.2, 0.35, 0.5], 'InpCTImpulseMult': [1, 1.5, 2, 3], 'InpMaxImpulsePts': [0, 200, 400], 'InpStackGateMoney': [0, 5, 20],
    'InpStackMinGapMs': [0, 1000, 5000], 'InpSlipHighPts': [0, 20],
    'InpAllowWindows': ['09:05-17:25', '09:05-12:00', '09:30-16:00', '09:05-12:00;14:00-17:00', '10:00-17:00'], 'InpMaxSpreadPoints': [5, 10, 15],
    'InpDailyGoalEnable': [T, F], 'InpDailyGoalMoney': [50, 100, 300, 1000], 'InpDailyStopMoney': [100, 150, 300, 1000], 'InpCloseOnDailyLimit': [T, F],
    'InpMaxConsecLosses': [0, 3, 5], 'InpPauseMinutes': [5, 15, 30]}
_MM130_EN = {'InpDirMode': {'DIR_BOTH': '0', 'DIR_BUY': '1', 'DIR_SELL': '2'}, 'InpTPMode': {'EXIT_OFF': '0', 'EXIT_POINTS': '1', 'EXIT_MONEY': '2'},
             'InpSLMode': {'EXIT_OFF': '0', 'EXIT_POINTS': '1', 'EXIT_MONEY': '2'}, 'InpAllowTimeBase': {'TB_UTC': '0', 'TB_SERVER': '1'}}
_MM130_LIVE = dict(InpShowPanel=T, InpEnableTelemetry=T, InpApplyTheme=T, InpDrawMarks=T)
SPECS['mm130n'] = dict(gtag='mm130', enums=_MM130_EN, live=_MM130_LIVE, fixed=dict(_MM130_FIX, InpLadderEnable=F, InpRecEnable=F), sp=dict(_MM130_SP))
SPECS['mm130a'] = dict(gtag='mm130', enums=_MM130_EN, live=_MM130_LIVE, fixed=dict(_MM130_FIX, InpLadderEnable=T, InpRecEnable=F),
                       sp=dict(_MM130_SP, InpLadderLevels=[3, 5, 8, 10, 15], InpLadderMaxLots=[10, 20, 100]))
SPECS['mm130r'] = dict(gtag='mm130', enums=_MM130_EN, live=_MM130_LIVE, fixed=dict(_MM130_FIX, InpRecEnable=T),
                       sp=dict(_MM130_SP, InpLadderEnable=[T, F], InpLadderLevels=[3, 5, 8, 10, 15], InpLadderMaxLots=[10, 20, 100],
                               InpRecMaxLevels=[1, 2, 3, 4, 6], InpRecDistPts=[50, 100, 150, 250, 400], InpRecDistMult=[1.0, 1.3, 1.6],
                               InpRecLotMult=[1.0, 1.5, 2.0], InpRecTPPoints=[20, 40, 80, 150], InpRecMaxTotalLots=[10, 30, 100],
                               InpRecBasketStopEnable=[T, F], InpRecBasketStopMoney=[100, 300, 1000], InpRecBasketStopPtsEnable=[F, T],
                               InpRecBasketStopPoints=[100, 300, 600]))


# ---- 28/11 noite: QuatroVelas_FX no XAUUSD (IC, copia isolada C:\IC_QFX_Tester), M15. Stops desligados (perfil); spread max ouro 10-15.
SPECS['qvfx'] = dict(
    enums={'InpNewSignal': {'QV_IGNORE': '0', 'QV_OPEN': '1', 'QV_REVERSE': '2'}},
    fixed=dict(InpShowPanel=F, InpCsv=F, InpUseStopLoss=F, InpUseStopPoints=F, InpUseStopMoney=F, InpUseTakeMoney=F, InpEodAtivo=F, InpLot=0.01,
               InpUseTrailing=T, InpAurAuto=T, InpAurByTake=T, InpUseMaxSpread=T, InpCommissionLot=7.0),
    live=dict(InpShowPanel=T, InpCsv=T),
    sp={'InpAllowBuy': [T, F], 'InpAllowSell': [T, F], 'InpLookback': [2, 3, 4, 6, 10], 'InpNetDirection': [T, F], 'InpUseMinDepth': [T, F],
        'InpMinDepth': [1.0, 1.5, 2.6, 4.0], 'InpUseMinMove': [T, F], 'InpMinMove': [0.25, 0.5, 1.0, 1.5], 'InpNewSignal': [0, 1, 2],
        'InpMaxPositions': [1, 3, 5, 15, 30], 'Start': [(1, 5), (8, 0), (13, 0)], 'End': [(12, 0), (18, 0), (23, 0)], 'InpUseFridayStop': [T, F],
        'InpMaxSpreadPoints': [10, 15], 'InpTakeTrailPoints': [300, 500, 1000, 1500, 2500], 'InpUseTakePoints': [F, T],
        'InpFixTakePoints': [500, 1000, 1500, 3000], 'InpTrailAurelis': [T, F], 'InpAurPctStart': [40, 60, 80], 'InpAurPctEnd': [20, 30, 50],
        'InpPullPoints': [100, 300, 600], 'InpUseDailyGoal': [T, F], 'InpDailyGoal': [20, 50, 100], 'InpUseDailyLoss': [T, F],
        'InpDailyLoss': [50, 100, 300], 'InpUseMaxTrades': [F, T], 'InpMaxTrades': [5, 20, 60]},
    pairs={'Start': ('InpStartHour', 'InpStartMinute'), 'End': ('InpEndHour', 'InpEndMinute')})


# ---- 28/11 noite: os 3 EAs no WDO (WDO$N_Q, ticks reais ate 23/11). Escala: WDO point=0,001, tick=0,5 (500 pts), R$10 por ponto de indice.
# QuantumFlux mede em pontos do simbolo: distancias do WIN x40 (arredondado ao tick de 500), velocidades x40.
def _x40(v, tick=500): return [int(max(tick, round(x * 40 / tick) * tick)) for x in v]
_QF_PTS = ['InpTakeProfitPoints', 'InpEarlyLockTriggerPts', 'InpProfitLockTriggerPts', 'InpProfitLockMaxPullbackPts', 'InpCostBufferPoints',
           'InpInvalidationMinAdvPts', 'InpStructureBreakBufferPts', 'InpSweepMaxOvershootPts', 'InpMaxExtensionPoints']
_qfw_sp = dict(SPECS['qfx']['sp'])
for _k in _QF_PTS: _qfw_sp[_k] = sorted(set(_x40(_qfw_sp[_k])))
_qfw_sp['InpMaxLossPoints'] = [0, 2000, 4000, 8000]
_qfw_sp['InpMinVelocityPtsSec'] = [200, 400, 1000, 1600]
_qfw_sp['InpMinAccelPtsSec2'] = [160, 320, 720, 1200]
_qfw_sp['InpMaxSpreadPoints'] = [500, 1000, 1500]
_qfw_sp['InpMinAbsorptionContracts'] = [10, 30, 100]
_qfw_sp['InpDailyLossLimitMoney'] = [0, 300, 600, 1200]
_qfw_sp['InpDailyProfitTargetMoney'] = [0, 600, 1200]
_qfw_sp['InpStartTime'] = ['09:05', '09:15', '09:30']
_qfw_sp['InpEndNewEntriesTime'] = ['12:00', '16:00', '17:15']
SPECS['qfw'] = dict(SPECS['qfx'], sp=_qfw_sp)

# MicroMomentum B3 v1.30 no WDO: pontos de indice (WIN/25, multiplos de 0,5); dinheiro em R$ (WDO: 1 ponto = R$10/contrato)
def _d25(v): return sorted(set(max(0.5, round(x / 25 * 2) / 2) if x else 0 for x in v))
_MM_PTS = ['InpMinPointsDisplacement', 'InpTPPoints', 'InpRecoilArmPts', 'InpRecoilPoints', 'InpTrailArmPts', 'InpTrailDistPts', 'InpMaxImpulsePts']
_mmw_sp = dict(_MM130_SP)
for _k in _MM_PTS: _mmw_sp[_k] = _d25(_mmw_sp[_k])
_mmw_sp['InpMinPointsDisplacement'] = [1.0, 1.5, 2.0, 3.0, 4.0, 6.0]
_mmw_sp['InpTPPoints'] = [2.0, 3.0, 4.0, 6.0, 10.0, 16.0]
_mmw_sp['InpMaxSpreadPoints'] = [1, 2]
_mmw_sp['InpTPMoney'] = [10, 20, 40, 80]
_mmw_sp['InpMaxImpulsePts'] = [0, 8, 16]
_MMW_FIX = dict(_MM130_FIX, InpMaxSpreadPoints=1, InpDeviationPoints=1)
SPECS['mm13wn'] = dict(gtag='mm13w', enums=_MM130_EN, live=_MM130_LIVE, fixed=dict(_MMW_FIX, InpLadderEnable=F, InpRecEnable=F), sp=dict(_mmw_sp))
SPECS['mm13wa'] = dict(gtag='mm13w', enums=_MM130_EN, live=_MM130_LIVE, fixed=dict(_MMW_FIX, InpLadderEnable=T, InpRecEnable=F),
                       sp=dict(_mmw_sp, InpLadderLevels=[3, 5, 8, 10, 15], InpLadderMaxLots=[10, 20, 100]))
SPECS['mm13wr'] = dict(gtag='mm13w', enums=_MM130_EN, live=_MM130_LIVE, fixed=dict(_MMW_FIX, InpRecEnable=T),
                       sp=dict(_mmw_sp, InpLadderEnable=[T, F], InpLadderLevels=[3, 5, 8, 10, 15], InpLadderMaxLots=[10, 20, 100],
                               InpRecMaxLevels=[1, 2, 3, 4, 6], InpRecDistPts=[2.0, 4.0, 6.0, 10.0, 16.0], InpRecDistMult=[1.0, 1.3, 1.45, 1.6],
                               InpRecLotMult=[1.0, 1.25, 1.5, 2.0], InpRecTPPoints=[1.0, 2.0, 3.0, 6.0], InpRecMaxTotalLots=[10, 30, 100],
                               InpRecBasketStopEnable=[T, F], InpRecBasketStopMoney=[100, 300, 1000], InpRecBasketStopPtsEnable=[F, T],
                               InpRecBasketStopPoints=[4.0, 12.0, 24.0]))

# QuatroVelas HFT B3 no WDO: so as entradas WDO variam (as WIN ficam no padrao)
SPECS['qvhw'] = dict(
    fixed=dict(InpShowPanel=F, InpCsv=F, InpLogOrders=F, InpUseStopPoints=F, InpUseStopMoney=F, InpLot=1, InpAsync=F),
    live=dict(InpShowPanel=T, InpCsv=T),
    sp={'InpAllowBuy': [T, F], 'InpAllowSell': [T, F], 'InpLookback': [2, 3, 4, 6], 'InpNetDirection': [T, F], 'InpUseMinDepth': [T, F],
        'InpMinDepth': [1.0, 1.5, 2.6], 'InpUseMinMove': [T, F], 'InpMinMove': [0.25, 0.5, 1.0], 'InpTradeTrend': [T, F], 'InpTradePullback': [T, F],
        'InpStepWDO': [0.5, 1.0, 1.5, 2.5], 'InpTurnWDO': [1.0, 1.5, 2.5, 4.0], 'InpMinIntervalMs': [0, 500, 1000, 3000], 'InpMaxSpreadWDO': [0.5, 1.0],
        'InpEndOnReversal': [T, F], 'InpEndRetrace': [1.0, 1.5, 2.5], 'InpEndOnLateral': [T, F], 'InpLatBars': [3, 5, 8], 'InpLatMult': [1.5, 2.0, 3.0],
        'InpEndOnPivot': [T, F], 'InpUseMaxMinutes': [F, T], 'InpMaxMinutes': [15, 30, 60], 'InpCloseAtEnd': [F, T],
        'Start': [(9, 5), (9, 30), (10, 0)], 'End': [(12, 0), (16, 0), (17, 25)], 'InpMaxPositions': [3, 5, 10, 15, 30], 'InpMaxPerSide': [3, 5, 10],
        'InpUseMaxFloat': [F, T], 'InpMaxFloat': [300, 1000, 3000], 'InpUseTakePoints': [T, F], 'InpTakeWDO': [0.5, 1.0, 1.5, 2.5, 4.0],
        'InpUseDailyGoal': [F, T], 'InpDailyGoal': [200, 500, 1500], 'InpUseTrailing': [F, T], 'InpTrailOnWDO': [1.0, 2.0, 3.0],
        'InpPullWDO': [0.5, 1.0, 1.5], 'InpUseDailyLoss': [T, F], 'InpDailyLoss': [300, 500, 1500], 'InpUseMaxTrades': [F, T], 'InpMaxTrades': [100, 300, 1000]},
    pairs={'Start': ('InpStartHour', 'InpStartMinute'), 'End': ('InpEndHour', 'InpEndMinute')})


# ---- 29/11: IRC_HFT (WIN no WINZ26_R, WDO no WDO$N_Q). Copias "achatadas" (IRC_Config dentro do .mq5, OnTester do EA removido).
# Tudo em ticks do ativo (vale para os dois). Envio de ordens ligado no teste; SL/corte virtual desligados (perfil).
_IRC = dict(
    enums={'InpSignalPriceMode': {'IRC_PRICE_AUTO': '0', 'IRC_PRICE_LAST_ONLY': '1', 'IRC_PRICE_MID_ONLY': '2'}},
    fixed=dict(InpEnableTrading=T, InpPanelEnabled=F, InpCSVEnabled=F, InpLogRejections=F, InpDebugRawTickLog=F, InpTickRecord=F,
               InpUseInstanceLock=F, InpUseStopLoss=F, InpUseVirtualStop=F, InpLots=1, InpUseDailyLossLimit=T),
    live=dict(InpPanelEnabled=T, InpCSVEnabled=T, InpLogRejections=T, InpTickRecord=T, InpUseInstanceLock=T),
    sp={'InpSignalPriceMode': [0, 1, 2], 'InpImpulseWindowMs': [300, 500, 700, 1000, 1500], 'InpImpulseBaselineWindowMs': [3000, 5000, 7000, 10000],
        'InpMinImpulseDisplacementTicks': [3, 4, 5, 6, 8, 10], 'InpMinImpulsePathTicks': [4, 6, 8, 12], 'InpMinImpulseVelocityTicksPerSecond': [4, 7, 10, 15],
        'InpUseRelativeVelocity': [T, F], 'InpMinRelativeVelocity': [1.2, 1.8, 2.5], 'InpMinBaselineVelocity': [1.0, 1.5, 2.0, 3.0],
        'InpMinDirectionalEfficiency': [0.5, 0.6, 0.7, 0.85], 'InpMinImpulseTickCount': [3, 4, 5, 8], 'InpMaxImpulseTicks': [0, 30, 80],
        'InpImpulseMaxLifeMs': [4000, 8000, 15000], 'InpOppositeImpulseExpires': [T, F], 'InpEnableFade': [T, F], 'InpEnableContinuation': [T, F],
        'InpPauseMinMs': [100, 150, 200, 400], 'InpPauseMaxMs': [1000, 1500, 1800, 3000], 'InpMinRetracementTicks': [0.5, 1.0, 2.0],
        'InpMinCounterRatio': [0.5, 0.6, 0.7], 'InpMinCounterEvents': [1, 2, 3], 'InpMinCounterVelocityTicksPerSecond': [1.0, 1.5, 2.0, 3.0],
        'InpCounterWindowMs': [200, 300, 500], 'InpMaxImpulseExtensionTicks': [1.0, 2.0, 3.0, 5.0],
        'InpRequireProfitableFadeForContinuation': [T, F], 'InpRequirePositiveEstimatedNetForContinuation': [T, F],
        'InpContinuationWindowMs': [1500, 2500, 4000], 'InpPivotConfirmationTicks': [1.0, 2.0, 3.0], 'InpContinuationMicroRetracementTicks': [0.5, 1.0, 2.0],
        'InpContinuationBreakoutTicks': [0.5, 1.0, 2.0], 'InpContinuationMinVelocityTicksPerSecond': [3.0, 5.0, 6.0, 8.0],
        'InpContinuationMinPressure': [0.5, 0.55, 0.65], 'InpContinuationMaxChaseTicks': [2.0, 3.0, 5.0], 'InpContinuationInvalidRetraceFrac': [0.6, 0.8, 1.0],
        'InpMaxSpreadTicks': [1.0, 2.0, 3.0], 'InpCooldownMs': [0, 250, 500, 1000], 'Start': [(9, 15), (9, 30), (10, 0)], 'End': [(12, 0), (16, 0), (17, 20)],
        'InpTrailActivationTicks': [1.0, 2.0, 3.0, 4.0, 6.0], 'InpUseGivebackExit': [T, F], 'InpGivebackTicks': [0.5, 1.0, 2.0], 'InpGivebackConfirmTicks': [1, 2, 3],
        'InpUseStallExit': [T, F], 'InpProfitStallMs': [150, 250, 300, 500, 1000], 'InpMinProfitToCloseTicks': [0.5, 1.0, 2.0], 'InpStallRequireNetPositive': [T, F],
        'InpUseCounterPressureExit': [T, F], 'InpStrongCounterPressureRatio': [0.6, 0.7, 0.8], 'InpStrongCounterMinEvents': [2, 3, 4],
        'InpDailyLossMoney': [150, 300, 600, 1000], 'InpDailyLossClosePosition': [T, F], 'InpMaxEpisodesPerDay': [0, 50, 200],
        'InpUseMaxHoldExit': [F, T], 'InpMaxHoldMs': [15000, 30000, 60000]},
    pairs={'Start': ('InpStartHour', 'InpStartMinute'), 'End': ('InpEndHour', 'InpEndMinute')})
SPECS['ircw'] = dict(_IRC); SPECS['ircd'] = dict(_IRC)


# ---- 30/11: FX_QuantumFlux_HFT v1.01 no XAUUSD (IC, copia C:\IC_QFX_Tester), M1. Pedido do usuario: testar TODAS as configuracoes
# (menos identificacao) com as regras dele: take curto (max 80), trailing cedo/colado, sair no lucro quando o empurrao para,
# forca da vela + empurrao na entrada, prejuizo curto (stop virtual proporcional). Lote fixo 0,01 para comparar.
SPECS['qfx1'] = dict(
    enums={'InpFlowSource': {'FLOW_AUTO': '0', 'FLOW_REAL_TRADES_ONLY': '1', 'FLOW_QUOTE_PROXY_ONLY': '2'}},
    fixed=dict(InpContracts=0.01, InpUseAsyncOrders=F, InpPanelEnabled=F, InpCsvTelemetryEnabled=F, InpUseHardBrokerTP=F, InpUseHardBrokerSL=F,
               InpUseStopLossMoney=F, InpTakeProfitMoney=0, InpRoundTripCostPerContract=7.0, InpForceCloseTime='00:00'),
    live=dict(InpPanelEnabled=T, InpCsvTelemetryEnabled=T),
    sp={'InpMaxPositions': [1, 2, 3, 5], 'InpMaxSpreadPoints': [10, 15], 'InpMaxSlippagePoints': [10, 30], 'InpMinEntryCooldownMs': [0, 1000, 5000, 30000],
        'InpTakeProfitPoints': [30, 40, 50, 60, 80], 'InpEarlyLockTriggerPts': [5, 10, 15, 20, 30], 'InpProfitLockTriggerPts': [10, 15, 20, 30, 50],
        'InpProfitLockMaxPullbackPts': [2, 3, 5, 8, 12], 'InpCostBufferPoints': [5, 10, 15], 'InpExitOnFlowReversal': [T, F], 'InpExitOnAccelLoss': [T, F],
        'InpExitOnPushStall': [T, F], 'InpStallWindowMs': [200, 300, 500, 1000], 'InpStallMinAdvPts': [1, 3, 5],
        'InpEnablePartialTP': [F, T], 'InpPartialTriggerPts': [20, 40], 'InpPartialClosePercent': [50.0],
        'InpEnableThesisInvalidation': [T, F], 'InpThesisInvalidGraceMs': [500, 1500, 5000], 'InpInvalidationMinAdvPts': [15, 50, 100],
        'InpStructureBreakBufferPts': [15, 50], 'InpStagnationSeconds': [0, 30, 120], 'InpMaxHoldTimeSeconds': [0, 60, 180, 600, 1800],
        'InpUseStopLoss': [T, F], 'InpMaxLossPoints': [20, 40, 60, 80, 120],
        'InpDailyLossLimitMoney': [0, 20, 50], 'InpDailyProfitTargetMoney': [0, 20], 'InpMaxConsecutiveLosses': [0, 3, 5], 'InpLossStreakPauseMinutes': [5, 30],
        'InpStartTime': ['01:05', '08:00', '15:30'], 'InpEndNewEntriesTime': ['12:00', '18:00', '22:50'],
        'InpFastWindowMs': [200, 400, 800, 1500], 'InpSlowWindowMs': [3000, 15000], 'InpAllowTickRuleFallback': [T, F],
        'InpMinVelocityPtsSec': [10, 25, 50, 100], 'InpMinAccelPtsSec2': [5, 18, 36], 'InpMinTradeFreqPerSec': [1, 3, 6], 'InpMinDeltaImbalance': [0.2, 0.38, 0.5],
        'InpAbsorptionVolMultiplier': [1.5, 2.0], 'InpMinAbsorptionContracts': [8, 15], 'InpAbsorptionMaxDispPts': [10, 25], 'InpAbsorptionZonePts': [20, 50],
        'InpAbsorptionRejectPts': [10, 25], 'InpStructureLookbackTicks': [200, 1000, 3000], 'InpSweepMaxOvershootPts': [30, 150], 'InpMaxExtensionPoints': [110, 600],
        'InpFlowSource': [0, 2], 'InpAutoRealTradeTimeoutMs': [30000], 'InpInternalPtsScale': [1, 3, 5],
        'InpMinScoreToEnter': [60, 68, 75, 90], 'InpEnableS1_Acceleration': [T, F], 'InpEnableS2_MicroTrend': [T, F], 'InpEnableS3_Breakout': [T, F],
        'InpEnableS4_LiquiditySweep': [T, F], 'InpEnableS5_Absorption': [T, F], 'InpEnableS6_ShortReversal': [T, F], 'InpEnableS7_FlowImbalance': [T, F],
        'InpS7RequireRealDOM': [F], 'InpEnableAdaptiveWeights': [T, F], 'InpMinTradesForAdaptation': [10],
        'InpUseCandleForce': [T, F], 'InpCandleMinMovePts': [10, 20, 30, 50], 'InpCandleMinBodyPct': [30.0, 50.0, 70.0],
        'InpUsePushNow': [T, F], 'InpPushWindowMs': [200, 300, 500], 'InpPushMinPts': [10, 20, 30], 'InpPushMaxPullbackPts': [3, 5, 10]})


# ---- 30/11 noite: XAUUSD (IC) AccelChain/ApexFlow/ChainScalper/ShadowGrid -> xau4_specs.py
import xau4_specs as _x4
SPECS.update(_x4.SPECS)

# 30/11: link (mudar o valor liga a chave que o controla) - sweep.setv(link=True)
SPECS['qfx1']['link'] = {'InpMaxLossPoints': 'InpUseStopLoss'}
