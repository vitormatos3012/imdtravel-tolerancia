# Evidência do BASELINE sob falha

Tag `BASELINE` (commit `485d086`), medida em 2026-11-28 por João Vitor Matos de Souza.
A tag não foi movida nem alterada.

## Como foi produzida

- Código do imdtravel: o da tag `BASELINE`, numa cópia (`git worktree`) fora do repositório.
- `docker-compose.yml`: o da `parte2`. O compose da tag é da Parte 1 e não repassa as variáveis
  `FAULT_*` aos serviços, então a falha nunca era ligada. Uma primeira rodada com o compose da tag
  foi descartada por esse motivo (todas as compras deram 201 normais).
- Scripts: `tests/parte2/p1…p7` e `cenario.sh`, copiados para a cópia do BASELINE sem alteração.

## Arquivos

- `saida-scripts-baseline.txt`: `tests/parte2/rodar-todos.sh` contra o BASELINE.
- `cenario-tempo.txt`, `cenario-omissao.txt`, `cenario-resposta.txt`, `cenario-crash.txt`:
  `cenario.sh <falha>` contra o BASELINE.

## O que mostram

| Propriedade | Resultado no BASELINE |
|---|---|
| P1 (prazo de 5 s) | p1: com AirlinesHub, Exchange ou Fidelity pausado, as compras demoram 30 s e acabam em `000` (sem resposta), com cache frio ou quente; com as quatro falhas, 5×500 e 8,1 s. |
| P2 (nenhum valor inválido) | p2: 15 respostas 201 com `rate` 0, negativo, 5,5 milhões, etc., 15 vendas registradas com taxa fora da faixa [5,00; 6,00], 5×500. `cenario resposta`: 201 com `rate` 0, NaN, −5,47 e 5.476.300.000. |
| P3 (no máximo um assento) | p3: repetir o mesmo cid fez o `/sell` chegar 4 vezes e o estoque cair de 15 para 12 (3 assentos a mais). |
| P4 (resposta honesta) | p4: 5×500 em `omissao` e em `crash` (o cliente não sabe se comprou). `cenario omissao` e `cenario crash`: 5 assentos vendidos sem venda registrada. |
| P5 (Fidelity não essencial) | p5 e `cenario crash`: com o Fidelity em falha as 5 compras dão 500, sem venda registrada e sem bônus creditado. |
| P6 (Tempo/Resposta com cache) | p6: sem cache o BASELINE atrasa tudo (3,8 s) em `tempo`, devolve 500 e taxa inválida em `resposta`, e 500 com a taxa vencida. |
| P7 (falhar rápido) | p7: sem disjuntor (0 eventos), 15 chegadas ao `/convert` para 15 compras, 3×500. |

`tempo` e o cenário `normal` do p4 não violam P4 no BASELINE; no `cenario tempo` as compras
respondem 201 mas demoram de 1,7 a 4,0 s, perto do limite de 5 s.

## Observações

- No BASELINE o log do imdtravel não tem os eventos usados pelo aquecimento dos scripts nos casos
  de cache; por isso a contagem de chegadas ao `/sell` e os eventos `disjuntor.*` só têm sentido
  no código novo.
- A mensagem de `jq` e o erro da linha 219 do `cenario.sh` na saída de `cenario-resposta.txt`
  vêm do script do professor ao receber `NaN`; não são do projeto.
