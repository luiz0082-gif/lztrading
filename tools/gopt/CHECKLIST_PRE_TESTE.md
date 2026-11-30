# Checklist antes de qualquer bateria de testes (gopt / testador)

Nenhuma busca grande começa sem todos os itens marcados. Motivo: em 27/11 a busca do
MicroMomentum v2.60 rodou 2.750 testes com o EA usando o relógio do PC; o ranking ficou inútil.

## 1. Código do EA (ler antes de montar a cópia de teste)

- [ ] Procurar no código: `GetTickCount`, `GetTickCount64`, `GetMicrosecondCount`, `TimeLocal`,
      `TimeGMT`, `Sleep`, `EventSetTimer`/`OnTimer`, `MathRand`/`MathSrand`.
      Qualquer um que decida entrada, saída, meta, stop ou espera deixa o teste não determinístico
      ou diferente do real → corrigir na cópia de teste (usar `time_msc` do tick / `TimeCurrent`).
- [ ] Conferir como o EA trata horário (servidor x local x UTC) e se as janelas batem com o preset ao vivo.
- [ ] Conferir se TP/SL/pendentes vão ao servidor (artefatos do tester da Clear: usar virtuais).
- [ ] Conferir meta/stop diário, fechamento no fim do dia e o que acontece com posição aberta no fim do teste.

## 2. Ambiente do teste

- [ ] Terminal isolado (cópia portátil), nunca o terminal ao vivo do usuário.
- [ ] Símbolo e base de ticks do usuário (ticks reais, sem buracos; conferir log de ticks descartados).
- [ ] Spread real variável; ouro: spread máximo 10–15 pts.
- [ ] Comissão real (IC ouro US$ 7/lote) e atraso realista.
- [ ] Depósito, moeda e alavancagem iguais aos da conta.

## 3. Teste de sanidade (obrigatório, antes da busca)

- [ ] Rodar o preset ao vivo do usuário **duas vezes** no mesmo período: resultado tem que ser **idêntico**.
      Se diferir → parar e achar a causa (item 1).
- [ ] Comparar esse resultado com o desempenho real do preset (relatórios/CSV da conta).
- [ ] Conferir que a cópia de teste lê os parâmetros certos (1 caso conhecido, valor esperado).

## 4. Desenho da busca

- [ ] Variar todos os inputs pedidos, não só os mesmos.
- [ ] Janelas de confirmação incluem período ruim (ex.: agosto) e não só o recente.
- [ ] Registrar o que fica fixo (SL desligado, telemetria/painel off) e por quê.
- [ ] Guardar parciais durante a busca (não depender do relatório final).
