"""Gera presets .set (WIN e WDO) completos para os 5 EAs adaptados a B3.

Escala dos "pontos" (SYMBOL_POINT da Clear, confirmado em symbol_spec do MBA_B3):
  WIN: point 1,     tick 5      -> 1 ponto = R$ 0,20/contrato; tick = 5 pontos = R$ 1
  WDO: point 0,001, tick 0,5    -> 1 ponto = R$ 0,01/contrato; tick = 500 pontos = R$ 5; 1,0 de preco = 1000 pontos = R$ 10
Escala de mercado (candles M1, 693 pregoes, MBA_B3): WIN ATR M1 mediana 69 pts (q10 38, q90 154), faixa 2 barras q50 90/q90 225;
WDO ATR M1 mediana 2,0 de preco (2000 pts), faixa 2 barras q50 2,5/q90 6,0.
O gerador le TODOS os inputs do .mq5 (para o preset nao herdar valores antigos do tester) e sobrescreve so os de escala.
Inputs com cor ou expressao sem valor literal ficam de fora (mantem o padrao do EA).
"""
import os, re, sys

ROOT = r"C:\Users\luiz_\OneDrive\Área de Trabalho Luiz\EA & INDICADOR\EA MT5\lztrading\MQL5\Experts"
CLEAR = r"C:\Users\luiz_\AppData\Roaming\MetaQuotes\Terminal\698B86206820B42976F30D28CAC50412\MQL5\Presets"

STD_ENUM = {
    "PERIOD_M1": 1, "PERIOD_M5": 5, "PERIOD_M15": 15, "PERIOD_M30": 30, "PERIOD_H1": 16385, "PERIOD_CURRENT": 0,
    "CORNER_LEFT_UPPER": 0, "CORNER_RIGHT_UPPER": 2, "CORNER_LEFT_LOWER": 1, "CORNER_RIGHT_LOWER": 3,
    "CALENDAR_IMPORTANCE_NONE": 0, "CALENDAR_IMPORTANCE_LOW": 1, "CALENDAR_IMPORTANCE_MODERATE": 2, "CALENDAR_IMPORTANCE_HIGH": 3,
}

