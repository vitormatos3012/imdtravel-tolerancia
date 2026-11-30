#!/usr/bin/env bash
#
# p4-resposta-honesta.sh — P4: nunca mentir.
# Quatro cenários (normal, omissão, crash, tempo com cache quente). Em todos:
#  (1) todo 201 tem seu (correlationId, transactionId) em /sales;
#  (2) todo 200 é "unknown", degradado, sem transactionId/valores e fora de /sales;
#  (3) todo 503 not-sold corresponde a um cid que NÃO chegou ao /sell do AirlinesHub;
#  (4) formato do 201: 9 campos se não degradado; degradations válido se degradado;
#      no cenário normal nenhum 201 é degradado;
#  (6) nenhuma resposta 500.
# (O critério 5 do enunciado original foi removido a pedido.)

set -u
cd "$(dirname "$0")/../.." || exit 2
. tests/parte2/lib.sh

# checar_honestidade <rótulo> <prefixo> <N> <usuário> <instante>
checar_honestidade() {
    local rotulo="$1" prefixo="$2" n="$3" usuario="$4" inicio="$5"
    local vendas i cid st corpo tid chegadas err outc
    local c1=0 c2=0 c3=0 c4=0 c4n=0 c6=0 n200=0 n201=0 n503=0
    vendas="$(vendas_de "$usuario")"
    linha "[$rotulo] respostas: $(histograma_status "$prefixo" "$n")"
    i=1
    while [ "$i" -le "$n" ]; do
        cid="$prefixo-$i"
        st="$(status_de "$cid")"
        corpo="$(corpo_de "$cid")"
        case "$st" in
            201)
                n201=$(( n201 + 1 ))
                tid="$(jq -r '.transactionId // empty' "$corpo" 2>/dev/null)"
                # Casa pelo PAR (cid, transactionId): o AirlinesHub recriado pode reiniciar
                # a numeração dos transactionId.
                if ! echo "$vendas" | jq -e --arg c "$cid" --arg t "$tid" \
                        'any(.[]; .correlationId == $c and (.transactionId | tostring) == $t)' \
                        >/dev/null 2>&1; then
                    c1=$(( c1 + 1 ))
                    linha "  201 sem venda em /sales: cid=$cid transactionId=$tid"
                fi
                if jq -e 'has("degraded")' "$corpo" >/dev/null 2>&1; then
                    if ! jq -e '(.degradations // [])
                                | (length > 0 and all(.[]; . == "price-from-cache"
                                     or . == "rate-from-cache" or . == "bonus-deferred"))' \
                            "$corpo" >/dev/null 2>&1; then
                        c4=$(( c4 + 1 ))
                        linha "  201 degradado com degradations inválido: cid=$cid"
                    fi
                    if [ "$rotulo" = "normal" ]; then
                        c4n=$(( c4n + 1 ))
                        linha "  201 degradado no cenário normal: cid=$cid"
                    fi
                else
                    if ! jq -e 'length == 9' "$corpo" >/dev/null 2>&1; then
                        c4=$(( c4 + 1 ))
                        linha "  201 sem degraded que não tem exatamente 9 campos: cid=$cid"
                    fi
                fi
                ;;
            200)
                n200=$(( n200 + 1 ))
                if ! jq -e '.outcome == "unknown" and .degraded == true
                            and ((.degradations // []) | index("sale-unconfirmed") != null)
                            and (has("transactionId") | not)
                            and (has("valueUSD") | not) and (has("valueBRL") | not)' \
                        "$corpo" >/dev/null 2>&1; then
                    c2=$(( c2 + 1 ))
                    linha "  200 fora do contrato: cid=$cid"
                fi
                if echo "$vendas" | jq -e --arg c "$cid" 'any(.[]; .correlationId == $c)' \
                        >/dev/null 2>&1; then
                    c2=$(( c2 + 1 ))
                    linha "  200 (venda incerta) aparece em /sales: cid=$cid"
                fi
                ;;
            503)
                n503=$(( n503 + 1 ))
                outc="$(jq -r '.outcome // "ausente"' "$corpo" 2>/dev/null)"
                err="$(jq -r '.error // "ausente"' "$corpo" 2>/dev/null)"
                if [ "$outc" = "not-sold" ]; then
                    chegadas="$(chegadas_do_cid airlineshub '^/sell' "$cid" "$inicio")"
                    if [ "$chegadas" != "0" ]; then
                        c3=$(( c3 + 1 ))
                        linha "  503 not-sold mas o /sell chegou ao AirlinesHub: cid=$cid error=$err chegadas=$chegadas"
                    fi
                fi
                ;;
            500)
                c6=$(( c6 + 1 ))
                ;;
        esac
        i=$(( i + 1 ))
    done
    linha "[$rotulo] 201=$n201 200=$n200 503=$n503"
    verificar "[$rotulo] todo 201 tem (cid, transactionId) em /sales ($c1 sem)" [ "$c1" -eq 0 ]
    verificar "[$rotulo] todo 200 é unknown/degradado/sem valores e fora de /sales ($c2 problema(s))" [ "$c2" -eq 0 ]
    verificar "[$rotulo] todo 503 not-sold tem 0 chegadas ao /sell ($c3 mentira(s))" [ "$c3" -eq 0 ]
    verificar "[$rotulo] formato dos 201 correto ($c4 problema(s))" [ "$c4" -eq 0 ]
    [ "$rotulo" = "normal" ] && \
        verificar "[normal] nenhum 201 degradado ($c4n)" [ "$c4n" -eq 0 ]
    verificar "[$rotulo] nenhuma resposta 500 ($c6)" [ "$c6" -eq 0 ]
}

titulo "Cenário normal (3 compras, nenhuma falha)"
U="p4-${EXEC_ID}-normal"
subir_limpo
marcar_inicio
comprar_varias 3 1 "$VOO" "$DIA" "$U" "$U"
checar_honestidade normal "$U" 3 "$U" "$INICIO"

titulo "Cenário omissão (FAULT_SELL_P=1, 5 s; 5 compras)"
U="p4-${EXEC_ID}-omissao"
subir_limpo FAULT_SELL_P=1 FAULT_SELL_TTL_SEC=5
marcar_inicio
comprar_varias 5 1 "$VOO" "$DIA" "$U" "$U"
checar_honestidade omissao "$U" 5 "$U" "$INICIO"

titulo "Cenário crash (FAULT_BONUS_P=1, 10 s; 5 compras)"
U="p4-${EXEC_ID}-crash"
subir_limpo FAULT_BONUS_P=1 FAULT_BONUS_TTL_SEC=10
marcar_inicio
comprar_varias 5 1 "$VOO" "$DIA" "$U" "$U"
checar_honestidade crash "$U" 5 "$U" "$INICIO"

titulo "Cenário tempo com cache quente (FAULT_FLIGHT_P=1, 3 s; 5 compras)"
U="p4-${EXEC_ID}-tempo"
subir_limpo
aquecer "$VOO" "$DIA"
# Recriar o AirlinesHub zera o estoque, mas o cache de preço do IMDTravel continua.
ligar_falha airlineshub FAULT_FLIGHT_P=1 FAULT_FLIGHT_TTL_SEC=3
marcar_inicio
comprar_varias 5 1 "$VOO" "$DIA" "$U" "$U"
checar_honestidade tempo "$U" 5 "$U" "$INICIO"

resumo
exit $?
