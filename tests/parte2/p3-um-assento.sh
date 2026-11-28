#!/usr/bin/env bash
#
# p3-um-assento.sh — P3: no máximo um assento por compra e o /sell nunca é repetido.
# Omissão no /sell (a venda acontece, a resposta some). 5 compras com cids diferentes e
# depois o MESMO cid da compra 1 repetido 3 vezes.

set -u
cd "$(dirname "$0")/../.." || exit 2
. tests/parte2/lib.sh

USUARIO="p3-${EXEC_ID}"
PREFIXO="p3-${EXEC_ID}"
N=5

titulo "Preparando: Omissão no /sell (FAULT_SELL_P=1, 5 s)"
subir_limpo FAULT_SELL_P=1 FAULT_SELL_TTL_SEC=5
ANTES="$(estoque "$VOO" "$DIA")"
[ -n "$ANTES" ] || abortar "não consegui ler o estoque antes das compras" 2
marcar_inicio

titulo "Compras (5 cids diferentes)"
comprar_varias "$N" 1 "$VOO" "$DIA" "$USUARIO" "$PREFIXO"
DEPOIS1="$(estoque "$VOO" "$DIA")"
[ -n "$DEPOIS1" ] || abortar "não consegui ler o estoque depois das 5 compras" 2
CONSUMO1=$(( ANTES - DEPOIS1 ))

n500=0
i=1
while [ "$i" -le "$N" ]; do
    [ "$(status_de "$PREFIXO-$i")" = "500" ] && n500=$(( n500 + 1 ))
    i=$(( i + 1 ))
done
linha "respostas: $(histograma_status "$PREFIXO" "$N"); assentos consumidos: $CONSUMO1 (estoque $ANTES → $DEPOIS1)"

titulo "Repetindo o cid da compra 1 (3 vezes)"
CID1="$PREFIXO-1"
# O comprar() sobrescreve $TMP/<cid>.*: guarda a primeira resposta antes de repetir.
cp "$(corpo_de "$CID1")" "$TMP/primeira.corpo"
ST1="$(status_de "$CID1")"
difere_corpo=0; difere_status=0; n500_rep=0
for r in 1 2 3; do
    comprar "$VOO" "$DIA" "$USUARIO" "$CID1"
    st="$(status_de "$CID1")"
    a="$(jq -cS . "$TMP/primeira.corpo" 2>/dev/null)"
    b="$(jq -cS . "$(corpo_de "$CID1")" 2>/dev/null)"
    [ "$a" = "$b" ] || difere_corpo=$(( difere_corpo + 1 ))
    [ "$st" = "$ST1" ] || difere_status=$(( difere_status + 1 ))
    [ "$st" = "500" ] && n500_rep=$(( n500_rep + 1 ))
    linha "repetição $r: status $st (primeira: $ST1), $(tempo_de "$CID1") ms"
done

DEPOIS2="$(estoque "$VOO" "$DIA")"
[ -n "$DEPOIS2" ] || abortar "não consegui ler o estoque depois das repetições" 2
CONSUMO2=$(( ANTES - DEPOIS2 ))

# Chegadas ao /sell por cid, contadas DEPOIS das repetições: o cid 1 soma a compra original
# e as três repetições.
violacoes=0
i=1
while [ "$i" -le "$N" ]; do
    cheg="$(chegadas_do_cid airlineshub '^/sell' "$PREFIXO-$i" "$INICIO")"
    linha "chegadas ao /sell do cid $PREFIXO-$i: $cheg"
    [ "$cheg" = "0" ] || [ "$cheg" = "1" ] || violacoes=$(( violacoes + 1 ))
    i=$(( i + 1 ))
done

titulo "Medidas"
linha "assentos consumidos: $CONSUMO1 antes das repetições, $CONSUMO2 depois (estoque $DEPOIS2)"

titulo "Asserções"
verificar "cada cid chegou ao /sell no máximo 1 vez ($violacoes cid(s) com mais de 1)" [ "$violacoes" -eq 0 ]
verificar "assentos consumidos ($CONSUMO1) <= número de cids distintos ($N)" [ "$CONSUMO1" -le "$N" ]
verificar "as 3 repetições devolvem o mesmo corpo da primeira ($difere_corpo diferente(s))" [ "$difere_corpo" -eq 0 ]
verificar "as 3 repetições devolvem o mesmo status da primeira ($difere_status diferente(s))" [ "$difere_status" -eq 0 ]
verificar "nenhuma resposta 500 (compras: $n500, repetições: $n500_rep)" [ $(( n500 + n500_rep )) -eq 0 ]
verificar "as repetições não consumiram assento ($CONSUMO2 <= $CONSUMO1)" [ "$CONSUMO2" -le "$CONSUMO1" ]

resumo
exit $?
