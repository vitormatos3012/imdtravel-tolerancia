# Comparacao BASELINE x FAULT-TOLERANT

| Medida | BASELINE | FAULT-TOLERANT |
|---|---|---|
| Compras tentadas | 300 | 300 |
| Concluidas (201) | 127 | 205 |
| Respostas 200 | 0 | 24 |
| Respostas 409 | 0 | 0 |
| Respostas 500 | 173 | 0 |
| Respostas 502 | 0 | 0 |
| Respostas 503 | 0 | 71 |
| Respostas 504 | 0 | 0 |
| Respostas sem resposta | 0 | 0 |
| Outros codigos | 0 | 0 |
| Tempo medio (ms) | 1661 | 732 |
| Tempo p95 (ms) | 5277 | 2025 |
| Tempo maximo (ms) | 6918 | 3038 |
| Acima de 5000 ms | 17 | 0 |
| Concorrencia maxima observada | 32 | 12 |
| Vendas em /sales | 127 | 205 |
| Vendas com taxa invalida | 12 | 0 |
| Assentos consumidos | 300 | 229 |
| Assentos sem venda registrada | 173 | 24 |
| Bonus devidos (vendas em /sales) | 127 | 205 |
| Bonus devidos (assentos consumidos) | 300 | 229 |
| Bonus creditados (entradas em /points) | 133 | 205 |
| Compras 201 sem bonus | 0 | 0 |
| Creditos de compras sem 201 | 6 | 0 |
| Creditos duplicados (mesmo cid) | 0 | 0 |
| Compras com /sell omitido: respondidas 200 | 0 | 24 |
| Compras com /sell omitido: outra resposta | 82 | 0 |

## Falhas injetadas

| Falha | BASELINE | FAULT-TOLERANT |
|---|---|---|
| Tempo /flight (requisicoes afetadas) | 61 | 35 |
| Omissao /sell (respostas omitidas) | 82 | 24 |
| Resposta /convert (falha.corrupcao) | 33 | 12 |
| Crash /bonus (falha.crash.inicio) | 6 | 11 |
| Janelas abertas em airlineshub | 6 | 6 |
| Janelas abertas em exchange | 33 | 12 |
| Janelas abertas em fidelity | 6 | 11 |

## Parametros

- FAULT_FLIGHT_P=0.02
- FAULT_FLIGHT_TTL_SEC=6
- FAULT_SELL_P=0.02
- FAULT_SELL_TTL_SEC=4
- FAULT_CONVERT_P=0.1
- FAULT_CONVERT_TTL_SEC=0
- FAULT_BONUS_P=0.04
- FAULT_BONUS_TTL_SEC=4
- COMPRAS=300 INTERVALO=0.2 CATALOG_SEATS=100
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
