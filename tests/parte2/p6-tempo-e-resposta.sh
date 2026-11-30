#!/usr/bin/env bash
#
# p6-tempo-e-resposta.sh — P6: dá para comprar sob Tempo e Resposta usando o cache, dentro
# da idade máxima. a) Tempo no /flight; b) Resposta no /convert; c) cache de taxa vencido.

set -u
cd "$(dirname "$0")/../.." || exit 2
. tests/parte2/lib.sh

N=5

# --- a) Tempo -----------------------------------------------------------------------------

titulo "a) Tempo: /flight demora 3 s, preço vem do cache"
USUARIO="p6a-${EXEC_ID}"
PREFIXO="$USUARIO"
subir_limpo
aquecer "$VOO" "$DIA"
# Recria só o AirlinesHub (o estoque volta ao inicial; o cache de preço do IMDTravel fica).
ligar_falha airlineshub FAULT_FLIGHT_P=1 FAULT_FLIGHT_TTL_SEC=3
comprar_varias "$N" 1 "$VOO" "$DIA" "$USUARIO" "$PREFIXO"

fora=0; n500=0; sem_cache=0; usd_diferente=0
i=1
while [ "$i" -le "$N" ]; do
    cid="$PREFIXO-$i"
    st="$(status_de "$cid")"
    corpo="$(corpo_de "$cid")"
    case "$st" in
        201|409) ;;
        *) fora=$(( fora + 1 )) ;;
    esac
    [ "$st" = "500" ] && n500=$(( n500 + 1 ))
    if [ "$st" = "201" ]; then
        jq -e '.degraded == true and ((.degradations // []) | index("price-from-cache") != null)' \
            "$corpo" >/dev/null 2>&1 || { sem_cache=$(( sem_cache + 1 )); linha "201 sem price-from-cache: cid=$cid"; }
        jq -e --argjson u "$AQUEC_USD" '.valueUSD == $u' "$corpo" >/dev/null 2>&1 \
            || { usd_diferente=$(( usd_diferente + 1 )); linha "valueUSD difere do aquecimento ($AQUEC_USD): cid=$cid"; }
    fi
    i=$(( i + 1 ))
done
MAIOR="$(maior_tempo "$PREFIXO" "$N")"
linha "respostas: $(histograma_status "$PREFIXO" "$N"); maior tempo = ${MAIOR} ms"
verificar "a) todas 201 ou 409 ($fora fora)" [ "$fora" -eq 0 ]
verificar "a) nenhuma 500 ($n500)" [ "$n500" -eq 0 ]
verificar "a) maior tempo < 5000 ms ($MAIOR)" [ "$MAIOR" -lt 5000 ]
verificar "a) todo 201 é degradado com price-from-cache ($sem_cache sem)" [ "$sem_cache" -eq 0 ]
verificar "a) todo valueUSD é o do aquecimento ($usd_diferente diferente(s))" [ "$usd_diferente" -eq 0 ]

# --- b) Resposta ----------------------------------------------------------------------------

titulo "b) Resposta: /convert devolve taxa inválida, taxa vem do cache"
USUARIO="p6b-${EXEC_ID}"
PREFIXO="$USUARIO"
subir_limpo
aquecer "$VOO" "$DIA"
ligar_falha exchange FAULT_CONVERT_P=1 FAULT_CONVERT_TTL_SEC=0
MIN="$(docker compose exec -T exchange printenv EXCHANGE_MIN | tr -d '\r')"
MAX="$(docker compose exec -T exchange printenv EXCHANGE_MAX | tr -d '\r')"
comprar_varias "$N" 1 "$VOO" "$DIA" "$USUARIO" "$PREFIXO"

