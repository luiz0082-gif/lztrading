#!/usr/bin/env bash
# MBA_B3 - reexecuta tabela, espera e condicoes com os custos e alvos em R$ do usuario (WIN R$0,20/pt; WDO R$10/ponto).
#   cenario A = so taxas   : WIN R$0,50 = 2,5 pts ; WDO R$1,35 = 0,135 pt
#   cenario B = taxas + 1 tick de entrada a mercado: WIN 7,5 pts ; WDO 0,635 pt
# Alvos: escada liquida R$20/50/100/200 (WIN 105/255/505/1005 pts; WDO 2,5/5,5/10,5/20,5 pts) + grade anterior.
# uso: bash tools/mba/mba_b3_run_custos.sh <cache> <root da corretora>
CACHE="$1"; ROOT="$2"
T_WIN="50,105,150,255,300,505,750,1005,1500,2000"
T_WDO="1,2.5,4,5.5,7.5,10.5,15,20.5,30,50"
for sc in A B; do
  if [ "$sc" = "A" ]; then CW=2.5; CD=0.135; else CW=7.5; CD=0.635; fi
  for sym in WINSN WDOSN; do
    if [ "$sym" = "WINSN" ]; then C=$CW; T=$T_WIN; else C=$CD; T=$T_WDO; fi
    python tools/mba/mba_b3_tabela.py --cache "$CACHE" --sym $sym --out docs/relatorios/mba/b3/custos --cost $C --targets $T --tag _custo$sc --placebo 30 > docs/relatorios/mba/b3/logs/custos_tabela_${sym}_$sc.txt 2>&1
    for g in 1 5 15 30 60; do
      python tools/mba/mba_b3_espera.py --cache "$CACHE" --sym $sym --out docs/relatorios/mba/b3/custos --grid $g --cost $C --targets $T --tag _custo$sc --placebo 20 > docs/relatorios/mba/b3/logs/custos_espera_${sym}_g${g}_$sc.txt 2>&1
    done
    python tools/mba/mba_b3_cond.py --cache "$CACHE" --root "$ROOT" --sym $sym --out docs/relatorios/mba/b3/custos --tfs M5 M15 M30 H1 --cost $C --targets $T --tag _custo$sc --placebo 20 > docs/relatorios/mba/b3/logs/custos_cond_${sym}_$sc.txt 2>&1
    echo "feito $sym cenario $sc"
  done
done
echo "TUDO"