EAS = {
    "EMA_Martingale_B3/EA_EMA_Martingale_B3.mq5": {
        "WIN": dict(InpAllowedSymbols="WIN,WDO", InpInitialLot=1, InpMultiplier=2.0, InpMaxMartingale=3, InpMaxBasketContracts=15,
                    InpGridDistance=200, InpTakeProfit=200, InpBasketTP=150, InpTrailingStop=100, InpDeviationPoints=30,
                    InpDailyProfitTarget=150.0),
        "WDO": dict(InpAllowedSymbols="WIN,WDO", InpInitialLot=1, InpMultiplier=2.0, InpMaxMartingale=3, InpMaxBasketContracts=15,
                    InpGridDistance=4000, InpTakeProfit=3000, InpBasketTP=2500, InpTrailingStop=1500, InpDeviationPoints=1000,
                    InpDailyProfitTarget=150.0),
    },
    "GalacticPriceAction_B3/GalacticPriceAction_B3.mq5": {
        "WIN": dict(InpLots=1, InpSlippagePoints=20, InpMaxSpreadPoints=30, InpMinATRM1Points=40, InpModeA_BreakPoints=10,
                    InpModeC_ProximityPts=30, InpEqualTolPoints=15, InpFVGMinSizePoints=30, InpTakePointsB3=120,
                    InpTrailStartPoints=80, InpTrailDistancePoints=40, InpTrailStepPoints=10),
        "WDO": dict(InpLots=1, InpSlippagePoints=600, InpMaxSpreadPoints=1500, InpMinATRM1Points=1100, InpModeA_BreakPoints=300,
                    InpModeC_ProximityPts=900, InpEqualTolPoints=450, InpFVGMinSizePoints=900, InpTakePointsB3=3500,
                    InpTrailStartPoints=2400, InpTrailDistancePoints=1200, InpTrailStepPoints=300),
    },
    "HFTRetail_B3/HFT_RETAIL_B3.mq5": {
        "WIN": dict(InpContracts=1, InpSymbols="AUTO", InpCostPerContractRT=0.5, InpGateMaxAvgSpread=20.0, InpMaxSpreadPoints=20.0, InpActMinRangePts=100.0,
                    InpStuckAlertPts=1000.0, InpTP_PointsPerTrade=100.0, InpSlippagePoints=30),
        "WDO": dict(InpContracts=1, InpSymbols="AUTO", InpCostPerContractRT=1.35, InpGateMaxAvgSpread=1500.0, InpMaxSpreadPoints=1500.0, InpActMinRangePts=3000.0,
                    InpStuckAlertPts=30000.0, InpTP_PointsPerTrade=3000.0, InpSlippagePoints=1000),
    },
    "NexusGuardPro_B3/Nexus_Guard_Pro_B3.mq5": {
        "WIN": dict(InpContracts=1, InpTradingEnabled="true", InpMaxDeviationPoints=30, InpTrailingActivationPoints=100.0,
                    InpTrailingDistancePoints=60.0, InpTrailingStepPoints=10.0, InpTargetMoney=24.0),
        "WDO": dict(InpContracts=1, InpTradingEnabled="true", InpMaxDeviationPoints=1000, InpTrailingActivationPoints=3000.0,
                    InpTrailingDistancePoints=1800.0, InpTrailingStepPoints=300.0, InpTargetMoney=36.0),
    },
    "EA_HFT_B3/EA_HFT_B3.mq5": {
        "WIN": dict(InpContratos=1, InpSlippage=30, InpSpreadMaxPreco=15.0, InpTrailPisoPreco=10.0, InpLucroPorOrdem=24.0, InpSLPreco=450.0,
                    InpMetaLucroDiaria=150.0, InpPerdaMaxDiaria=100.0),
        "WDO": dict(InpContratos=1, InpSlippage=1000, InpSpreadMaxPreco=1.5, InpTrailPisoPreco=0.5, InpLucroPorOrdem=24.0, InpSLPreco=9.0,
                    InpMetaLucroDiaria=150.0, InpPerdaMaxDiaria=100.0),
    },
    "WallStreetBreaker_B3/WallStreetBreaker_B3.mq5": {
        "WIN": dict(InpContracts=1, InpMaxSpreadPoints=30, InpDeviation=30),
        "WDO": dict(InpContracts=1, InpMaxSpreadPoints=1500, InpDeviation=1000),
    },
    "FluxoVelas_B3/FluxoVelas_B3.mq5": {
        "WIN": dict(InpContratos=1, Slippage=30, SpreadMaximo=30.0),
        "WDO": dict(InpContratos=1, Slippage=1000, SpreadMaximo=1500.0),
    },
    "PriceAction_B3/EA_PriceAction_B3.mq5": {
        "WIN": dict(InpContratos=1, InpSlippagePontos=30, InpComissaoPorLote=0.5),
        "WDO": dict(InpContratos=1, InpSlippagePontos=1000, InpComissaoPorLote=1.35),
    },
    "AURELIS_B3/AURELIS_B3.mq5": {
        "WIN": dict(InpContracts=1, InpMaxSpreadPointsM1=15, InpMaxSpreadPointsM5=20, InpMaxSpreadPointsM15=25, InpSpreadMinAbsolutePoints=10.0,
                    InpBreakEvenOffsetPoints=10, InpTrailStartPoints=150, InpTrailDistancePoints=100, InpTrailStepPoints=10,
                    InpTrailingBufferPoints=15, InpDeviationPoints=30),
        "WDO": dict(InpContracts=1, InpMaxSpreadPointsM1=1500, InpMaxSpreadPointsM5=2000, InpMaxSpreadPointsM15=2500, InpSpreadMinAbsolutePoints=1000.0,
                    InpBreakEvenOffsetPoints=500, InpTrailStartPoints=3000, InpTrailDistancePoints=2000, InpTrailStepPoints=500,
                    InpTrailingBufferPoints=500, InpDeviationPoints=1000),
    },
    "PDA_B3/PDA_B3_M5.mq5": {
        "WIN": dict(Contracts=1, ExecutionMode=1, MaxSpreadPrice=15.0, FixedStopDistance=450.0, FixedTakeProfitDistance=120.0),
        "WDO": dict(Contracts=1, ExecutionMode=1, MaxSpreadPrice=1.5, FixedStopDistance=9.0, FixedTakeProfitDistance=2.4),
    },
    "PieceTrend_B3/PieceTrend_B3.mq5": {
        "WIN": dict(InpContracts=1, InpMaxSpreadPoints=30.0, InpTPMoney=24.0, InpTrailActivationMoney=16.0),
        "WDO": dict(InpContracts=1, InpMaxSpreadPoints=1500.0, InpTPMoney=30.0, InpTrailActivationMoney=20.0),
    },
}


