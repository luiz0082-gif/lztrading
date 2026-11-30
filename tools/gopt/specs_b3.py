"""Espacos de busca B3 (WIN M1). Importado por specs.py."""
import random
T, F = 'true', 'false'

# ---------------- QuatroVelas_HFT_B3 (WIN; pontos do indice, 1 contrato = R$ 0,20/pt) ----------------
HB3_FIX = {'InpAllowBuy': T, 'InpAllowSell': T, 'InpStepWDO': '0.5', 'InpTurnWDO': '1.5', 'InpMaxSpreadWDO': '1.0', 'InpStopPointsWDO': '5.0',
           'InpTakeWDO': '1.0', 'InpTrailOnWDO': '2.0', 'InpPullWDO': '0.5', 'InpDeviation': '30', 'InpAsync': T, 'InpUseRejectPause': T,
           'InpMaxRejects': '5', 'InpRejectPauseSec': '60', 'InpLot': '1.0', 'InpShowPanel': F, 'InpCsv': F, 'InpLogOrders': F}
HB3 = {
    'InpLookback': [2, 3, 4, 5, 6, 8, 10, 15, 20], 'InpNetDirection': [T, F],
    'InpUseMinDepth': [F, F, T], 'InpMinDepth': [1.0, 1.5, 2.0, 2.6, 3.5],
    'InpUseMinMove': [T, F], 'InpMinMove': [0.2, 0.3, 0.5, 0.8, 1.0, 1.5],
    'InpStepWIN': [5, 10, 15, 20, 30, 50, 80], 'InpTurnWIN': [15, 20, 30, 40, 60, 80, 120],
    'InpMinIntervalMs': [0, 500, 1000, 3000, 10000, 30000, 60000],
    'InpUseMaxSpread': [T, T, F], 'InpMaxSpreadWIN': [5, 10, 15, 20],
    'InpEndOnReversal': [T, F], 'InpEndRetrace': [0.8, 1.0, 1.5, 2.0, 3.0],
    'InpEndOnLateral': [T, F], 'InpLatBars': [3, 5, 8, 12], 'InpLatMult': [1.0, 1.5, 2.0, 3.0],
    'InpEndOnPivot': [T, F], 'InpUseMaxMinutes': [F, T], 'InpMaxMinutes': [5, 10, 20, 30, 60, 120],
    'InpCloseAtEnd': [F, F, F, T],
    'InpStartHour': [9, 9, 10, 11, 13], 'InpStartMinute': [0, 5, 15, 30], 'InpEndHour': [11, 12, 13, 15, 16, 17, 17], 'InpEndMinute': [0, 25],
    'InpMaxPositions': [2, 4, 6, 10, 15, 20, 30], 'InpMaxPerSide': [1, 2, 3, 5, 8, 10, 15],
    'InpUseMaxFloat': [F, T], 'InpMaxFloat': [200, 500, 1000, 2000, 4000],
    'InpUseStopPoints': [F, F, T], 'InpStopPointsWIN': [50, 80, 100, 150, 200, 300, 500],
    'InpUseStopMoney': [F, F, T], 'InpStopMoney': [20, 50, 100, 150, 300],
    'InpTakeWIN': [10, 15, 20, 30, 40, 60, 80, 120, 200], 'InpTakeMoney': [2, 5, 10, 20, 40],
    'InpTrailOnWIN': [20, 30, 40, 60, 100, 150], 'InpPullWIN': [5, 10, 15, 25, 40, 60],
    'InpUseDailyGoal': [F, F, T], 'InpDailyGoal': [100, 200, 500, 1000, 2000],
    'InpUseDailyLoss': [F, T], 'InpDailyLoss': [200, 500, 1000, 2000],
    'InpUseMaxTrades': [F, F, T], 'InpMaxTrades': [50, 100, 200, 400, 800],
}


