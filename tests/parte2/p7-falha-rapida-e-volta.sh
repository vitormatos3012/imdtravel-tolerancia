#!/usr/bin/env bash
#
# p7-falha-rapida-e-volta.sh — P7: falhar rápido e se recuperar sozinho.
# Exchange com taxa inválida e cache quente, 15 compras a cada 0,5 s. Falhar rápido: poucas
# chegadas ao /convert (o disjuntor para de chamar) e eventos de disjuntor no log do
# IMDTravel. Recuperação: com a falha desligada, a primeira compra 201 sem "degraded" chega
# em no máximo BREAKER_OPEN_S + 5 s, sem intervenção manual.

set -u
cd "$(dirname "$0")/../.." || exit 2
. tests/parte2/lib.sh

USUARIO="p7-${EXEC_ID}"
PREFIXO="p7-${EXEC_ID}"
N=15
LIMITE_CHEGADAS=$(( N * 2 * 60 / 100 ))   # sem disjuntor seriam 2 por compra (30); 60% = 18

titulo "Preparando: cache quente"
subir_limpo
aquecer "$VOO" "$DIA"
BREAKER_OPEN_S="$(docker compose exec -T imdtravel printenv BREAKER_OPEN_S | tr -d '\r')"
BREAKER_OPEN_S="${BREAKER_OPEN_S:-10}"   # SUPOSIÇÃO: padrão 10 s se a variável não existir
linha "BREAKER_OPEN_S=$BREAKER_OPEN_S"

titulo "Falha ligada: $N compras a cada 0,5 s"
marcar_inicio
ligar_falha exchange FAULT_CONVERT_P=1 FAULT_CONVERT_TTL_SEC=0
comprar_varias "$N" 0.5 "$VOO" "$DIA" "$USUARIO" "$PREFIXO"

MAIOR="$(maior_tempo "$PREFIXO" "$N")"
CHEGADAS="$(contar_chegadas exchange '^/convert' "$INICIO")"
ABRIU="$(contar_evento "$INICIO" disjuntor.abriu convert)"
RECUSOU="$(contar_evento "$INICIO" disjuntor.recusou convert)"
n500=0; n000=0; nao_degradada=0
i=1
while [ "$i" -le "$N" ]; do
    cid="$PREFIXO-$i"
    st="$(status_de "$cid")"
    [ "$st" = "500" ] && n500=$(( n500 + 1 ))
    [ "$st" = "000" ] && n000=$(( n000 + 1 ))
    jq -e '.degraded == true and ((.degradations // []) | index("rate-from-cache") != null)' \
        "$(corpo_de "$cid")" >/dev/null 2>&1 && [ "$st" = "201" ] \
        || { nao_degradada=$(( nao_degradada + 1 )); linha "não é 201 degradada com rate-from-cache: cid=$cid status=$st"; }
    i=$(( i + 1 ))
done

titulo "Medidas (falha ligada)"
linha "respostas: $(histograma_status "$PREFIXO" "$N"); maior tempo = ${MAIOR} ms"
linha "chegadas ao /convert no Exchange: $CHEGADAS (limite < $LIMITE_CHEGADAS; sem disjuntor seriam $(( N * 2 )))"
linha "eventos no log do IMDTravel: disjuntor.abriu=$ABRIU disjuntor.recusou=$RECUSOU (alvo convert)"

titulo "Asserções (falha ligada)"
verificar "maior tempo < 5000 ms ($MAIOR)" [ "$MAIOR" -lt 5000 ]
# SUPOSIÇÃO: 000 (sem resposta) também reprova, além da 500 pedida.
verificar "nenhuma resposta 500 nem 000 (500=$n500, 000=$n000)" [ $(( n500 + n000 )) -eq 0 ]
verificar "falhar rápido: chegadas ao /convert ($CHEGADAS) < $LIMITE_CHEGADAS" [ "${CHEGADAS:-x}" -lt "$LIMITE_CHEGADAS" ]
verificar "log: existe disjuntor.abriu com alvo convert ($ABRIU)" [ "${ABRIU:-0}" -ge 1 ]
verificar "log: existe disjuntor.recusou com alvo convert ($RECUSOU)" [ "${RECUSOU:-0}" -ge 1 ]
verificar "todas as respostas são 201 degradadas com rate-from-cache ($nao_degradada fora)" [ "$nao_degradada" -eq 0 ]

titulo "Recuperação: falha desligada, uma compra por segundo"
desligar_falha exchange
T0="$(date +%s)"
# Sem sleep aqui: nenhuma compra roda entre a recriação do Exchange e este instante, então
# nenhum "disjuntor.fechou" anterior a ele pode existir (SUPOSIÇÃO sobre o --since).
T0_ISO="$(agora_iso)"
ACHOU=0
RECUPEROU_EM=""
k=1
while [ $(( $(date +%s) - T0 )) -le 40 ]; do
    cid="$PREFIXO-rec-$k"
    comprar "$VOO" "$DIA" "$USUARIO" "$cid"
    if [ "$(status_de "$cid")" = "201" ] \
            && jq -e 'has("degraded") | not' "$(corpo_de "$cid")" >/dev/null 2>&1; then
        ACHOU=1
        RECUPEROU_EM=$(( $(date +%s) - T0 ))
        break
    fi
    k=$(( k + 1 ))
    sleep 1
done
FECHOU="$(contar_evento "$T0_ISO" disjuntor.fechou convert)"
LIMITE_REC=$(( BREAKER_OPEN_S + 5 ))
linha "primeira 201 sem degraded: ${RECUPEROU_EM:-não ocorreu em 40 s} s depois de t0 (compra nº $k); limite $LIMITE_REC s"
linha "log: disjuntor.fechou (alvo convert) depois da recuperação = $FECHOU"

titulo "Asserções (recuperação)"
verificar "apareceu uma 201 sem degraded em até 40 s" [ "$ACHOU" -eq 1 ]
verificar "recuperou em até BREAKER_OPEN_S + 5 = $LIMITE_REC s (foi ${RECUPEROU_EM:-nunca})" \
    [ "${RECUPEROU_EM:-999}" -le "$LIMITE_REC" ]
verificar "log: existe disjuntor.fechou com alvo convert depois da recuperação ($FECHOU)" [ "${FECHOU:-0}" -ge 1 ]

resumo
exit $?