# Variantes geradas em arquivo proprio (sufixo), a partir do preset base: nao alteram o base.
VARIANTS = {
    "PriceAction_B3/EA_PriceAction_B3.mq5": {
        # funil do teste de out/2026 (WIN$N M1, 1508 velas): ER ok 40%, zona 14%, padrao 9%, 0 entradas -> relaxa so o padrao/zona
        "MAIS": dict(InpSombraMinRatio=0.40, InpCorpoMaxRatio=0.45, InpSombraOpostaMaxRatio=0.30, InpJanelaSetupVelas=5,
                     InpERMinimo=0.22, InpZonaPullbackATR=0.80),
    },
    "NexusGuardPro_B3/Nexus_Guard_Pro_B3.mq5": {
        "TP24_SEMSL": dict(InpUseMaxDrawdown="false", InpUseMaxDailyLossPercent="false", InpUseMaxConsecutiveLosses="false", InpUseFloatingBreaker="false", InpMinimumMarginLevel=0.0, InpUseMaxTradesPerDay="false", InpUseDailyProfitTarget="true", InpUseDailyLossMoney="false"),
        "TP24_SEMSL_MAIS": dict(InpUseMaxDrawdown="false", InpUseMaxDailyLossPercent="false", InpUseMaxConsecutiveLosses="false", InpUseFloatingBreaker="false", InpMinimumMarginLevel=0.0, InpUseMaxTradesPerDay="false", InpUseDailyProfitTarget="true", InpUseDailyLossMoney="false", InpRetestInvalidationATR=0.80, InpMaxStructureBars=10, InpMaxRetestBars=12, InpRetestToleranceATR=0.25, InpRetestConfirmCLV=0.52, InpEventShockATR=4.50, InpCooldownBars=1),
        "SL90": dict(InpProtectionMode=0, InpStopMode=1, InpStopMoney=90.0, InpUseMaxDrawdown="false", InpUseMaxDailyLossPercent="false", InpUseMaxConsecutiveLosses="false", InpUseFloatingBreaker="false", InpMinimumMarginLevel=0.0, InpUseMaxTradesPerDay="false", InpUseDailyProfitTarget="true", InpUseDailyLossMoney="false"),
        "SL90_TP200": dict(InpProtectionMode=0, InpStopMode=1, InpStopMoney=90.0, InpUseMaxDrawdown="false", InpUseMaxDailyLossPercent="false", InpUseMaxConsecutiveLosses="false", InpUseFloatingBreaker="false", InpMinimumMarginLevel=0.0, InpUseMaxTradesPerDay="false", InpUseDailyProfitTarget="true", InpUseDailyLossMoney="false", InpTargetMoney=40.0, InpUseTrailing="false", InpTargetMode=2, InpMinimumExpectedR=0.3),
        "SL90_TP300": dict(InpProtectionMode=0, InpStopMode=1, InpStopMoney=90.0, InpUseMaxDrawdown="false", InpUseMaxDailyLossPercent="false", InpUseMaxConsecutiveLosses="false", InpUseFloatingBreaker="false", InpMinimumMarginLevel=0.0, InpUseMaxTradesPerDay="false", InpUseDailyProfitTarget="true", InpUseDailyLossMoney="false", InpTargetMoney=60.0, InpUseTrailing="false", InpTargetMode=2, InpMinimumExpectedR=0.3),
        "SL90_TP400": dict(InpProtectionMode=0, InpStopMode=1, InpStopMoney=90.0, InpUseMaxDrawdown="false", InpUseMaxDailyLossPercent="false", InpUseMaxConsecutiveLosses="false", InpUseFloatingBreaker="false", InpMinimumMarginLevel=0.0, InpUseMaxTradesPerDay="false", InpUseDailyProfitTarget="true", InpUseDailyLossMoney="false", InpTargetMoney=80.0, InpUseTrailing="false", InpTargetMode=2, InpMinimumExpectedR=0.3),
    },
}


