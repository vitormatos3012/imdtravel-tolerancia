#!/usr/bin/env bash
#
# p1-prazo.sh — P1: o prazo de 5000 ms vale sob falha.
# Seis casos (dependência pausada com cache frio/quente e as quatro falhas juntas). Em cada
# um: maior tempo < 5000 ms, nenhuma resposta 500 nem 000, status em {200,201,409,503}.

set -u
cd "$(dirname "$0")/../.." || exit 2
. tests/parte2/lib.sh

USUARIO="p1-${EXEC_ID}"

# avaliar <rótulo> <descrição> <prefixo> <N>
avaliar() {
    local rotulo="$1" descricao="$2" prefixo="$3" n="$4"
    local maior i=1 st sem_resposta=0 erro500=0 fora=0
    maior="$(maior_tempo "$prefixo" "$n")"
    while [ "$i" -le "$n" ]; do
        st="$(status_de "$prefixo-$i")"
        [ "$st" = "000" ] && sem_resposta=$(( sem_resposta + 1 ))
        [ "$st" = "500" ] && erro500=$(( erro500 + 1 ))
        case "$st" in
            200|201|409|503) ;;
            *) fora=$(( fora + 1 )) ;;
        esac
        i=$(( i + 1 ))
    done
    linha "caso $rotulo ($descricao): maior tempo = ${maior} ms; status: $(histograma_status "$prefixo" "$n")"
    verificar "$rotulo: maior tempo < 5000 ms (foi $maior)" [ "$maior" -lt 5000 ]
    verificar "$rotulo: nenhuma resposta 500 nem 000 (500=$erro500, 000=$sem_resposta)" \
        [ $(( erro500 + sem_resposta )) -eq 0 ]
    verificar "$rotulo: todo status em {200,201,409,503} ($fora fora)" [ "$fora" -eq 0 ]
}

# caso_pausa <rótulo> <quente 0|1> <serviço pausado> <descrição>
caso_pausa() {
    local rotulo="$1" quente="$2" svc="$3" descricao="$4"
    titulo "Caso $rotulo: $descricao"
    subir_limpo
    [ "$quente" = "1" ] && aquecer "$VOO" "$DIA"
    pausar "$svc"
    comprar_varias 3 1 "$VOO" "$DIA" "$USUARIO" "p1-${EXEC_ID}-$rotulo"
    # Despausa antes de avaliar: o caso seguinte recria tudo de qualquer jeito.
    despausar "$svc"
    avaliar "$rotulo" "$descricao" "p1-${EXEC_ID}-$rotulo" 3
}

caso_pausa a 0 airlineshub "cache frio, AirlinesHub pausado"
caso_pausa b 1 airlineshub "cache quente, AirlinesHub pausado"
caso_pausa c 0 exchange    "cache frio, Exchange pausado"
caso_pausa d 1 exchange    "cache quente, Exchange pausado"
caso_pausa e 1 fidelity    "cache quente, Fidelity pausado"

titulo "Caso f: as quatro falhas ligadas ao mesmo tempo"
subir_limpo FAULT_FLIGHT_P=1 FAULT_FLIGHT_TTL_SEC=3 FAULT_SELL_P=1 FAULT_SELL_TTL_SEC=5 \
    FAULT_CONVERT_P=1 FAULT_CONVERT_TTL_SEC=0 FAULT_BONUS_P=1 FAULT_BONUS_TTL_SEC=10
comprar_varias 5 1 "$VOO" "$DIA" "$USUARIO" "p1-${EXEC_ID}-f"
avaliar f "quatro falhas" "p1-${EXEC_ID}-f" 5

resumo
exit $?
