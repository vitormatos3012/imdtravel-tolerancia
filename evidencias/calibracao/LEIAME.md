# Calibração dos parâmetros (passo 8)

Medida em 2026-11-28 sobre o código do passo 7b, sem falha ligada, salvo onde indicado.
Cada valor final aparece no `docker-compose.yml` (fonte) e, igual, como padrão em `config.py`.

## Arquivos

- `medida-carga.txt`: `tests/parte2/medir-carga.sh` (3 rodadas de 25 compras simultâneas).
- `medida-carga-50.txt`: o mesmo com 50 simultâneas (o limite `MAX_INFLIGHT`).
- `medida-disjuntor.txt`: `tests/parte2/medir-disjuntor-flight.sh` (limiares 3 e 2 sob Tempo).
- `regressao-calibracao.txt`: `tests/parte2/rodar-todos.sh` com os valores finais.

## Tempos medidos por endpoint (ms, visto pelo IMDTravel)

| Endpoint | 25 simult. p50 / p95 / máx. | 50 simult. p50 / p95 / máx. |
|---|---|---|
| `/flight` | 48 / 77 / 83 | 29 / 96 / 105 |
| `/convert` | 53 / 69 / 73 | 20 / 66 / 83 |
| `/bonus` | 4 / 57 / 62 | 4 / 52 / 56 |
| `/sell` | 601 / 887 / 917 | 616 / 886 / 951 |
| compra inteira | 934 / 1580 / 1878 | 947 / 1319 / 1739 |

O `/sell` tem latência própria entre 0,4 e 0,95 s e **não cresce com a carga** (25 → 50
simultâneas deixou p95 e máximo praticamente iguais).

## Decisões

| Parâmetro | Valor | Motivo (medida) |
|---|---|---|
| `FLIGHT_TIMEOUT_MS` | 1000 | máx. 105 ms sob 50 simultâneas: 9,5× de folga; detecta Tempo (3 s) em 1 s |
| `CONVERT_TIMEOUT_MS` | 500 (2 tentativas) | máx. 83 ms: 6× de folga; duas tentativas cobrem falha isolada |
| `SELL_TIMEOUT_MS` | **2000** (era 1500) | máx. 951 ms. 1500 dava só 1,6× de folga: numa máquina mais lenta um `/sell` bom viraria "incerto". 2000 dá 2,1× e a resposta sob Omissão sai em cerca de 2,1 s, longe do prazo de 4,5 s |
| `SELL_MIN_START_MS` | 1000 | é o teto observado do `/sell` (951 ms) com folga pequena: não inicia venda que provavelmente não termina |
| `BONUS_INLINE_TIMEOUT_MS` | 800 | máx. 62 ms; sem tempo ou sem resposta, o bônus vai para a fila |
| `BONUS_BACKOFF_INITIAL_MS` / `_MAX_MS` | 500 / 10000 | com o Fidelity de volta, os 5 bônus foram creditados em até 6 s (p5); o teto de 10 s é a duração da janela de crash |
| `BREAKER_THRESHOLD` | **2** (era 3) | sob Tempo em `/flight`: limiar 3 deixou 5 de 10 chamadas chegarem ao AirlinesHub (5 compras de 1,5 a 1,9 s); limiar 2 deixou 3 (3 compras lentas, máximo 1,6 s) |
| `BREAKER_LEAK_PER_S` | 0,1 | falhas espaçadas por mais de 10 s não somam; rajada abre |
| `BREAKER_OPEN_S` | 10 | igual à janela de crash do Fidelity; no p7 a recuperação foi imediata (1 s) |
| `MAX_INFLIGHT` | 50 | com 50 simultâneas o maior tempo foi 1,7 s; com 80, as excedentes receberam 503 `overloaded` rápido |

Custo do limiar 2: duas falhas seguidas já abrem o disjuntor por 10 s. Aberto, o de `/flight`
e o de `/convert` só fazem a compra usar o cache (201 degradado, P6); o de `/sell` recusa
com 503 sem vender; o de `/bonus` manda o bônus para a fila. Nenhum desses caminhos viola
P2, P3, P4 ou P5.

## Comportamento do Fidelity sob Crash (medido nos logs dele)

Com `FAULT_BONUS_P=1`, a cada `POST /bonus` que chega depois do fim da janela de 10 s abre
outra janela. Enquanto houver tentativas, o Fidelity não aceita nenhum bônus; ao desligar a
falha, os bônus pendentes são creditados uma vez cada (p5).
