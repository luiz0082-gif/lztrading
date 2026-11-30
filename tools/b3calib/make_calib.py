"""Gera a bateria de calibracao B3: .set (UTF-16, pasta Profiles/Tester) e .ini (tester em linha de comando) por EA x candidato.

Cada candidato e uma HIPOTESE (parte do preset base + 1 ou 2 mudancas justificadas), nao um valor otimizado.
Dados: WINZ26 com ticks reais (Model=4), 14-30/10/2026, deposito R$ 100.000, sem custos (a Clear nao cobra no tester).
Uso: python make_calib.py   ->  tools/b3calib/ini/*.ini + manifest.csv ; os .set vao para MQL5\Profiles\Tester da Clear.
"""
import csv, os, re

ROOT = r"C:\Users\luiz_\OneDrive\Área de Trabalho Luiz\EA & INDICADOR\EA MT5\lztrading"
EXP = os.path.join(ROOT, "MQL5", "Experts")
CLEAR = r"C:\Users\luiz_\AppData\Roaming\MetaQuotes\Terminal\698B86206820B42976F30D28CAC50412"
TESTER_SETS = os.path.join(CLEAR, "MQL5", "Profiles", "Tester")
OUT = os.path.join(ROOT, "tools", "b3calib")

SYMBOL, FROM, TO = "WINZ26", "2026.10.14", "2026.10.30"

# (chave, pasta, expert, periodo, preset base, {candidato: (overrides, preset base alternativo|None, justificativa)})
PLAN = [
    ("HFT", "EA_HFT_B3", r"EA_HFT_B3\EA_HFT_B3", "M1", "EA_HFT_B3_WIN.set", {
        "BASE": ({}, None, "referencia (pendentes virtuais)"),
        "MAXPOS2": ({"InpMaxPosicoes": "2"}, None, "dia 02/10: 3 posicoes empilhadas contra a alta somaram -R$ 6 mil nos fechamentos das 17:30"),
        "SL850": ({"InpUseStopLoss": "true", "InpSLPreco": "850"}, None, "teto de perda virtual de R$ 170 por posicao (teste anterior com SL 850 cortou a cauda)"),
        "TRAIL35": ({"InpTrailRecuoPct": "0.35"}, None, "trailing mais folgado: melhorou o dia de cauda no teste anterior"),
    }),
    ("NEXUS", "NexusGuardPro_B3", r"NexusGuardPro_B3\Nexus_Guard_Pro_B3", "M5", "Nexus_Guard_Pro_B3_WIN_TP24_SEMSL.set", {
        "BASE": ({}, None, "alvo R$ 24, sem stop (+R$ 732 em M5 no teste de out/2026)"),
        "MAIS": ({}, "Nexus_Guard_Pro_B3_WIN_TP24_SEMSL_MAIS.set", "filtros de estrutura/reteste folgados (mais sinais)"),
        "SL150": ({"InpProtectionMode": "0", "InpStopMode": "1", "InpStopMoney": "150"}, None, "stop de defesa R$ 150 (limita a cauda de -R$ 182 vista)"),
    }),
    ("PDA", "PDA_B3", r"PDA_B3\PDA_B3_M5", "M5", "PDA_B3_M5_WIN.set", {
        "BASE": ({}, None, "referencia (margem corrigida)"),
        "TP40": ({"TakeProfitMoney": "40.00"}, None, "alvo maior: ATR do WIN em out/2026 e ~2x o historico"),
        "TRAIL": ({"EnableSmartTrailing": "true"}, None, "deixa correr depois de R$ 16"),
    }),
    ("FLUXO", "FluxoVelas_B3", r"FluxoVelas_B3\FluxoVelas_B3", "M5", "FluxoVelas_B3_WIN.set", {
        "BASE": ({}, None, "referencia"),
        "TP40": ({"TakeProfitValor": "40.0"}, None, "alvo maior"),
        "SCORE50": ({"ScoreMinimoEntrada": "50.0"}, None, "score minimo 60 -> 50 (mais entradas)"),
    }),
    ("PA", "PriceAction_B3", r"PriceAction_B3\EA_PriceAction_B3", "M1", "EA_PriceAction_B3_WIN.set", {
        "BASE": ({}, None, "referencia (0 entradas em 3 dias no teste de 04/11)"),
        "MAIS": ({}, "EA_PriceAction_B3_WIN_MAIS.set", "padrao e zona mais folgados (funil: padrao 9%, zona 14%)"),
    }),
    ("EMA", "EMA_Martingale_B3", r"EMA_Martingale_B3\EA_EMA_Martingale_B3", "M5", "EA_EMA_Martingale_B3_WIN.set", {
        "BASE": ({}, None, "referencia"),
        "GRID300": ({"InpGridDistance": "300", "InpTakeProfit": "300", "InpBasketTP": "200", "InpTrailingStop": "150"}, None, "distancias x1,5: ATR do WIN em out/2026 e ~2x o historico"),
        "MAX2": ({"InpMaxMartingale": "2"}, None, "teto de 7 contratos no cesto (menos cauda)"),
    }),
    ("PIECE", "PieceTrend_B3", r"PieceTrend_B3\PieceTrend_B3", "M5", "PieceTrend_B3_WIN.set", {
        "BASE": ({}, None, "referencia"),
        "TP40": ({"InpTPMoney": "40.0", "InpTrailActivationMoney": "30.0"}, None, "alvo e trailing maiores"),
        "TREND40": ({"InpTrendMinScore": "40"}, None, "tendencia minima 45 -> 40 (mais sinais)"),
    }),
    ("AURELIS", "AURELIS_B3", r"AURELIS_B3\AURELIS_B3", "M5", "AURELIS_B3_WIN.set", {
        "BASE": ({}, None, "referencia"),
        "SCORE55": ({"InpMinSetupScore": "55.0"}, None, "score minimo do setup 62 -> 55 (mais entradas)"),
        "LOSS150": ({"InpMaxLossMoney": "150.0"}, None, "saida por perda R$ 100 -> 150"),
    }),
]


