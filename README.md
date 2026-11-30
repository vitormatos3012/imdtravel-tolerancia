# IMDTravel — Parte 2 (versão tolerante a falhas)

Projeto da disciplina DIM0534 (Tópicos Especiais em Engenharia de Software IV, turma T01, 2026.2).

Esta é a versão **FAULT-TOLERANT** do IMDTravel, o serviço de venda de passagens da Parte 1. Só o IMDTravel mudou: AirlinesHub, Exchange e Fidelity são os serviços do professor (imagens `parte2`, com injeção de falhas desligada por padrão) e não têm réplica. A tag `BASELINE` continua marcando a versão da Parte 1, sem tolerância a falhas; a tag `FAULT-TOLERANT` marca esta.

## Membros da equipe

 - João Vitor Matos de Souza
 - Tanhleno Teixeira de Sousa

## Linguagem e framework

 - Python 3.12 (imagem `python:3.12-slim`)
 - Flask 3.1.3 (servidor embutido, com `threaded=True`, um processo) e `requests` 2.34.2, versões fixas em `imdtravel/requirements.txt`
 - SQLite (biblioteca padrão do Python) para o estado das compras
 - Docker e Docker Compose v2

## Sumário

1. [Como executar](#1-como-executar)
2. [O que o serviço promete](#2-o-que-o-serviço-promete)
3. [Como uma compra é tratada](#3-como-uma-compra-é-tratada)
4. [Parâmetros: valor e justificativa](#4-parâmetros-valor-e-justificativa)
5. [Rastreabilidade: propriedade, padrão, código e teste](#5-rastreabilidade-propriedade-padrão-código-e-teste)
6. [Evidências](#6-evidências)
7. [Limites conhecidos](#7-limites-conhecidos)
8. [Padrões considerados e não adotados](#8-padrões-considerados-e-não-adotados)
9. [Estrutura do repositório e logs](#9-estrutura-do-repositório-e-logs)
10. [Parte 1 e catálogo usado nos testes](#10-parte-1-e-catálogo-usado-nos-testes)

---

## 1. Como executar

Requisitos: Docker com Docker Compose v2, `curl` e `jq` (estes dois, para os scripts de teste). No Windows, use o WSL.

```
docker compose up -d --build --wait
docker compose ps
curl -s localhost:8080/health
```

Os quatro serviços devem aparecer como `(healthy)`. Só o IMDTravel é acessível do computador, em `http://localhost:8080` (outra porta: `IMDTRAVEL_HOST_PORT=9090 docker compose up -d --build --wait`). Para derrubar tudo e apagar o estado e o registro de vendas: `docker compose down -v`.

Uma compra de exemplo:

```
curl -i -H 'Content-Type: application/json' -H 'X-Correlation-Id: exemplo-1' \
     -d '{"flight":"IMD100","day":"2026-12-01","user":"ana"}' \
     localhost:8080/buyTicket
```

**Testes unitários** (139 testes, sem rede e sem Docker além do container que já contém o código):

```
docker compose exec -T imdtravel python -m unittest discover -s tests
```

**Regressão do professor** (deve dar 40 passaram, 0 falharam, sem nenhuma falha ligada):

```
./testes.sh
```

**Um script por propriedade (P1 a P7)**, com as falhas ligadas pelo próprio script. O `rodar-todos.sh` roda os sete em sequência (uns 15 minutos) e guarda a saída de cada um em `tests/parte2/fault-tolerant/saida-<nome>-p<n>.txt`. O `<nome>` é o primeiro argumento do script (sem argumento, usa o usuário do sistema):

```
./tests/parte2/rodar-todos.sh seu-nome
./tests/parte2/p3-um-assento.sh     # ou um só
```

**Cenários do professor** (ligam uma falha, disparam compras e mostram o balanço):

```
./cenario.sh normal
./cenario.sh tempo        # /flight  (Tempo)
./cenario.sh omissao      # /sell    (Omissão)
./cenario.sh resposta     # /convert (Resposta)
./cenario.sh crash        # /bonus   (Crash)
```

**Ligar uma falha à mão** (variáveis do compose; `FAULT_<ENDPOINT>_P` é a probabilidade e `_TTL_SEC` a duração da janela):

```
FAULT_SELL_P=1 FAULT_SELL_TTL_SEC=5 docker compose up -d --force-recreate airlineshub
```

**Reproduzir a evidência do BASELINE sob falha** (a tag não é alterada; o compose da tag é da Parte 1 e não repassa `FAULT_*`, então usa-se o compose desta versão com o código da tag):

```
git worktree add ../imdtravel-baseline BASELINE
cp docker-compose.yml cenario.sh ../imdtravel-baseline/
mkdir -p ../imdtravel-baseline/tests && cp -r tests/parte2 ../imdtravel-baseline/tests/
cd ../imdtravel-baseline && docker compose up -d --build --wait && ./tests/parte2/rodar-todos.sh baseline
```

---

## 2. O que o serviço promete

Rotas:

| Rota | Descrição |
|---|---|
| `POST /buyTicket` | Corpo JSON `{flight, day, user}`. Cabeçalho opcional `X-Correlation-Id` (devolvido em todas as respostas). |
| `GET /sales` | Lista JSON das vendas **confirmadas**. |
| `GET /health` | 200 `{"status":"ok","uptimeS":N}` ou 503 `{"status":"down","reason":"..."}`. Também reinicia o worker de bônus se a thread dele morreu. |

Respostas de `POST /buyTicket`:

| Status | Quando | Corpo |
|---|---|---|
| **201** | Venda confirmada | `transactionId, flight, day, user, valueUSD, valueBRL, rate, rateAsOf, bonus`; se houve degradação, também `degraded: true` e `degradations` |
| **200** | Não se sabe se a venda aconteceu (`/sell` sem confirmação) | `outcome: "unknown"`, `message`, `correlationId`, `flight`, `day`, `user`, `degraded: true`, `degradations` terminando em `sale-unconfirmed`. Sem `transactionId` e sem valores: **não é uma venda confirmada** e a venda não aparece em `/sales`. A mensagem manda não repetir a compra |
| **503** | Certeza de que **nada foi vendido** | `error`, `outcome: "not-sold"`, `correlationId`, e sempre o cabeçalho `Retry-After` (todo 503 de `/buyTicket` o leva). `error` ∈ {`price-unavailable`, `rate-unavailable`, `no-time`, `sell-unavailable`, `overloaded`}. O caso `purchase-in-progress` (mesma compra ainda em andamento) também é 503, sem `outcome` |
| **409** | Esgotado | `{"error":"sold-out"}` |
| **404** | Voo ou dia inexistente | `{"error":"not-found"}` |
| **400** | Corpo ilegível ou campo ausente, vazio ou que não seja texto | `{"error":"invalid-request"}` |
| **500** | Só para um erro inesperado do nosso código (bug); nenhuma falha de dependência produz 500 | `{"error":"internal-error"}` |

Valores de `degradations`:

| Valor | Significado |
|---|---|
| `price-from-cache` | O preço veio do cache (o `/flight` falhou ou estava lento) |
| `rate-from-cache` | A taxa veio do cache; `rateAsOf` mostra a data real da taxa |
| `bonus-deferred` | O bônus entrou numa fila e será creditado depois |
| `sale-unconfirmed` | O `/sell` não confirmou (só no 200 `unknown`) |

**Atenção a um cliente que trate todo 200 como sucesso:** o 200 `unknown` não é uma compra feita. O corpo declara `outcome:"unknown"` e `degraded:true`, e a mensagem manda não repetir a compra e consultar o suporte com o `correlationId`.

As propriedades da especificação:

| | Propriedade |
|---|---|
| P1 | A resposta sai em até 5000 ms |
| P2 | Nenhum valor inválido (taxa fora de `[5,00; 6,00]`, `NaN`, zero, negativa, absurda) chega a uma resposta ou ao registro de vendas |
| P3 | No máximo um assento por compra, mesmo com repetição |
| P4 | A resposta é honesta: 201 só para venda confirmada, 503 só se nada foi vendido, 200 `unknown` na dúvida |
| P5 | O Fidelity não é essencial: bônus nunca derruba a compra, e todo bônus devido é creditado depois, uma vez |
| P6 | Sob Tempo (`/flight`) ou Resposta (`/convert`), a compra continua com dado do cache dentro da idade máxima |
| P7 | Falhar rápido e voltar sozinho |

---

## 3. Como uma compra é tratada

```
POST /buyTicket
  │  validação de entrada (400)
  │  admissão: MAX_INFLIGHT em andamento? → 503 overloaded (+ Retry-After), antes de qualquer trabalho
  ▼
comprar():  o prazo (5000 ms − margem de 500 = 4500 ms) começa aqui
  0. idempotência: a chave (cid, voo, dia, usuário) já existe? → devolve a MESMA resposta guardada
  1. GET  /flight   timeout = min(1000 ms, restante − reserva); sem resposta → preço do cache
                    (cache frio ou vencido → 503 price-unavailable)
  2. GET  /convert  até 2 tentativas com recuo curto; resposta inválida conta como falha;
                    sem taxa válida → taxa do cache (vencida ou fria → 503 rate-unavailable)
  3. POST /sell     UMA tentativa, nunca repetida. Só começa se restam ≥ 1000 ms.
                    ok → 201 | 409 → sold-out | recusa certa → 503 | dúvida → 200 unknown
  4. POST /bonus    tenta na hora (até 800 ms); se falhar, vai para a fila persistente
                    e a compra responde 201 com bonus-deferred
```

Pontos centrais:

- **Orçamento de prazo.** `Prazo` (`prazo.py`) nasce na primeira instrução de `comprar()`, depois da leitura do JSON e do controle de admissão; o que se gasta antes disso fica dentro da margem de 500 ms. Cada chamada recebe `min(tempo nominal, tempo restante − reserva)`, em que a reserva é o que os passos seguintes ainda vão precisar. Se não sobrar tempo, a chamada nem sai (e se for o `/sell`, a resposta é 503 `no-time`, porque nada foi vendido).
- **`/sell` nunca é repetido.** Uma repetição poderia vender dois assentos (P3). Se a resposta não chega (silêncio, conexão cortada, 5xx), não sabemos se a venda ocorreu: a resposta é 200 `unknown`, a linha fica `UNCERTAIN` e a mesma compra repetida devolve a mesma resposta, sem chamar o `/sell` de novo. Só há certeza de que nada foi vendido quando a falha é classificada como "segura" (conexão recusada, `ConnectTimeout`, ou o AirlinesHub recusa o pedido com 4xx) ou quando o disjuntor está aberto; aí a resposta é 503.
- **Estado em SQLite** (`/data/imdtravel.db`, no volume `sales-data`, tabela `compras`, chave única `(cid, flight, day, user)`). Estados da compra: `SELLING`, `SOLD`, `UNCERTAIN`, `NOT_SOLD`. Se o processo cair com a compra em `SELLING`, na subida ela passa a `UNCERTAIN` (`recuperar_orfas`), pois não se sabe se o `/sell` aconteceu.
- **Bônus.** A tentativa na hora tem o tempo que sobra; se falhar, o bônus fica `PENDENTE` na mesma tabela e um worker em segundo plano o credita. Antes de enviar, o worker consulta `GET /points?user=` e só reenvia se o `cid` não estiver nas entradas (reconciliação, para não creditar duas vezes uma requisição que foi processada mas cuja resposta se perdeu). O recuo é exponencial com teto e jitter. A fila tem limite (`BONUS_QUEUE_MAX`); cheia, novas compras são recusadas com 503 `overloaded` **antes** de vender.
- **Disjuntores** por dependência (`flight`, `convert`, `sell`, `bonus`), de balde furado: cada falha enche o balde, que esvazia a taxa constante; ao atingir o limiar o disjuntor abre e nenhuma chamada sai por `BREAKER_OPEN_S`; depois deixa passar **uma** sonda, que fecha (sucesso) ou reabre (falha). Aberto, `/flight` e `/convert` usam o cache na hora; `/sell` recusa com 503 `sell-unavailable` sem vender; `/bonus` vai direto para a fila. A sonda do `/sell` é uma compra real (não existe endpoint inócuo), que consome no máximo um assento.
- **Recuperação.** O `/health` reinicia o worker se a thread dele morrer; o compose usa `restart: unless-stopped` no IMDTravel. Estado, fila e respostas guardadas estão no volume e sobrevivem ao reinício; caches e disjuntores são de memória e recomeçam vazios.

---

## 4. Parâmetros: valor e justificativa

Todos são variáveis de ambiente do serviço `imdtravel`, com o padrão declarado no `docker-compose.yml` (que é a fonte) e o mesmo padrão em `imdtravel/app/config.py`. Um valor inválido (por exemplo, texto onde se espera número) impede a subida do serviço, com mensagem que diz qual variável está errada. As medidas que sustentam os valores estão em [`evidencias/calibracao/`](evidencias/calibracao/LEIAME.md): 75 compras com 25 simultâneas e 150 com 50 simultâneas, sem falha.

Tempos normais medidos (ms, visto pelo IMDTravel, máximo entre as duas medições): `/flight` 105, `/convert` 83, `/bonus` 62, `/sell` 951 (varia entre 400 e 950 e **não cresce com a carga**). A compra inteira levou até 1878 ms.

| Variável | Valor | Justificativa |
|---|---|---|
| `DEADLINE_MS` | 5000 | P1: a resposta sai em até 5 s |
| `DEADLINE_MARGIN_MS` | 500 | Folga para o que o Python gasta fora das chamadas (serialização, escalonamento): o prazo interno é de 4500 ms |
| `FLIGHT_TIMEOUT_MS` | 1000 | Máximo medido 105 ms: 9,5× de folga. Com o cache frio, o `/flight` pode usar o tempo restante menos a reserva (2000 ms); medido no p1 caso a: 2007 ms |
| `CONVERT_TIMEOUT_MS` | 500 | Máximo medido 83 ms: 6× de folga |
| `CONVERT_MAX_ATTEMPTS` | 2 | A falha de Resposta é sorteada por requisição; uma segunda tentativa pode obter taxa válida. Mais que 2 gastaria prazo que o `/sell` precisa |
| `RETRY_BACKOFF_MS` / `RETRY_JITTER_MS` | 100 / 50 | Recuo curto, porque o prazo é de 5 s; o jitter evita tentativas sincronizadas |
| `SELL_TIMEOUT_MS` | 2000 | Máximo medido 951 ms. O valor inicial (1500) dava só 1,6× de folga: numa máquina mais lenta um `/sell` que daria certo viraria um 200 `unknown`. Com 2000 (2,1×), a resposta sob Omissão sai em cerca de 2,1 s, longe do prazo |
| `SELL_MIN_START_MS` | 1000 | É o teto observado do `/sell` (951 ms) com pequena folga: não se inicia uma venda que provavelmente não termina a tempo |
| `BONUS_INLINE_TIMEOUT_MS` | 800 | Máximo medido 62 ms. Só vale tentar na hora se o Fidelity responde rápido; senão, fila |
| `BONUS_BACKOFF_INITIAL_MS` / `BONUS_BACKOFF_MAX_MS` | 500 / 10000 | Não martelar o Fidelity ao voltar. O teto de 10 s é a duração da janela de crash do `cenario.sh`; medido: com o Fidelity de volta, os 5 bônus foram creditados em até 6 s |
| `BONUS_WORKER_TIMEOUT_MS` | 2000 | Fora do prazo da compra; só protege a thread do worker |
| `BONUS_QUEUE_MAX` | 1000 | Limite explícito da fila: cheia, recusa na admissão com 503 (tensão com P5, documentada nos limites) |
| `RATE_MIN` / `RATE_MAX` | 5.0 / 6.0 | Limites de câmbio do Exchange (`EXCHANGE_MIN`/`EXCHANGE_MAX` do compose). Taxa fora disso é inválida (P2) |
| `RATE_CACHE_MAX_AGE_S` | 60 | A taxa anda no máximo 0,3% a cada 10 s (`EXCHANGE_MAX_STEP_PCT`, `EXCHANGE_TICK_S`); em 60 s o desvio fica em cerca de 1,8%. Taxa mais velha não é usada (p6 caso c) |
| `PRICE_CACHE_MAX_AGE_S` | 3600 | O preço de `(voo, dia)` é determinístico; o teto existe porque P6 exige idade máxima declarada, e protege contra um catálogo alterado |
| `BREAKER_THRESHOLD` | 2 | Sob Tempo em `/flight` (10 compras, cache quente): limiar 3 deixou 5 chamadas chegarem ao AirlinesHub, com 5 compras de 1,5 a 1,9 s; limiar 2 deixou 3 chamadas, com 3 compras lentas (máx. 1,6 s). Como o balde vaza 0,1/s, a segunda falha leva o nível a pouco menos de 2 (1,9 se vier 1 s depois da primeira): na prática o disjuntor abre na **terceira** falha em poucos segundos. Custo: na Omissão do `/sell` isso deixa passar mais uma venda às cegas antes de abrir (o `cenario.sh omissao` mostra 4 respostas `unknown`); no `/flight` o caminho degradado é só o cache |
| `BREAKER_LEAK_PER_S` | 0,1 | Uma falha vaza em 10 s: falhas espaçadas não somam, rajada abre |
| `BREAKER_OPEN_S` | 10 | Igual à janela de falha típica do `cenario.sh`; no p7 a recuperação foi imediata |
| `MAX_INFLIGHT` | 50 | Acima das 25 compras simultâneas do `testes.sh`. Com 50 simultâneas o maior tempo foi 1,7 s; com 80, as excedentes receberam 503 `overloaded` na hora |
| `RETRY_AFTER_S` | 1 | Todo 503 diz quando voltar, para o cliente não repetir imediatamente |
| `PORT`, `SALES_DIR`, `DB_PATH` | 8080, `/data`, `/data/imdtravel.db` | Porta, diretório do volume e arquivo do estado |
| `AIRLINESHUB_URL`, `EXCHANGE_URL`, `FIDELITY_URL` | `http://<serviço>:8080` | Obrigatórias |

---

## 5. Rastreabilidade: propriedade, padrão, código e teste

Os padrões são os do catálogo HANMER, *Patterns for Fault Tolerant Software* (o número entre parênteses é o do padrão no catálogo). "Teste" lista os testes unitários (`imdtravel/tests/`) e o script de propriedade (`tests/parte2/`). Em `test_compra.py` os números 26 a 32 aparecem duas vezes (os testes dos disjuntores e os de robustez do SQLite); por isso esses testes são citados pelo nome.

| Propriedade | Padrão (HANMER) | Onde está no código | Teste |
|---|---|---|---|
| **P1** prazo de 5 s | *Acknowledgement* (17): timeout em cada chamada. *Shed Work at Periphery* (52): decidir na borda e recusar o que não cabe | `prazo.py` (`Prazo.timeout_ms`, `cabe`); `compra.py` (`comprar`: prazo criado na primeira instrução, reservas, recálculo depois de `iniciar_compra`); `clientes.py` (timeout em cada chamada) | `test_prazo.py`; `test_compra.py` (`test_11_…`, `test_22_…`, `test_29_prazo_esgotado_depois_do_insert…`); `p1-prazo.sh` |
| **P2** nenhum valor inválido | *Error Containment Barrier* (13) e *Complete Parameter Checking* (14): toda resposta de dependência é validada antes de qualquer uso. *Data Reset* (41): o cache só guarda dado já validado | `clientes.py` (`interpretar_taxa`, `_extrair_preco_voo`, `_extrair_transaction_id`); `compra.py` (`InvalidOperation` → 503, `price-unavailable`); `caches.py` | `test_validacao_taxa.py`; `test_clientes.py` (`test_obter_taxa_classificacoes`, `test_buscar_voo_classificacoes`); `test_compra.py` (`test_08_…`, `test_31_preco_fora_de_escala…`); `p2-valor-invalido.sh` |
| **P3** um assento | *Limit Retries* (35) com limite **zero** no `/sell`. Idempotência local por `(cid, voo, dia, usuário)` | `clientes.py` (`vender`: uma só tentativa); `estado.py` (`UNIQUE(cid, flight, day, user)`, `iniciar_compra`, `buscar`); `compra.py` (passo 0 e `_responder_de_linha`) | `test_clientes.py` (`test_vender_nao_retenta`); `test_estado.py` (`test_01`, `test_08`); `test_compra.py` (`test_16_…`, `test_17_…`, `test_18_…`, `test_19_…`, `test_32_repeticao_devolve_exatamente_os_mesmos_bytes…`); `p3-um-assento.sh` |
| **P4** resposta honesta | *Marked Data* (56): a resposta carrega a marca da degradação. *Final Handling* (50) e *Error Handler* (30): toda falha termina numa resposta definida, nunca num 500 | `resposta.py` (`corpo_201`, `corpo_202`, `recusa_503`, `json_exato`); `compra.py` (venda incerta, falha de SQLite depois do `/sell`, falha de `/sales`); `rotas.py` (`tratar_excecao_global`, `Retry-After`) | `test_resposta.py`; `test_resposta_202.py`; `test_compra.py` (`test_13_…`, `test_20_…`, `test_26_falha_de_sqlite…`, `test_27_sqlite_falha_ate_ao_marcar_incerta…`, `test_28_falha_ao_registrar_em_sales…`, `test_33_…` a `test_36_…`: falha de SQLite ao gravar a venda incerta, o 409, o bônus adiado e o bônus creditado); `test_rotas.py` (`test_c_…`); `p4-resposta-honesta.sh` |
| **P5** Fidelity não essencial | *Error Containment Barrier* (13), *Deferrable Work* (43) e *Queue for Resources* (46): o bônus é trabalho adiável numa fila. *Checkpoint* (37), *What to Save* (38) e *Remote Storage* (39): a fila está no SQLite do volume. *Protective Automatic Controls* (48): a fila é limitada | `compra.py` (passo 4); `bonus_worker.py` (`BonusWorker.rodada`, reconciliação por `GET /points`, `calcular_espera_ms`); `estado.py` (`registrar_bonus_adiado`, `proximo_bonus_vencido`, `reagendar_bonus`, `contar_bonus_pendentes`) | `test_bonus_worker.py` (`test_a` a `test_k`); `test_estado_bonus.py`; `test_consultar_pontos.py`; `test_compra.py` (`test_21_…`, `test_23_…`, `test_24_…`, `test_25_…`, `test_30_disjuntor_bonus_aberto…`, `test_31_fila_de_bonus_cheia…`); `p5-fidelity-nao-essencial.sh` |
| **P6** compra sob Tempo e Resposta | *Data Reset* (41) e *Marked Data* (56): o dado do cache é ponto de partida seguro, vem marcado (`degradations`, `rateAsOf`) e tem idade máxima | `caches.py` (`CachePreco`, `CacheTaxa`, `Entrada.idade_s`); `compra.py` (passos 1 e 2: caminho do cache) | `test_caches.py`; `test_compra.py` (`test_02_…`, `test_04_…`, `test_07_…`, `test_09_…`, `test_10_…`); `p6-tempo-e-resposta.sh` |
| **P7** falhar rápido e voltar | *Leaky Bucket Counter* (27), *Riding Over Transients* (26) e *Realistic Threshold* (19): o disjuntor só abre com falhas frequentes. *Quarantine* (28) e *Reassess Overload Decision* (44): aberto isola, meio-aberto testa com uma sonda. *Protective Automatic Controls* (48) e *Shed Load* (49): limite de compras em andamento. *Watchdog* (18) e *Restart* (31): vigia do worker e reinício do container | `disjuntor.py` (`Disjuntor`, `executar`); `admissao.py` (`Admissao`); `rotas.py` (`/health` e a admissão); `docker-compose.yml` (`restart: unless-stopped`) | `test_disjuntor.py`; `test_admissao.py`; `test_rotas.py`; `test_compra.py` (`test_26_disjuntor_flight_aberto…`, `test_27_disjuntor_flight_aberto_com_cache_frio…`, `test_28_disjuntor_convert_aberto…`, `test_29_disjuntor_sell_aberto…`, `test_30_disjuntor_bonus_aberto…`, `test_31_fila_de_bonus_cheia…`, `test_32_apos_falhas_seguidas…`); `p7-falha-rapida-e-volta.sh`, `p1-prazo.sh` |

---

## 6. Evidências

### 6.1 BASELINE sob falha (antes)

Pasta [`evidencias/baseline/`](evidencias/baseline/LEIAME.md). Código da tag `BASELINE` com o compose desta versão (o compose da tag não repassa as falhas), medido com os scripts de `tests/parte2/` e com o `cenario.sh` do professor. Os sete scripts **falham**:

| Propriedade | O que o BASELINE faz |
|---|---|
| P1 | Com AirlinesHub, Exchange ou Fidelity pausado, a compra espera 30 s e termina sem resposta; com as quatro falhas, 5×500 e até 8,1 s |
| P2 | `cenario resposta`: 201 com `rate` 0, `NaN`, −5,47 e 5.476.300.000; no p2, 15 vendas registradas com taxa fora da faixa |
| P3 | Repetir o mesmo `cid` fez o `/sell` chegar 4 vezes e o estoque cair 3 assentos a mais |
| P4 | `omissao` e `crash` dão 500 e deixam 5 assentos vendidos sem venda registrada |
| P5 | Com o Fidelity em falha, as 5 compras dão 500, sem venda registrada e sem bônus |
| P6 | Sem cache: `tempo` chega a 3,96 s; `resposta` devolve 500 e taxa inválida; taxa vencida dá 500 |
| P7 | Sem disjuntor, 15 chegadas ao `/convert` para 15 compras, com 3×500 |

### 6.2 Esta versão sob falha (depois)

Saídas em [`tests/parte2/fault-tolerant/`](tests/parte2/fault-tolerant/) (uma por script e por pessoa: `saida-jo-o-victor-p1..p7.txt` e `saida-tanhleno-p1..p7.txt`) e em [`evidencias/fault-tolerant/`](evidencias/fault-tolerant/) (`testes.sh`, testes unitários e `cenario.sh`). Resultado no computador do João e no do Tanhleno (rodadas independentes): **p1 a p7 todos PASSOU** nas duas máquinas (as saídas do Tanhleno são de uma versão anterior à última correção da revisão, que só mudou os caminhos de falha de SQLite depois do `/sell`, cobertos por testes unitários); no computador do João, `testes.sh` **40 de 40** e **139 testes unitários OK**.

| Propriedade | Medida |
|---|---|
| P1 | Maior tempo em cada caso: AirlinesHub pausado 2007 ms (cache frio) e 3040 ms (quente); Exchange pausado 1153 e 1704 ms; Fidelity pausado 1460 ms; quatro falhas ao mesmo tempo 2161 ms. Nenhum 500 nem `000` |
| P2 | Taxa sempre inválida e cache frio: 20 respostas 503 `rate-unavailable`, 0 assentos consumidos, 0 vendas |
| P3 | Omissão no `/sell`: 5 respostas 200 `unknown`; três repetições do mesmo `cid` devolvem o mesmo corpo e o `/sell` chega **uma vez** por `cid`; estoque 20 → 15 |
| P4 | Normal, Omissão, Crash e Tempo: todo 201 está em `/sales`, todo 200 é `unknown` sem valores e fora de `/sales`, todo 503 tem 0 chegadas ao `/sell`; nenhum 500 |
| P5 | Crash no `/bonus` (parte B inclui reiniciar o IMDTravel no meio): as 5 compras dão 201 e, quando o Fidelity volta, as 5 entradas aparecem em `/points`, sem repetição e com a soma igual à dos corpos (2345), em até 6 s |
| P6 | Tempo: 5×201 com `price-from-cache` (maior 1924 ms); Resposta: 5×201 com `rate-from-cache` e taxa na faixa; taxa vencida (esperando 65 s): 503 `rate-unavailable`, 0 chegadas ao `/sell` |
| P7 | 15 compras a cada 0,5 s com `/convert` quebrado: 15×201 degradadas, apenas **3** chegadas ao Exchange, `disjuntor.abriu`=1 e `disjuntor.recusou`=14; com a falha desligada, a primeira 201 sem degradação vem de imediato e o disjuntor fecha |

Os quatro cenários do professor, com esta versão (saídas em `evidencias/fault-tolerant/cenario-*.txt`; cada um recria as dependências e reinicia o IMDTravel, então **o cache começa frio**), comparados com o BASELINE:

| Cenário | BASELINE | Esta versão |
|---|---|---|
| `tempo` (`/flight` lento por 3 s) | 5×201, de 1,7 a 4,0 s | As 2 primeiras compras: 503 `price-unavailable` em 2,0 s (cache frio, limite 1 da seção 7). As 3 seguintes: 201 com o preço do cache, de 1,5 a 2,9 s. Balanço: 3 assentos, 3 vendas, 3 bônus |
| `omissao` (`/sell` sem resposta, a venda acontece) | 5×500 de até 5,1 s; 5 assentos vendidos sem venda registrada | 4 compras: 200 `unknown` em cerca de 2,0 s (a venda aconteceu no AirlinesHub, e não podia ser confirmada); a 5ª: 503 `sell-unavailable` em 18 ms, porque o disjuntor do `/sell` abriu e impediu mais uma venda às cegas. **4 assentos para 4 compras incertas**, nenhuma compra consumiu mais de um, nada entrou em `/sales` |
| `resposta` (`/convert` com taxa inválida) | 5×201 com `rate` 0, `NaN`, negativa e 5,47 bilhões | 5×503 `rate-unavailable` em até 0,2 s; nenhum assento consumido, nenhuma venda (cache frio e taxa sempre inválida, limite 1) |
| `crash` (`/bonus` cai por 10 s) | 5×500; 5 assentos vendidos sem venda registrada e sem bônus | 5×201 degradadas (`bonus-deferred`) em menos de 0,9 s; 5 assentos, 5 vendas; os bônus ficam na fila e o worker tenta de novo com recuo (`bonus.adiado` no log) |

Os avisos "assento vendido sem venda registrada" do `omissao` não são defeito: são a própria definição de uma venda incerta, que a resposta 200 `unknown` declara ao cliente.

Sobre o `cenario.sh`: o balanço dele roda antes de o worker creditar os bônus pendentes e recria o Fidelity no fim, então o campo "bônus creditados" do `cenario.sh crash` não é a evidência de P5; a evidência é o `p5` e os eventos `bonus.creditado` do log.

### 6.3 Calibração

[`evidencias/calibracao/`](evidencias/calibracao/LEIAME.md): medidas sob carga e o experimento do disjuntor que justificam os valores da seção 4.

---

## 7. Limites conhecidos

Estes são comportamentos que sabemos que existem, que não violam P1 a P7 nos cenários testados, e que preferimos declarar:

1. **Cache frio.** Os caches de preço e de taxa são de memória e começam vazios quando o IMDTravel reinicia (o `cenario.sh` também o reinicia). Com a dependência em falha e o cache frio, a compra é recusada com 503 honesto: P6 não tem como ser cumprido sem nenhum dado anterior.
2. **Disjuntores em memória.** Também recomeçam fechados no reinício.
3. **Fidelity pausado (`docker pause`) pode creditar duas vezes.** Um `POST /bonus` enviado a um container pausado pode ficar no buffer do kernel e ser processado ao despausar, depois de o worker já ter consultado `/points` sem ver o `cid`; o reenvio credita de novo. No Crash do `cenario.sh` (conexão recusada) isso não acontece.
4. **Resposta 4xx do Fidelity ao bônus** não é descartada: o bônus fica na fila, e a fila limitada contém o dano. Um 4xx indicaria um bug nosso, e vira o evento `bonus.rejeitado` no log.
5. **Fila de bônus cheia** (1000 pendentes, com o Fidelity fora por muito tempo): novas compras são recusadas com 503 `overloaded` antes de vender. É uma tensão assumida entre P5 e a proteção de recursos.
6. **Falha do Crash do Fidelity com `P=1`.** Cada `POST /bonus` que chega depois do fim da janela de 10 s abre outra janela; enquanto houver tentativas, ele não aceita bônus. Os bônus são creditados quando a falha acaba (p5).
7. **Venda confirmada sem registro em `/sales`.** O estado `SOLD` e a linha de `/sales` são gravados em dois passos. Se o processo cair entre eles, a venda existe no estado mas falta em `/sales`. Falha de disco ou de SQLite nesses passos não gera 500 (resposta 201 ou 200 `unknown`, com o `transactionId` no log), mas a queda do processo entre os dois não é reconciliada.
8. **Timeout do `requests` é por fase** (conexão e espera de bytes), não um prazo total; para as falhas do modelo (nenhum byte chega), equivale a um limite total. O tempo de resolução de nome (DNS) não foi medido separadamente.
9. **Chave de idempotência.** É `(cid, voo, dia, usuário)`. Uma requisição sem `X-Correlation-Id` recebe um identificador novo e **não** é idempotente; o mesmo `cid` com outro usuário é outra compra.
10. **200 `unknown`** pode ser lido como sucesso por um cliente descuidado (ver a seção 2). O corpo não traz valores nem `transactionId`, de propósito.
11. **A sonda do disjuntor do `/sell` é uma compra real**, que pode consumir um assento (no máximo um por sonda).
12. **Servidor.** Servidor embutido do Flask, um processo, uma thread por requisição, como na Parte 1; o limite de compras em andamento faz o papel de controle de concorrência.
13. **Sem `GET /status`**: ficou fora do escopo; o estado se observa pelo log.
14. **O mesmo `X-Correlation-Id` em duas compras diferentes do mesmo usuário** (voos diferentes) perde o bônus da segunda: o worker reconcilia pelo `cid` em `GET /points`, vê o `cid` da primeira compra e marca a segunda como creditada sem enviar. Os testes do professor usam um `cid` novo por compra; não tratamos o reuso.
15. **Esperas do SQLite fora do `Prazo`.** A conexão espera até 5 s por um bloqueio de escrita e o worker usa uma reserva fixa; depois do `/sell`, uma escrita que espere o bloqueio pode passar dos 5 s. A probabilidade é baixa (as escritas duram milissegundos) e não ocorreu nas medições.
16. **Worker de bônus e exceção inesperada.** O worker trata só erros de SQLite; uma exceção de outro tipo derruba a thread e o `/health` a reinicia no próximo sondeio. Uma linha que causasse a exceção sempre faria o worker reiniciar em ciclo.
17. **Limite da fila é aproximado.** A checagem de `BONUS_QUEUE_MAX` e a criação da linha são passos separados; compras simultâneas podem ultrapassar o limite em até `MAX_INFLIGHT`.
18. **Linha parcial em `vendas.jsonl`.** Se o processo morrer no meio da escrita de uma venda, a linha fica incompleta e o `GET /sales` passa a falhar até o arquivo ser corrigido.
19. **SQLite que falha depois de a venda ser confirmada** nunca vira 500: a resposta é 201 ou 200 `unknown`. Se a falha atingir o enfileiramento do bônus, a linha já está pendente (`concluir_vendida`) e o worker a reconcilia depois; só a resposta guardada deixa de trazer `bonus-deferred`.

---

## 8. Padrões considerados e não adotados

| Padrão | Motivo |
|---|---|
| *Failover* (36), *Share the Load* (51), *Voting* (21), *Error Correcting Code* (57) | Exigem réplica, fora do escopo (só o IMDTravel muda) |
| *Rollback* (32), *Roll-Forward* (33), *Return to Reference Point* (34) | Não há operação de compensação nas dependências; uma venda feita não se desfaz |
| *Slow it Down* (53), *Finish Work in Progress* (54), *Fresh Work Before Stale* (55) | Sem benefício mensurável nesta escala |
| *Equitable Resource Allocation* (45), *Expansive Automatic Controls* (47) | Um container, sem cotas por cliente nem capacidade extra |
| *System Monitor* (15), *Heartbeat* (16), *Fault Correlation* (12) | O log JSON com o `cid` já cobre |

---

## 9. Estrutura do repositório e logs

```
docker-compose.yml        os 4 serviços, rede imdtravel-net, volume sales-data, parâmetros (seção 4)
docker-compose.hub.yml    compose do professor (referência)
cenario.sh                cenários do professor (normal, tempo, omissao, resposta, crash)
testes.sh                 regressão do professor (sem modificações)
imdtravel/app/            main, rotas, compra, prazo, clientes, caches, disjuntor, admissao,
                          bonus_worker, estado, resposta, vendas, config, instrumentacao
imdtravel/tests/          139 testes unitários (unittest)
tests/parte2/             lib.sh, p1 a p7, rodar-todos.sh, medir-carga.sh, medir-disjuntor-flight.sh
tests/parte2/fault-tolerant/  saída de cada script, por pessoa
evidencias/               baseline/, calibracao/, fault-tolerant/
tests/evidencias/         evidências da Parte 1
```

**Logs.** O IMDTravel escreve um objeto JSON por linha com `ts`, `svc`, `cid`, `event` e `ms`. Eventos da Parte 1: `requisicao.recebida`, `resposta.enviada`, `dependencia.resposta`, `dependencia.falha`, `erro.nao_tratado`. Eventos desta parte: `disjuntor.abriu`, `disjuntor.meio_aberto`, `disjuntor.fechou`, `disjuntor.recusou`, `admissao.recusou`, `compra.degradada`, `compra.repetida`, `venda.incerta`, `venda.incerta.recuperada`, `venda.confirmada.sem_estado`, `vendas.registro_falhou`, `estado.falha`, `preco.invalido`, `bonus.adiado`, `bonus.creditado`, `bonus.reconciliado`, `bonus.rejeitado`, `bonus.escalonado`, `bonus.worker.reiniciado`, `bonus.worker.erro`. Para acompanhar uma compra:

```
docker compose logs --no-log-prefix imdtravel | grep exemplo-1
```

---

## 10. Parte 1 e catálogo usado nos testes

Os testes manuais e automatizados da Parte 1 (BASELINE) continuam em `tests/evidencias/` e descrevem o comportamento **sem** tolerância a falhas (por exemplo, a compra devolvia 500 com o Fidelity parado); as seções 2 e 6 deste README descrevem o comportamento atual.

Os testes usam o catálogo padrão do professor, sem alterar as variáveis de ambiente: três voos (IMD100, IMD200 e IMD300), sete dias (01/12/2026 a 07/12/2026), 20 assentos por voo e dia. Os preços base são US$ 350,50, 420,50 e 510,50, com acréscimo diário de US$ 12,25, e a taxa de câmbio inicial é de R$ 5,50 por dólar, atualizada a cada 10 segundos e mantida entre 5,00 e 6,00. O catálogo e a taxa são configurados por variáveis de ambiente com valores visíveis no `docker-compose.yml`.