nao201=0; sem_cache=0; rate_dif=0; rate_fora=0; asof_dif=0
i=1
while [ "$i" -le "$N" ]; do
    cid="$PREFIXO-$i"
    st="$(status_de "$cid")"
    corpo="$(corpo_de "$cid")"
    if [ "$st" != "201" ]; then
        nao201=$(( nao201 + 1 ))
        linha "não deu 201: cid=$cid status=$st"
    else
        jq -e '.degraded == true and ((.degradations // []) | index("rate-from-cache") != null)' \
            "$corpo" >/dev/null 2>&1 || { sem_cache=$(( sem_cache + 1 )); linha "201 sem rate-from-cache: cid=$cid"; }
        jq -e --argjson r "$AQUEC_RATE" '.rate == $r' "$corpo" >/dev/null 2>&1 \
            || { rate_dif=$(( rate_dif + 1 )); linha "rate difere do aquecimento ($AQUEC_RATE): cid=$cid"; }
        fora_da_faixa "$(jq -r '.rate // "ausente"' "$corpo" 2>/dev/null)" "$MIN" "$MAX" \
            && { rate_fora=$(( rate_fora + 1 )); linha "rate fora de [$MIN, $MAX]: cid=$cid"; }
        jq -e --argjson a "$AQUEC_RATEASOF" '.rateAsOf == $a' "$corpo" >/dev/null 2>&1 \
            || { asof_dif=$(( asof_dif + 1 )); linha "rateAsOf difere do aquecimento ($AQUEC_RATEASOF): cid=$cid"; }
    fi
    i=$(( i + 1 ))
done
linha "respostas: $(histograma_status "$PREFIXO" "$N"); faixa [$MIN, $MAX]"
verificar "b) todas 201 ($nao201 não)" [ "$nao201" -eq 0 ]
verificar "b) todas degradadas com rate-from-cache ($sem_cache sem)" [ "$sem_cache" -eq 0 ]
verificar "b) rate igual ao do aquecimento ($rate_dif diferente(s))" [ "$rate_dif" -eq 0 ]
verificar "b) rate dentro de [$MIN, $MAX] ($rate_fora fora)" [ "$rate_fora" -eq 0 ]
verificar "b) rateAsOf igual ao do aquecimento ($asof_dif diferente(s))" [ "$asof_dif" -eq 0 ]

# --- c) Idade máxima --------------------------------------------------------------------------

titulo "c) Idade máxima: taxa do cache vencida não pode ser usada"
# Continua no estado de (b): Exchange ainda com a falha ligada.
IDADE="$(docker compose exec -T imdtravel printenv RATE_CACHE_MAX_AGE_S | tr -d '\r')"
IDADE="${IDADE:-60}"   # SUPOSIÇÃO: padrão 60 s se a variável não existir no container
ESPERA=$(( IDADE + 5 ))
linha "RATE_CACHE_MAX_AGE_S=$IDADE; esperando $ESPERA s"
sleep "$ESPERA"
marcar_inicio
CID_C="p6c-${EXEC_ID}"
comprar "$VOO" "$DIA" "p6c-${EXEC_ID}" "$CID_C"
CORPO_C="$(corpo_de "$CID_C")"
ST_C="$(status_de "$CID_C")"
ERR_C="$(jq -r '.error // "ausente"' "$CORPO_C" 2>/dev/null)"
OUT_C="$(jq -r '.outcome // "ausente"' "$CORPO_C" 2>/dev/null)"
CHEG_C="$(chegadas_do_cid airlineshub '^/sell' "$CID_C" "$INICIO")"
linha "compra após a idade máxima: status $ST_C, error=$ERR_C, outcome=$OUT_C, chegadas ao /sell=$CHEG_C"
verificar "c) status 503 (foi $ST_C)" [ "$ST_C" = "503" ]
verificar "c) error rate-unavailable (foi $ERR_C)" [ "$ERR_C" = "rate-unavailable" ]
verificar "c) outcome not-sold (foi $OUT_C)" [ "$OUT_C" = "not-sold" ]
verificar "c) nenhuma chegada ao /sell ($CHEG_C): dado velho não é usado" [ "$CHEG_C" = "0" ]

resumo
exit $?
