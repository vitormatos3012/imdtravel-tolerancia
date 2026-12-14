# IMDTravel — Parte 3: explicar e demonstrar a tolerância a falhas

Projeto da disciplina DIM0534 (Tópicos Especiais em Engenharia de Software IV, T01, 2026.2). A Parte 3 não altera o IMDTravel: ela explica os mecanismos de tolerância a falhas da Parte 2 e compara, com as quatro falhas ligadas ao mesmo tempo, a versão sem tolerância (tag `BASELINE`) com a versão tolerante (tag `FAULT-TOLERANT`).

## Entrega — Parte 3 (`imdtravel-tolerancia`)

- **Disciplina:** DIM0534 - TÓPICOS ESPECIAIS EM ENGENHARIA DE SOFTWARE IV - T01 (2026.2)
- **Vídeo da apresentação:** https://www.youtube.com/watch?v=SN3DECwKqxs
- **Título no YouTube:** imdtravel (Parte 3) | DIM0534 (2026.2) | Joao Vitor Matos de Souza e Tanhleno Teixeira de Sousa
- **Duração:** 22:45 no YouTube (`1364.533333 s` no arquivo local, dentro da faixa de 17:00 a 23:00)
- **Relatório (PDF):** [`apresentacao.pdf`](apresentacao.pdf), os slides apresentados no vídeo (fonte em `apresentacao.tex`)

### Equipe

| Discente | Curso | Matrícula | Usuário | E-mail |
|---|---|---|---|---|
| JOAO VITOR MATOS DE SOUZA | CIÊNCIA DA COMPUTAÇÃO/CCET | 20260042304 | `vitor.matos.115` | vitor.matos.115@ufrn.edu.br |
| TANHLENO TEIXEIRA DE SOUSA | ENGENHARIA DE SOFTWARE/CCET | 20250050797 | `tanhleno.sousa.108` | tts.tanhleno@gmail.com |

### Capítulos do vídeo

- `00:00`: Parte 1 — Slides 1 a 21 (JOAO VITOR MATOS DE SOUZA)
- `14:14`: Parte 2 — Slides 22 a 33 (TANHLENO TEIXEIRA DE SOUSA)

### O que o vídeo cobre

| Slides | Conteúdo |
|---|---|
| 1–3 | Capa, os nove mecanismos (M1–M9) com os padrões do catálogo de HANMER e as propriedades P1–P7, e o caminho de uma compra |
| 4–20 | Cada mecanismo, em dois slides: funcionamento e parâmetros; código e limitações |
| 21 | Procedimento da comparação e execução real de `python3 evidencias/comparar.py` com as duas versões |
| 22–24 | Tabela de comparação das três rodadas oficiais e falhas efetivamente injetadas |
| 25–29 | Eventos do log da versão tolerante, trechos de log com `X-Correlation-Id` e a conferência entre log e balanço |
| 30 | Demonstrações **complementares**, fora da rodada unificada: rajada (controle de admissão), recuperação de órfãs e `p1-prazo.sh` |
| 31–32 | Ligação entre cada diferença e o mecanismo que a explica; avaliação, incluindo o que não melhorou como esperado |
| 33 | Ordem em que os mecanismos agem em `POST /buyTicket` |

## Sumário

