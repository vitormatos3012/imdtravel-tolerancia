#!/usr/bin/env bash
#
# p2-valor-invalido.sh — P2: nenhuma taxa inválida chega a uma venda ou a uma resposta.
# Exchange sempre devolvendo taxa inválida, cache frio, 20 compras a cada 0,2 s.

set -u
cd "$(dirname "$0")/../.." || exit 2
. tests/parte2/lib.sh

USUARIO="p2-${EXEC_ID}"
PREFIXO="p2-${EXEC_ID}"
N=20

titulo "Preparando: cache frio (IMDTravel reiniciado) e Exchange com taxa inválida"
subir_limpo
ligar_falha exchange FAULT_CONVERT_P=1 FAULT_CONVERT_TTL_SEC=0
MIN="$(docker compose exec -T exchange printenv EXCHANGE_MIN | tr -d '\r')"
MAX="$(docker compose exec -T exchange printenv EXCHANGE_MAX | tr -d '\r')"
ANTES="$(estoque "$VOO" "$DIA")"
[ -n "$ANTES" ] || abortar "não consegui ler o estoque antes das compras" 2

titulo "Compras"
comprar_varias "$N" 0.2 "$VOO" "$DIA" "$USUARIO" "$PREFIXO"
DEPOIS="$(estoque "$VOO" "$DIA")"
[ -n "$DEPOIS" ] || abortar "não consegui ler o estoque depois das compras" 2

n201=0; n500=0; fora_resposta=0; ruins503=0
i=1
while [ "$i" -le "$N" ]; do
    cid="$PREFIXO-$i"
    st="$(status_de "$cid")"
    corpo="$(corpo_de "$cid")"
    case "$st" in
        201)
            n201=$(( n201 + 1 ))
            rate="$(jq -r '.rate // "ausente"' "$corpo" 2>/dev/null)"
            if fora_da_faixa "$rate" "$MIN" "$MAX"; then
                fora_resposta=$(( fora_resposta + 1 ))
                linha "201 com rate fora da faixa: cid=$cid rate=$rate"
            fi
            ;;
        500)
            n500=$(( n500 + 1 ))
            ;;
        503)
            err="$(jq -r '.error // "ausente"' "$corpo" 2>/dev/null)"
            outc="$(jq -r '.outcome // "ausente"' "$corpo" 2>/dev/null)"
            if [ "$err" != "rate-unavailable" ] || [ "$outc" != "not-sold" ]; then
                ruins503=$(( ruins503 + 1 ))
                linha "503 inesperado: cid=$cid error=$err outcome=$outc"
            fi
            ;;
    esac
    i=$(( i + 1 ))
done

VENDAS_JSON="$(vendas_de "$USUARIO")"
ERRADAS="$(echo "$VENDAS_JSON" | jq --argjson min "$MIN" --argjson max "$MAX" \
    '[.[] | select((.valueBRL / .valueUSD) < $min or (.valueBRL / .valueUSD) > $max)] | length')"
CONSUMIDOS=$(( ANTES - DEPOIS ))

titulo "Medidas"
linha "faixa válida da taxa: [$MIN, $MAX]"
linha "respostas: $(histograma_status "$PREFIXO" "$N")"
linha "vendas do usuário em /sales: $(echo "$VENDAS_JSON" | jq 'length'); com taxa fora da faixa: ${ERRADAS:-?}"
linha "assentos consumidos: $CONSUMIDOS (estoque $ANTES → $DEPOIS); respostas 201: $n201"

titulo "Asserções"
verificar "nenhuma 201 com rate fora da faixa ($fora_resposta)" [ "$fora_resposta" -eq 0 ]
verificar "nenhuma venda em /sales com valueBRL/valueUSD fora da faixa (${ERRADAS:-?})" [ "${ERRADAS:-?}" = "0" ]
verificar "nenhuma resposta 500 ($n500)" [ "$n500" -eq 0 ]
verificar "toda 503 é rate-unavailable com outcome not-sold ($ruins503 fora do contrato)" [ "$ruins503" -eq 0 ]
verificar "assentos consumidos ($CONSUMIDOS) = respostas 201 ($n201)" [ "$CONSUMIDOS" -eq "$n201" ]

resumo
exit $?