# Presets CAL (04/11/2026): so onde ha evidencia no log do tester; sem otimizacao. Arquivo novo, nao sobrescreve o base.
VARIANTS.setdefault("EA_HFT_B3/EA_HFT_B3.mq5", {})["CAL"] = (
    dict(InpUseStopLoss="true", InpSLPreco=850.0),   # WIN: teto de perda virtual R$ 170 por posicao
    dict(InpUseStopLoss="true", InpSLPreco=17.0),    # WDO: R$ 170 = 17,0 de preco
)
# CAL2 (04/11/2026): calibrado nos testes em WINZ26 com ticks reais (ago-out/2026). Ver docs/CALIBRACAO_EAs_B3_2026-11-04.md (secao 5).
VARIANTS["EA_HFT_B3/EA_HFT_B3.mq5"]["CAL2"] = (
    dict(InpUseStopLoss="true", InpSLPreco=850.0, InpSessaoFimHora=13, InpSessaoFimMin=0),   # tarde (13-17h) = -R$ 104 em 80 ops; manha = +R$ 2.440
    dict(InpUseStopLoss="true", InpSLPreco=17.0, InpSessaoFimHora=13, InpSessaoFimMin=0),
)
VARIANTS["PriceAction_B3/EA_PriceAction_B3.mq5"]["CAL2"] = dict(
    VARIANTS["PriceAction_B3/EA_PriceAction_B3.mq5"]["MAIS"], InpUsarStopLoss="true", InpRiscoMoney=150.0)   # stop estrutural virtual (<= R$ 150): corta as 3 caudas de -R$ 344 a -R$ 423
VARIANTS.setdefault("PDA_B3/PDA_B3_M5.mq5", {})["CAL"] = dict(VirtualStopMoney=100.0)   # 5 de 17 ops (WINZ26 set/2026) ficaram 3-6 h contra e fecharam as 17:30 (-R$ 189, -299, ...)
_nx = VARIANTS["NexusGuardPro_B3/Nexus_Guard_Pro_B3.mq5"]
_nx["CAL"] = dict(_nx["TP24_SEMSL_MAIS"], InpProtectionMode=0, InpStopMode=1, InpStopMoney=150.0)   # mais sinais + stop de defesa R$ 150
VARIANTS.setdefault("EMA_Martingale_B3/EA_EMA_Martingale_B3.mq5", {})["CAL"] = (
    dict(InpGridDistance=300, InpTakeProfit=300, InpBasketTP=200, InpTrailingStop=150),          # WIN: distancias x1,5 (ATR de out/2026 ~2x o historico)
    dict(InpGridDistance=6000, InpTakeProfit=4500, InpBasketTP=3750, InpTrailingStop=2250),      # WDO: x1,5, multiplos do tick
)

VARIANTS["EMA_Martingale_B3/EA_EMA_Martingale_B3.mq5"]["CAL2"] = (
    dict(VARIANTS["EMA_Martingale_B3/EA_EMA_Martingale_B3.mq5"]["CAL"][0], InpMaxMartingale=2, InpMaxBasketContracts=7),   # 4a perna (8 contratos): 11 cestos = -R$ 4,3 mil; 9 cestos = -R$ 5,7 mil (WIN$N)
    dict(VARIANTS["EMA_Martingale_B3/EA_EMA_Martingale_B3.mq5"]["CAL"][1], InpMaxMartingale=2, InpMaxBasketContracts=7),
)


def strip_comments(t):
    t = re.sub(r"/\*.*?\*/", "", t, flags=re.S)
    return re.sub(r"//[^\n]*", "", t)


def parse_enums(t):
    out = dict(STD_ENUM)
    for m in re.finditer(r"enum\s+\w+\s*\{(.*?)\}", t, flags=re.S):
        v = -1
        for item in m.group(1).split(","):
            item = item.strip()
            if not item:
                continue
            if "=" in item:
                n, val = [x.strip() for x in item.split("=", 1)]
                try:
                    v = int(val, 0)
                except ValueError:
                    v = out.get(val, v + 1)
            else:
                n = item
                v += 1
            out[n] = v
    return out