1. [Pré-requisitos e tags](#1-pré-requisitos-e-tags)
2. [Como rodar a comparação contra as duas versões](#2-como-rodar-a-comparação-contra-as-duas-versões)
3. [Parâmetros usados](#3-parâmetros-usados)
4. [Resultados](#4-resultados)
5. [Os mecanismos e onde estão no código](#5-os-mecanismos-e-onde-estão-no-código)
6. [Evidência de cada mecanismo em ação](#6-evidência-de-cada-mecanismo-em-ação)
7. [Da diferença ao mecanismo](#7-da-diferença-ao-mecanismo)
8. [Limitações declaradas](#8-limitações-declaradas)
9. [Onde estão as evidências](#9-onde-estão-as-evidências)
10. [Atendimento à especificação da Parte 3](#10-atendimento-à-especificação-da-parte-3)

## 1. Pré-requisitos e tags

Docker com Docker Compose v2, Python 3 (o `comparar.py` não usa dependências externas), `git`, `curl` e `jq` (estes dois, para os scripts de `tests/parte2/`). No Windows, use o WSL. As imagens das dependências são as da tag `parte2`, e o download exige rede.

As duas tags continuam existindo e funcionando, porque a comparação depende delas:

```
git tag -l BASELINE FAULT-TOLERANT
git rev-parse --short 'BASELINE^{commit}' && git rev-parse --short 'FAULT-TOLERANT^{commit}'
```

Os commits usados na comparação são `485d086` (BASELINE) e `cca2c4e` (FAULT-TOLERANT).

## 2. Como rodar a comparação contra as duas versões

O procedimento é um único script, `evidencias/comparar.py`, que executa o mesmo procedimento contra as duas tags, sem exigir edição de código. Na raiz do repositório:

```
python3 evidencias/comparar.py
```

O que o script faz:

1. Cria um `git worktree` temporário para `BASELINE` e outro para `FAULT-TOLERANT`.
2. Constrói o IMDTravel de cada versão e sobe projetos Docker Compose isolados na porta `18080`, com `IMAGE_TAG=parte2` e `CATALOG_SEATS=100`.
3. Antes de cada versão, deixa o estado limpo: `down -v --remove-orphans` seguido de `up -d --wait --force-recreate` (`evidencias/comparar.py:208-209`). No fim, `down -v --remove-orphans` (`:436`). As dependências são recriadas e `/sales` e o SQLite começam vazios.
4. Liga as quatro falhas ao mesmo tempo, com os mesmos valores nas duas versões, dispara as 300 compras (uma a cada 0,2 s), espera 90 s para o Fidelity voltar e os bônus pendentes serem creditados, e lê o estoque dos 21 pares (voo, dia).
5. Coleta `/sales`, `/points`, o estoque e os logs JSON, e imprime a tabela comparativa, seguida das falhas injetadas, dos parâmetros e da máquina.

As saídas ficam em `evidencias/comparacao/<AAAAMMDD-HHMMSS>/` (o script imprime o caminho na última linha). As duas versões respondem 404 em `GET /status`; por isso as evidências vêm dos logs estruturados (`log-imdtravel.jsonl`), de `/sales`, de `/points` e do estoque.

**Demonstrações complementares** (slide 30):

```
# rajada: 150 compras simultâneas (controle de admissão)
INTERVALO=0 COMPRAS=150 python3 evidencias/comparar.py

# recuperação de órfãs (kill do container com a venda em voo, restart, repetição)
python3 evidencias/orfas.py

# orçamento de prazo: 6 casos com pausas e as 4 falhas
./tests/parte2/p1-prazo.sh
```

**Consultar os logs de uma rodada** (use o log da versão tolerante que o `find` mostrar):

```
find evidencias/comparacao/20261210-101031 -name 'log-imdtravel.jsonl'
grep -F '"cmp101031-0016"' <caminho do log-imdtravel.jsonl da FAULT-TOLERANT>
```

**Alternativa manual por propriedade (Parte 2).** Os scripts `p1` a `p7` rodam contra uma versão por vez. Para a BASELINE:

```
git worktree add ../imdtravel-baseline BASELINE
cp docker-compose.yml cenario.sh ../imdtravel-baseline/
mkdir -p ../imdtravel-baseline/tests && cp -r tests/parte2 ../imdtravel-baseline/tests/
cd ../imdtravel-baseline && docker compose up -d --build --wait && ./tests/parte2/rodar-todos.sh baseline
```

Para a FAULT-TOLERANT, na raiz do repositório: `docker compose up -d --build --wait && ./tests/parte2/rodar-todos.sh <nome>`.

## 3. Parâmetros usados

| Item | Valor |
|---|---|
| Tempo, `GET /flight` (AirlinesHub) | `FAULT_FLIGHT_P=0.02`, `FAULT_FLIGHT_TTL_SEC=6` |
| Omissão, `POST /sell` (AirlinesHub) | `FAULT_SELL_P=0.02`, `FAULT_SELL_TTL_SEC=4` |
| Resposta, `GET /convert` (Exchange) | `FAULT_CONVERT_P=0.1`, `FAULT_CONVERT_TTL_SEC=0` |
| Crash, `POST /bonus` (Fidelity) | `FAULT_BONUS_P=0.04`, `FAULT_BONUS_TTL_SEC=4` |
| Volume e catálogo | `COMPRAS=300`, `INTERVALO=0.2` (carga fixa; a concorrência máxima observada é resultado, não parâmetro), `CATALOG_SEATS=100` |
| Espera e prazos | `ESPERA_S=90`, `CLIENTE_TIMEOUT_S=120.0`, prazo da compra 5000 ms |
| Imagens das dependências | `IMAGE_TAG=parte2` nas duas versões |
| Commits | BASELINE `485d086`, FAULT-TOLERANT `cca2c4e` |
| Máquina das rodadas oficiais | Linux 7.0.0-42-generic x86_64, 16 CPUs, 22,9 GiB, Python 3.12.3, Docker 29.1.3, Compose 2.40.3 |

A execução do slide 21 (`evidencias/comparacao/20261213-153019`, pasta local não versionada neste repositório) usou os mesmos parâmetros na mesma máquina, com o kernel `7.0.0-44-generic`.

Os valores e as justificativas dos parâmetros de cada mecanismo (prazos, limiares, idades máximas, tamanhos de fila) estão na seção "Parâmetros: valor e justificativa" de [`README-parte2.md`](README-parte2.md) (também preservado na tag `FAULT-TOLERANT`).

## 4. Resultados

### 4.1 Rodadas oficiais (300 compras por versão)

Pastas: rodada 1 `evidencias/comparacao/20261210-100436`, rodada 2 `20261210-101031`, rodada 3 `20261210-101627`. Cada célula mostra BASELINE / FAULT-TOLERANT.

| Medida | Rodada 1 | Rodada 2 | Rodada 3 |
|---|---|---|---|
| Compras tentadas | 300 / 300 | 300 / 300 | 300 / 300 |
| Concluídas (201) | 137 / 165 | 127 / 205 | 97 / 104 |
| 200 `unknown` | 0 / 24 | 0 / 24 | 0 / 38 |
| 500 | 163 / 0 | 173 / 0 | 203 / 0 |
| 503 | 0 / 111 | 0 / 71 | 0 / 158 |
| 409, 502, 504, sem resposta | 0 / 0 | 0 / 0 | 0 / 0 |
| Tempo médio (ms) | 2248 / 630 | 1661 / 732 | 3091 / 532 |
| Tempo p95 (ms) | 6628 / 2025 | 5277 / 2025 | 8288 / 2024 |
| Tempo máximo (ms) | 10075 / 3184 | 6918 / 3038 | 10089 / 2257 |
| Acima de 5000 ms | 40 / 0 | 17 / 0 | 67 / 0 |
| Concorrência máxima | 46 / 14 | 32 / 12 | 38 / 11 |
| Vendas com taxa inválida em `/sales` | 12 / 0 | 12 / 0 | 5 / 0 |
| Assentos consumidos | 300 / 189 | 300 / 229 | 300 / 142 |
| Assentos sem venda registrada | 163 / 24 | 173 / 24 | 203 / 38 |
| Bônus devidos (vendas em `/sales`) | 137 / 165 | 127 / 205 | 97 / 104 |
| Bônus creditados (entradas em `/points`) | 143 / 165 | 133 / 205 | 98 / 104 |
| Créditos sem 201 | 6 / 0 | 6 / 0 | 1 / 0 |
| Créditos duplicados | 0 / 0 | 0 / 0 | 0 / 0 |

Falhas efetivamente injetadas (BASELINE / FAULT-TOLERANT):

| Falha | Rodada 1 | Rodada 2 | Rodada 3 |
|---|---|---|---|
| Tempo `/flight` | 90 / 31 | 61 / 35 | 134 / 16 |
| Omissão `/sell` | 89 / 24 | 82 / 24 | 141 / 38 |
| Resposta `/convert` | 32 / 12 | 33 / 12 | 27 / 12 |
| Crash `/bonus` | 5 / 3 | 6 / 11 | 3 / 6 |

As quatro falhas ocorreram várias vezes nas duas versões. A versão tolerante sofreu menos Tempo e Omissão porque, com o disjuntor aberto, a chamada não chega à dependência.

### 4.2 Execução do slide 21 (`evidencias/comparacao/20261213-153019`, não versionada)

| Medida | BASELINE | FAULT-TOLERANT |
|---|---|---|
| Concluídas (201) | 184 | 73 |
| 200 `unknown` | 0 | 46 |
| 500 | 116 | 0 |
| 503 | 0 | 181 |
| Tempo médio / p95 / máximo (ms) | 2070 / 6009 / 6823 | 553 / 2030 / 2149 |
| Acima de 5000 ms | 35 | 0 |
| Vendas com taxa inválida | 18 | 0 |
| Assentos sem venda registrada | 116 | 46 |
| Bônus devidos / creditados | 184 / 186 | 73 / 73 |
| Créditos sem 201 | 2 | 0 |

Nesta execução a versão tolerante concluiu menos vendas que a BASELINE (73 contra 184): 181 compras foram recusadas com 503, antes de vender, e o sorteio levou mais Omissão para ela (46 contra 30). Nas três rodadas oficiais ocorreu o contrário. Nas três rodadas oficiais e na execução exibida no slide 21, a versão tolerante teve zero respostas 500, zero compras acima de 5000 ms e zero vendas com taxa inválida.

### 4.3 Demonstrações complementares (slide 30)

- **Rajada** (`evidencias/comparacao/20261210-102225`, `INTERVALO=0`, `COMPRAS=150`): concorrência máxima 150 nas duas versões. BASELINE: 6 respostas 201, 144 respostas 500, 45 compras acima de 5000 ms. FAULT-TOLERANT: 21 respostas 201, 29 respostas 200 `unknown`, 100 respostas 503, nenhum 500 e nenhuma compra acima do prazo. O log registra `admissao.recusou` 100 vezes, as requisições acima de `MAX_INFLIGHT = 50`. Aviso no `resumo.md` dessa pasta: a rodada se marca como `ESTA RODADA NAO VALE` porque a falha `Tempo /flight` não foi sorteada na versão tolerante (100 das 150 requisições foram recusadas na admissão com `MAX_INFLIGHT = 50` e as 50 restantes não atingiram `FAULT_FLIGHT_P=0.02`).
- **Recuperação de órfãs** (`evidencias/orfas/20261210-103502`, compra `orfa-1796909703`):
  1. Com `FAULT_SELL_P=1`, o container `imdtravel` é derrubado (`docker compose kill imdtravel`) com a venda em voo; o cliente fica sem resposta (`000`).
  2. Com `docker compose start imdtravel` e o mesmo volume SQLite, `recuperar_orfas()` emite `venda.incerta.recuperada`.
  3. A repetição do `POST /buyTicket` com o mesmo `X-Correlation-Id` recebe 200 com `outcome: "unknown"`, `degraded: true` e `degradations: ["sale-unconfirmed"]`, sem reenviar o `/sell`.
  4. Apenas um `/sell` chegou ao AirlinesHub, um assento foi consumido (20 para 19) e a compra não aparece em `GET /sales`.
- **Orçamento de prazo** (`./tests/parte2/p1-prazo.sh`, saída em `evidencias/p1-prazo.txt`): 6 casos, com pausas e as 4 falhas; resultado `== PASSOU`, tempo máximo 3047 ms (< 5000 ms), nenhum 500 e nenhum `000`.

## 5. Os mecanismos e onde estão no código

| Mecanismo | Padrões (HANMER) | Falha | Prop. | Código |
|---|---|---|---|---|
| M1 Orçamento de prazo | Acknowledgement (17), Shed Work at Periphery (52) | Tempo, Omissão | P1 | `imdtravel/app/prazo.py:33-45` |
| M2 Validação na fronteira | Error Containment Barrier (13), Complete Parameter Checking (14) | Resposta | P2, P4 | `imdtravel/app/clientes.py:47-61` |
| M3 Caches com idade máxima | Data Reset (41), Marked Data (56) | Tempo, Resposta | P6, P2 | `imdtravel/app/caches.py:26-38` |
| M4 Retentativa limitada | Limit Retries (35) | Resposta, Omissão, Crash | P3, P5, P6 | `imdtravel/app/compra.py:137-151` |
| M5 Idempotência e estado em SQLite | Checkpoint (37), What to Save (38), Remote Storage (39) | Omissão, queda do processo | P3, P4 | `imdtravel/app/estado.py:182-196` |
| M6 Resposta honesta | Marked Data (56), Final Handling (50), Error Handler (30) | todas | P4 | `imdtravel/app/compra.py:301-310` |
| M7 Bônus assíncrono e vigilância | 13, Deferrable Work (43), Queue for Resources (46), 37–39, Protective Automatic Controls (48), Watchdog (18), Restart (31) | Crash | P5 | `imdtravel/app/bonus_worker.py:67-78`, `docker-compose.yml:64` |
| M8 Disjuntor por dependência | Leaky Bucket Counter (27), Riding Over Transients (26), Realistic Threshold (19), Quarantine (28), Reassess Overload Decision (44) | todas, quando persistentes | P7, P1, P6 | `imdtravel/app/disjuntor.py:83-95` |
| M9 Controle de admissão | Protective Automatic Controls (48), Shed Load (49), Queue for Resources (46) | sobrecarga | P7, P1 | `imdtravel/app/admissao.py:9-27` (`MAX_INFLIGHT = 50`: `imdtravel/app/config.py:172`, `docker-compose.yml:94`) |

Ordem em que agem numa compra: leitura e validação do JSON da requisição, admissão (M9), prazo (M1), idempotência (M5), `GET /flight` e `GET /convert` com disjuntor, validação e cache (M8, M2, M3, M4), portão antes da venda, `POST /sell` sem repetição (M4, M5, M6), `POST /bonus` na hora ou na fila (M7) e a resposta honesta (M6).

## 6. Evidência de cada mecanismo em ação

Exemplos reais do `log-imdtravel.jsonl` da versão tolerante, na rodada 2 (`evidencias/comparacao/20261210-101031`), da rajada (`20261210-102225`) e da demonstração de órfãs (`evidencias/orfas/20261210-103502`). Para ver cada compra: `grep -F '"<cid>"' <log>`.

| Mecanismo | `cid` | Evento e o que mostra |
|---|---|---|
| M1 prazo | `cmp101031-0016` | `dependencia.falha` no `/flight`, `read timeout=1.9997 s`, cortado em 2003,4 ms; resposta 503 em 2004,14 ms |
| M2 validação | `cmp101031-0024` | `dependencia.resposta` do `/convert` com status 200 e `motivo: taxa_invalida` |
| M3 cache | `cmp101031-0022` | `compra.degradada` com `price-from-cache` |
| M3 cache | `cmp101031-0027` | `compra.degradada` com `price-from-cache`, `rate-from-cache` e `bonus-deferred` |
| M4 retentativa | `cmp101031-0024` | 2ª tentativa ao `/convert`, 107 ms depois, retorna `ok` |
| M4 e M5 `/sell` sem repetição | `cmp101031-0081` | `venda.incerta` (`motivo: timeout`): resposta 200 `unknown`, `/sell` não repetido |
| M5 idempotência | `orfa-1796909703` | `venda.incerta.recuperada` na subida e `compra.repetida` com `estado: UNCERTAIN` |
| M6 resposta honesta | `cmp101031-0027` e `cmp101031-0081` | degradações declaradas no 201; venda incerta declarada no 200 `unknown` |
| M7 bônus | `cmp101031-0002` | `compra.degradada` com `bonus-deferred` e `bonus.adiado` (`motivo: conexao_interrompida`) |
| M7 bônus | `cmp101031-0144` | `bonus.escalonado` na 5ª tentativa e `bonus.creditado` na 10ª, 51 s depois |
| M8 disjuntor, alvo `bonus` | `cmp101031-0004`, `-0006`, `-0057` | `disjuntor.abriu` (nível 2,97), `disjuntor.recusou`, `disjuntor.meio_aberto` e `disjuntor.fechou` |
| M8 disjuntor, alvo `sell` | `cmp101031-0144` | `disjuntor.meio_aberto` e `disjuntor.fechou` em 588 ms |
| M9 admissão | `cmp102225-0050` | `admissao.recusou` com `em_andamento: 50` |

Contagens de eventos no log da versão tolerante, por rodada oficial:

| Evento | Rodada 1 | Rodada 2 | Rodada 3 |
|---|---|---|---|
| `compra.degradada` | 123 | 203 | 103 |
| `venda.incerta` | 24 | 24 | 38 |
| `bonus.adiado` | 88 | 697 | 318 |
| `bonus.creditado` (worker) | 32 | 183 | 92 |
| `disjuntor.abriu` (flight / convert / sell / bonus) | 4 / 4 / 2 / 1 | 4 / 4 / 2 / 4 | 2 / 4 / 3 / 3 |
| `disjuntor.recusou` (flight / convert / sell / bonus) | 171 / 160 / 111 / 29 | 161 / 197 / 53 / 175 | 100 / 162 / 158 / 85 |

## 7. Da diferença ao mecanismo

Somando as três rodadas oficiais (BASELINE / FAULT-TOLERANT):

| Diferença | BASELINE | FAULT-TOLERANT | Mecanismo |
|---|---|---|---|
| Compras acima do prazo | 124 | 0 | M1 (orçamento), M8 (aberto não espera) |
| Respostas 500 | 539 | 0 | M2 (`ConversionSyntax` barrado na fronteira), M6 (desfecho definido), M7 (bônus não derruba a compra) |
| Vendas com taxa inválida | 29 | 0 | M2 (validação), M3 (cache só com dado válido) |
| Créditos de bônus sem 201 | 13 | 0 | M2 recusa antes de vender; na BASELINE, taxa não numérica dá 500 depois do `/sell` e do `/bonus` |
| Assentos sem venda registrada | 539 | 86 | M4 (`/sell` sem repetição), M5, M6 e M7 (na BASELINE, parte dos 500 ocorre em `/bonus` após `/sell`); os 86 são 200 `unknown` declarados |
| Bônus das vendas 201 | — | 474 de 474 | M7 (fila persistente e reconciliação por `/points`), sem duplicados |
| Concluídas (201) | 361 | 474 | M3 (cache), M4 (2ª tentativa), M7 (bônus adiado) |
| Recusas 503 | 0 | 340 | M8 (sobretudo `/sell`), M1, M3 com cache frio: recusa antes de vender |
| Chamadas atingidas por Tempo / Omissão | 285 / 312 | 82 / 86 | M8: com o disjuntor aberto a chamada não chega à dependência |
| Rajada (complementar): respostas 500 | 144 | 0 | M9 (100 recusas `overloaded` na borda) |

Achado na BASELINE: quando o Exchange retorna taxa não numérica (`abc`, `5,50`), o HTTP 500 (`decimal.ConversionSyntax`) ocorre depois de o assento já ter sido vendido no `/sell` e o bônus creditado no `/bonus`. Isso contraria a expectativa de que a taxa não numérica produzisse HTTP 500 antes de vender.

## 8. Limitações declaradas

- **O `BonusWorker` não passa pelo disjuntor:** com o disjuntor `bonus` aberto, ele continua tentando consultar `/points` e creditar `/bonus` no seu próprio ritmo.
- **4xx em `/bonus` é reagendado sem fim:** o worker registra `bonus.rejeitado` e deixa o item pendente na fila.
- **O `Prazo` começa em `comprar()`**, e não na chegada da requisição: o que se gasta antes disso só fica coberto pela margem de 500 ms.
- **Watchdog:** o `healthcheck` do compose chama `/health` a cada 5 s e, se a thread do worker morreu, o `/health` a reinicia. Mas um worker que não volte (`bonus_worker_dead`, 503) não reinicia o container: `restart: unless-stopped` só age quando o processo termina, e o estado `unhealthy` não dispara reinício.
- **Caches e disjuntores ficam em memória:** depois de um reinício, o cache começa frio, e a compra recebe um 503 honesto.
- **A sonda do disjuntor do `/sell` é uma compra real,** que pode consumir um assento.
- **Sem `X-Correlation-Id`,** a requisição recebe um id novo e não é idempotente.
- **Custo de disponibilidade:** o disjuntor do `/sell` abre na terceira falha e fica 10 s aberto; sob Omissão isso gera recusas 503 (158 na rodada 3, 181 na execução do slide 21), aceitas para não vender às cegas.
- **Parte do ganho vem de evitar a falha,** e não só de tolerá-la: com o disjuntor aberto, menos requisições caem dentro das janelas de Tempo e Omissão.

## 9. Onde estão as evidências

| Caminho | Conteúdo |
|---|---|
| `evidencias/comparar.py` | Script da comparação entre as duas versões |
| `evidencias/orfas.py` | Demonstração complementar de recuperação de órfãs |
| `evidencias/comparacao/20261210-100436`, `20261210-101031`, `20261210-101627` | Rodadas oficiais 1, 2 e 3 |
| `evidencias/comparacao/20261210-102225` | Rodada complementar de rajada |
| `evidencias/comparacao/20261213-153019` | Execução exibida no slide 21 (pasta local não versionada neste repositório; valores consolidados na seção 4.2) |
| `evidencias/orfas/20261210-103502` | Saída da demonstração de órfãs |
| `evidencias/p1-prazo.txt` | Saída do `p1-prazo.sh` |
| `tests/parte2/` | Scripts `p1` a `p7` e `rodar-todos.sh`; saídas em `tests/parte2/fault-tolerant/` |
| `evidencias/baseline/`, `evidencias/fault-tolerant/`, `evidencias/calibracao/` | Evidências da Parte 2 |

Cada pasta de `evidencias/comparacao/` guarda as saídas de uma execução, incluindo o `log-imdtravel.jsonl` da versão tolerante, de onde saem os trechos da seção 6.

## 10. Atendimento à especificação da Parte 3

| Exigência | Onde |
|---|---|
| Explicar cada mecanismo: nome e padrão, falha tratada, funcionamento, código, parâmetros e limitações | Vídeo, slides 4–20; seções 5 e 8 |
| As duas versões, com o mesmo procedimento, sem editar código | Seção 2; `evidencias/comparar.py` |
| Todas as falhas ligadas, com os mesmos `p` e `ttlSec` nas duas versões | Seção 3 |
| Mesmos parâmetros, mesmas imagens (`parte2`), mesma máquina e estado limpo antes de cada execução | Seções 2 e 3; `evidencias/comparar.py:208-209` e `:436` |
| Pelo menos 100 compras por execução e mais de uma simultânea | 300 compras por versão; concorrência máxima de 11 a 46 (seção 4.1) |
| Tabela de comparação das duas versões | Seção 4 |
| Evidência de cada mecanismo agindo, com `X-Correlation-Id` | Seção 6; vídeo, slides 25–29 |
| Ligação entre as diferenças e os mecanismos | Seção 7; vídeo, slide 31 |
| Avaliação: o que melhorou e o que não melhorou como esperado | Seções 4.2, 7 e 8; vídeo, slide 32 |
| Vídeo de cerca de 20 minutos (17 a 23), com execução real das duas versões | Link no início deste arquivo; 22:45; slide 21 |
| Scripts e saídas em `evidencias/`, README com como rodar, parâmetros e link do vídeo | Seções 2, 3 e 9; cabeçalho |
| Tags `BASELINE` e `FAULT-TOLERANT` existindo e funcionando | Seção 1 |