def read_set(path):
    d, order = {}, []
    for ln in open(path, "rb").read().decode("utf-8-sig").splitlines():
        if not ln.strip() or ln.startswith(";") or "=" not in ln:
            continue
        k, v = ln.split("=", 1)
        d[k] = v
        order.append(k)
    return d, order


def write_utf16(path, text):
    with open(path, "wb") as f:
        f.write(b"\xff\xfe" + text.replace("\n", "\r\n").encode("utf-16-le"))


def main():
    os.makedirs(os.path.join(OUT, "ini"), exist_ok=True)
    os.makedirs(TESTER_SETS, exist_ok=True)
    manifest = []
    for key, folder, expert, tf, base, cands in PLAN:
        for cname, (ov, alt, why) in cands.items():
            src = os.path.join(EXP, folder, "presets", alt or base)
            d, order = read_set(src)
            miss = set(ov) - set(d)
            assert not miss, "%s/%s: inputs inexistentes no preset %s" % (key, cname, miss)
            d.update(ov)
            name = "CAL_%s_%s" % (key, cname)
            write_utf16(os.path.join(TESTER_SETS, name + ".set"), "\n".join("%s=%s" % (k, d[k]) for k in order) + "\n")
            ini = (
                "[Tester]\nExpert=%s\nExpertParameters=%s.set\nSymbol=%s\nPeriod=%s\nModel=4\nExecutionMode=0\nOptimization=0\n"
                "FromDate=%s\nToDate=%s\nForwardMode=0\nDeposit=100000\nCurrency=BRL\nLeverage=100\nVisual=0\n"
                "Report=%s\nReplaceReport=1\nShutdownTerminal=1\n" % (expert, name, SYMBOL, tf, FROM, TO, name))
            write_utf16(os.path.join(OUT, "ini", name + ".ini"), ini)
            manifest.append([name, key, cname, tf, SYMBOL, FROM, TO, alt or base, ";".join("%s=%s" % kv for kv in ov.items()), why])
    with open(os.path.join(OUT, "manifest.csv"), "w", newline="", encoding="utf-8-sig") as f:
        w = csv.writer(f, delimiter=";")
        w.writerow(["run", "ea", "candidato", "tf", "simbolo", "de", "ate", "preset_base", "mudancas", "hipotese"])
        w.writerows(manifest)
    print(len(manifest), "execucoes geradas em", os.path.join(OUT, "ini"))


if __name__ == "__main__":
    main()