def parse_inputs(src):
    t = strip_comments(src)
    enums = parse_enums(t)
    res = []
    for m in re.finditer(r"^[ \t]*input\s+([A-Za-z_][\w]*)\s+(\w+)\s*=\s*([^;]+);", t, flags=re.M):
        typ, name, val = m.group(1), m.group(2), " ".join(m.group(3).split())
        res.append((typ, name, val, enums))
    return res


def literal(typ, val, enums):
    if typ == "bool":
        return val if val in ("true", "false") else None
    if typ in ("int", "long", "uint", "ulong", "short", "ushort", "char", "uchar"):
        return str(int(val, 0)) if re.fullmatch(r"-?(0x[0-9a-fA-F]+|\d+)", val) else None
    if typ in ("double", "float"):
        return val if re.fullmatch(r"-?\d+(\.\d+)?([eE][-+]?\d+)?", val) else None
    if typ == "string":
        m = re.fullmatch(r'"(.*)"', val)
        return m.group(1) if m else None
    if typ in ("color", "datetime"):
        return None
    return str(enums[val]) if val in enums else None


def fmt(v):
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, float):
        return ("%.8f" % v).rstrip("0").rstrip(".") if v != int(v) else "%.1f" % v
    return str(v)


def main():
    for rel, sets in EAS.items():
        path = os.path.join(ROOT, rel.replace("/", os.sep))
        src = open(path, "rb").read().decode("utf-8-sig")
        inputs = parse_inputs(src)
        names = {n for _, n, _, _ in inputs}
        ea = os.path.splitext(os.path.basename(rel))[0]
        for sym, ov in sets.items():
            miss = set(ov) - names
            assert not miss, "%s %s: inputs inexistentes %s" % (ea, sym, miss)
            lines = []
            skipped = []
            for typ, name, val, enums in inputs:
                v = fmt(ov[name]) if name in ov else literal(typ, val, enums)
                if v is None:
                    skipped.append(name)
                    continue
                lines.append("%s=%s" % (name, v))
            hdr = [
                "; %s - preset %s (B3). Gerado por tools/b3presets/make_b3_presets.py" % (ea, sym),
                "; Pontos na escala da Clear: %s" % ("WIN 1 ponto = R$ 0,20/contrato, tick 5 pts" if sym == "WIN"
                                                    else "WDO 1 ponto = 0,001 de preco = R$ 0,01/contrato; tick 0,5 = 500 pts = R$ 5"),
                "; Sem stop loss. Nao testado em tester/demo. Inputs fora do preset: %s" % (", ".join(skipped) if skipped else "nenhum"),
            ]
            body = "\r\n".join(hdr + lines) + "\r\n"
            out_dir = os.path.dirname(path)
            os.makedirs(os.path.join(out_dir, "presets"), exist_ok=True)
            fn = "%s_%s.set" % (ea, sym)
            for d in (os.path.join(out_dir, "presets"), CLEAR):
                os.makedirs(d, exist_ok=True)
                open(os.path.join(d, fn), "wb").write(b"\xef\xbb\xbf" + body.encode("utf-8"))
            print(fn, len(lines), "inputs; fora:", skipped)
            for vname, vov in VARIANTS.get(rel, {}).items():
                if isinstance(vov, tuple):
                    vov = vov[0] if sym == "WIN" else vov[1]
                if ("_TP" in vname or vname.startswith("TP")) and sym != "WIN":
                    continue
                vl = []
                for ln in lines:
                    k = ln.split("=", 1)[0]
                    vl.append("%s=%s" % (k, fmt(vov[k])) if k in vov else ln)
                vh = [hdr[0].replace("preset", "preset %s +" % sym, 1).replace(" +", " variante " + vname, 1)] + hdr[1:]
                vb = "\r\n".join(vh + vl) + "\r\n"
                vfn = "%s_%s_%s.set" % (ea, sym, vname)
                for d in (os.path.join(out_dir, "presets"), CLEAR):
                    open(os.path.join(d, vfn), "wb").write(b"\xef\xbb\xbf" + vb.encode("utf-8"))
                print(vfn)


if __name__ == "__main__":
    main()
