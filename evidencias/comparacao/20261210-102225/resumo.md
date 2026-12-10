# Comparacao BASELINE x FAULT-TOLERANT

## ATENCAO: ESTA RODADA NAO VALE

- fault-tolerant: falha nunca injetada: Tempo /flight (requisicoes afetadas)

| Medida | BASELINE | FAULT-TOLERANT |
|---|---|---|
| Compras tentadas | 150 | 150 |
| Concluidas (201) | 6 | 21 |
| Respostas 200 | 0 | 29 |
| Respostas 409 | 0 | 0 |
| Respostas 500 | 144 | 0 |
| Respostas 502 | 0 | 0 |
| Respostas 503 | 0 | 100 |
| Respostas 504 | 0 | 0 |
| Respostas sem resposta | 0 | 0 |
| Outros codigos | 0 | 0 |
| Tempo medio (ms) | 4770 | 763 |
| Tempo p95 (ms) | 7308 | 2394 |
| Tempo maximo (ms) | 7370 | 2603 |
| Acima de 5000 ms | 45 | 0 |
| Concorrencia maxima observada | 150 | 150 |
| Vendas em /sales | 6 | 21 |
| Vendas com taxa invalida | 0 | 0 |
| Assentos consumidos | 150 | 50 |
| Assentos sem venda registrada | 144 | 29 |
| Bonus devidos (vendas em /sales) | 6 | 21 |
| Bonus devidos (assentos consumidos) | 150 | 50 |
| Bonus creditados (entradas em /points) | 6 | 21 |
| Compras 201 sem bonus | 0 | 0 |
| Creditos de compras sem 201 | 0 | 0 |
| Creditos duplicados (mesmo cid) | 0 | 0 |
| Compras com /sell omitido: respondidas 200 | 0 | 29 |
| Compras com /sell omitido: outra resposta | 92 | 0 |

## Falhas injetadas

| Falha | BASELINE | FAULT-TOLERANT |
|---|---|---|
| Tempo /flight (requisicoes afetadas) | 45 | 0 |
| Omissao /sell (respostas omitidas) | 92 | 29 |
| Resposta /convert (falha.corrupcao) | 16 | 3 |
| Crash /bonus (falha.crash.inicio) | 2 | 2 |
| Janelas abertas em airlineshub | 2 | 1 |
| Janelas abertas em exchange | 16 | 3 |
| Janelas abertas em fidelity | 2 | 2 |

## Parametros

- FAULT_FLIGHT_P=0.02
- FAULT_FLIGHT_TTL_SEC=6
- FAULT_SELL_P=0.02
- FAULT_SELL_TTL_SEC=4
- FAULT_CONVERT_P=0.1
- FAULT_CONVERT_TTL_SEC=0
- FAULT_BONUS_P=0.04
- FAULT_BONUS_TTL_SEC=4
- COMPRAS=150 INTERVALO=0.0 CATALOG_SEATS=100
- ESPERA_S=90 CLIENTE_TIMEOUT_S=120.0 prazo=5000 ms
- IMAGE_TAG=parte2 nas duas versoes
- commit BASELINE: 485d086
- commit FAULT-TOLERANT: cca2c4e

## Maquina

- SO: Linux-7.0.0-42-generic-x86_64-with-glibc2.39
- Arquitetura: x86_64
- CPUs: 16
- Memoria: 22.9 GiB
- Python: 3.12.3
- Docker: 29.1.3
- Compose: 2.40.3+ds1-0ubuntu1~24.04.1
- gibeonufrn/imdtravel-airlineshub:parte2: sha256:93bdd9e56bb40b107b5c36e84a49f17cb51e146f65c673c2cea9d6da3e3a7d25
- gibeonufrn/imdtravel-exchange:parte2: sha256:c180e6b4272a11f47d4c93a8748bd1d5c52beb8bb91f91065d6f448f5abf23f3
- gibeonufrn/imdtravel-fidelity:parte2: sha256:945d685a4d4d5900d3f6ea7fca8b343ec41bde6a9f8e9f345732806b06fb83e1