def hb3_fix(c, pick=True):
    if pick:
        c['InpTradeTrend'], c['InpTradePullback'] = random.choice([(T, T), (T, T), (T, F), (F, T)])
        c['InpUseTakePoints'], c['InpUseTakeMoney'], c['InpUseTrailing'] = random.choice(
            [(T, F, F), (T, F, F), (F, T, F), (F, F, T), (F, F, T), (T, F, T)])
    if int(c['InpMaxPerSide']) > int(c['InpMaxPositions']): c['InpMaxPerSide'] = c['InpMaxPositions']
    if float(c['InpPullWIN']) >= float(c['InpTrailOnWIN']): c['InpPullWIN'] = str(max(5, int(float(c['InpTrailOnWIN']) // 2)))
    if int(c['InpEndHour']) * 60 + int(c['InpEndMinute']) <= int(c['InpStartHour']) * 60 + int(c['InpStartMinute']):
        c['InpEndHour'], c['InpEndMinute'] = '17', '25'
    if c['InpEndHour'] == '17' and int(c['InpEndMinute']) > 25: c['InpEndMinute'] = '25'
    return c


# ---------------- MicroMomentum_B3_v112 (WIN) ----------------
# Stops de servidor DESLIGADOS: no tester da Clear eles disparam falso (memoria do projeto); saidas virtuais do proprio EA.
MM_FIX = {'InpLotSize': '1.0', 'InpDirMode': '0', 'InpServerSideStops': F, 'InpBlockWindows': '', 'InpAllowWindowsEnable': T, 'InpAllowTimeBase': '1',
          'InpSessionEnable': F, 'InpSessionStartHour': '1', 'InpSessionEndHour': '23', 'InpDeviationPoints': '20', 'InpRetries': '1',
          'InpEnableTelemetry': F, 'InpLogEveryTick': F, 'InpMaxFileMB': '64', 'InpFlushMs': '500', 'InpTelemetryRoot': 'MicroMomentum_B3',
          'InpShowPanel': F, 'InpPanelX': '12', 'InpPanelY': '24', 'InpApplyTheme': F, 'InpDrawMarks': F, 'InpPointSize': '0.0',
          'InpNetFromPoints': T, 'InpEodCloseEnable': T, 'InpMagicNumber': '3001'}
MM = {
    'InpMinPointsDisplacement': [20, 30, 40, 50, 70, 100, 150], 'InpMaxMilliseconds': [300, 500, 800, 1000, 1500, 2500],
    'InpMinTicksInWindow': [2, 3, 4, 6, 8], 'InpMaxPullbackPct': [15, 25, 35, 50], 'InpMinDispToSpread': [0, 1.0, 1.5, 2.0, 3.0],
    'InpCooldownMs': [0, 250, 500, 1000, 2000, 5000], 'InpMaxTradesPerCandle': [1, 2, 3, 4, 6, 10], 'InpMaxOpenPositions': [1, 1, 2, 3],
    'InpAllowHedge': [F, F, T],
    'InpTPMode': [0, 1, 1, 2], 'InpTPMoney': [2, 5, 10, 20, 40], 'InpTPPoints': [10, 15, 20, 25, 40, 60, 100, 160, 250],
    'InpSLMode': [0, 0, 1, 2], 'InpSLMoney': [20, 50, 100, 200], 'InpSLPoints': [50, 100, 200, 400, 750],
    'InpRecoilEnable': [T, F], 'InpRecoilArmPts': [5, 10, 15, 20, 30], 'InpRecoilPoints': [3, 5, 10, 15], 'InpRecoilPctPeak': [0, 15, 30, 40],
    'InpTrailEnable': [T, F], 'InpTrailArmPts': [5, 10, 15, 20, 30, 50], 'InpTrailDistPts': [3, 5, 6, 10, 15], 'InpTrailPctPeak': [0, 20, 40, 60],
    'InpRecoilMinProfit': [0, 1, 2], 'InpMaxHoldSec': [0, 30, 60, 120, 300], 'InpMaxHoldMinMoney': [0, 1, 2, 5],
    'InpEscapeSec': [0, 4, 8, 15, 30], 'InpCTEscapeSec': [0, 2, 4], 'InpEscapeArmMoney': [1, 3, 5, 10, 20], 'InpEscapeMinMoney': [0, 1],
    'InpTrendEnable': [T, F], 'InpTrendBars': [5, 10, 20], 'InpTrendMinER': [0.25, 0.35, 0.5], 'InpCTImpulseMult': [1.0, 1.5, 2.0, 3.0],
    'InpMaxImpulsePts': [0, 0, 100, 200, 300], 'InpStackGateMoney': [0, 0, 20, 50], 'InpStackMinGapMs': [0, 500, 2000],
    'InpSlipHighPts': [0, 0, 10, 20], 'InpSlipEscapeSec': [2, 3, 5],
    'InpAllowWindows': ['09:05-17:50', '09:05-12:00', '09:30-16:00', '09:05-11:00;14:00-17:00', '10:00-17:50', '09:05-15:30'],
    'InpMaxSpreadPoints': [5, 10, 15, 20],
    'InpDailyGoalEnable': [F, T], 'InpDailyGoalMoney': [100, 200, 500, 1000], 'InpDailyStopEnable': [F, T], 'InpDailyStopMoney': [100, 150, 300, 600],
    'InpCloseOnDailyLimit': [F, T], 'InpMaxConsecLosses': [0, 0, 3, 5], 'InpPauseMinutes': [5, 15, 30],
    'InpEodHour': [17], 'InpEodMinute': [0, 30, 50],
}


def mm_fix(c, pick=True):
    if c['InpTPMode'] == '0' and c['InpRecoilEnable'] == F and c['InpTrailEnable'] == F and c['InpMaxHoldSec'] == '0':
        c['InpTrailEnable'] = T   # alguma saida no lucro
    return c


def register(S):
    S['hb3'] = (HB3, HB3_FIX, hb3_fix)
    S['mm112'] = (MM, MM_FIX, mm_fix)
