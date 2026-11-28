#!/usr/bin/env bash
#
# p5-fidelity-nao-essencial.sh — P5: o Fidelity não é essencial e todo bônus devido é
# creditado uma vez. Parte A: crash no /bonus. Parte B: o mesmo, mas reiniciando o IMDTravel
# logo depois das compras (prova que a fila de bônus persistente sobrevive ao reinício).
# Nas duas partes a falha do Fidelity é desligada depois das compras e os créditos são esperados.

set -u
cd "$(dirname "$0")/../.." || exit 2
. tests/parte2/lib.sh

N=5
LIMITE_ESPERA_S=150   # a falha pode abrir uma nova janela de 10 s; na parte B há o reinício

# parte <rótulo A|B> <reiniciar 0|1>
parte() {
    local rot="$1" reiniciar="$2"
    local usuario prefixo i cid st n201=0 n500=0 espera=0 n
    local pontos total distintos duplicados faltando estranhos soma_corpos soma_pontos lista
    usuario="p5-${EXEC_ID}-$rot"
    prefixo="$usuario"

    titulo "Parte $rot: crash no /bonus (FAULT_BONUS_P=1, 10 s), $N compras"
    subir_limpo FAULT_BONUS_P=1 FAULT_BONUS_TTL_SEC=10
    comprar_varias "$N" 1 "$VOO" "$DIA" "$usuario" "$prefixo"

    if [ "$reiniciar" = "1" ]; then
        # Reinício com o Fidelity ainda em falha: a fila só sobrevive se estiver em disco.
        linha "reiniciando o IMDTravel com o Fidelity ainda em falha"
        reiniciar_imdtravel
    fi

    # Com FAULT_BONUS_P=1 o Fidelity reabre a janela de crash a cada tentativa depois do fim da
    # anterior: enquanto a falha estiver ligada ele nunca aceita um bônus. O que P5 exige é que,
    # quando o Fidelity voltar, todo bônus devido seja creditado uma vez; então a falha é
    # desligada aqui e o worker é que tem de achar o Fidelity de volta.
    desligar_falha fidelity

    : > "$TMP/corpos201-$rot.json"
    i=1
    while [ "$i" -le "$N" ]; do
        cid="$prefixo-$i"
        st="$(status_de "$cid")"
        if [ "$st" = "201" ]; then
            n201=$(( n201 + 1 ))
            cat "$(corpo_de "$cid")" >> "$TMP/corpos201-$rot.json"
            echo >> "$TMP/corpos201-$rot.json"
        fi
        [ "$st" = "500" ] && n500=$(( n500 + 1 ))
        i=$(( i + 1 ))
    done
    linha "[$rot] respostas: $(histograma_status "$prefixo" "$N")"

    # Espera a cada 2 s e sai assim que as N entradas aparecem.
    while [ "$espera" -lt "$LIMITE_ESPERA_S" ]; do
        n="$(pontos_de "$usuario" | jq -r '.entries | length' 2>/dev/null)"
        [ "${n:-0}" -ge "$N" ] 2>/dev/null && break
        sleep 2
        espera=$(( espera + 2 ))
    done

    pontos="$(pontos_de "$usuario")"
    total="$(echo "$pontos" | jq -r '.entries | length' 2>/dev/null)"
    lista="$(echo "$pontos" | jq -r '.entries[]?.cid' 2>/dev/null | sort)"
    duplicados="$(echo "$lista" | grep -v '^$' | uniq -d | wc -l | tr -d ' ')"
    distintos="$(echo "$lista" | grep -v '^$' | uniq | wc -l | tr -d ' ')"
    faltando=0
    i=1
    while [ "$i" -le "$N" ]; do
        echo "$lista" | grep -Fxq "$prefixo-$i" || faltando=$(( faltando + 1 ))
        i=$(( i + 1 ))
    done
    estranhos="$(echo "$lista" | grep -v '^$' | grep -Fvc -- "$prefixo-")"
    soma_corpos="$(jq -s '[.[].bonus] | add // 0' "$TMP/corpos201-$rot.json" 2>/dev/null)"
    soma_pontos="$(echo "$pontos" | jq '[.entries[]?.bonus] | add // 0' 2>/dev/null)"

    linha "[$rot] esperou ${espera} s; entradas em /points: ${total:-?}; cids distintos: $distintos"
    linha "[$rot] soma dos bonus nos corpos 201: ${soma_corpos:-?}; soma nas entradas: ${soma_pontos:-?}"

    verificar "[$rot] as $N compras deram 201 ($n201) e nenhuma 500 ($n500)" \
        [ "$(( n201 == N && n500 == 0 ))" = "1" ]
    verificar "[$rot] $N entradas em /points (${total:-?})" [ "${total:-?}" = "$N" ]
    verificar "[$rot] nenhum cid creditado duas vezes ($duplicados repetido(s))" [ "$duplicados" = "0" ]
    verificar "[$rot] os cids das entradas são os das $N compras ($faltando faltando, $estranhos estranho(s))" \
        [ "$(( faltando == 0 && ${estranhos:-1} == 0 ))" = "1" ]
    verificar "[$rot] soma dos bonus creditados = soma dos bonus dos 201" \
        jq -ne --argjson a "${soma_corpos:-null}" --argjson b "${soma_pontos:-null}" '$a == $b and $a != null'
}

parte A 0
parte B 1

resumo
exit $?
