#!/usr/bin/env bash
#
# medir-disjuntor-flight.sh — calibração (passo 8): o disjuntor de /flight sob a falha de Tempo
# (FAULT_FLIGHT_P=1, 3 s), para cada BREAKER_THRESHOLD testado. Cache aquecido; 10 compras a
# cada 1 s. Mostra, por limiar: status e tempo de cada compra, quantas chegadas ao /flight o
# AirlinesHub recebeu (menos chegadas = o disjuntor protegeu) e os eventos do disjuntor.
#
# Uso: tests/parte2/medir-disjuntor-flight.sh            (limiares 3 e 2)
#      THRESHOLDS="3 2 1.5" tests/parte2/medir-disjuntor-flight.sh

set -u
cd "$(dirname "$0")/../.." || exit 2
. tests/parte2/lib.sh

THRESHOLDS="${THRESHOLDS:-3 2}"
N=10
P="d$(date +%s)"

recriar_imdtravel() { # recriar_imdtravel [VAR=valor ...]
    env "$@" docker compose up -d --no-deps --force-recreate --wait imdtravel >/dev/null 2>&1 \
        || abortar "não consegui recriar o imdtravel" 2
}

for T in $THRESHOLDS; do
    titulo "BREAKER_THRESHOLD=$T (vazamento e tempo aberto como no compose)"
    subir_limpo
    recriar_imdtravel BREAKER_THRESHOLD="$T"
    aquecer "$VOO" "$DIA"
    marcar_inicio
    ligar_falha airlineshub FAULT_FLIGHT_P=1 FAULT_FLIGHT_TTL_SEC=3
    pref="$P-$T"
    comprar_varias "$N" 1 "$VOO" "$DIA" "$pref" "$pref"
    i=1
    while [ "$i" -le "$N" ]; do
        linha "compra $i: status $(status_de "$pref-$i"), $(tempo_de "$pref-$i") ms"
        i=$(( i + 1 ))
    done
    linha "maior tempo: $(maior_tempo "$pref" "$N") ms; status: $(histograma_status "$pref" "$N")"
    linha "chegadas ao /flight no AirlinesHub: $(contar_chegadas airlineshub '^/flight' "$INICIO") (sem disjuntor seriam $N)"
    linha "eventos do disjuntor de flight: abriu=$(contar_evento "$INICIO" disjuntor.abriu flight) recusou=$(contar_evento "$INICIO" disjuntor.recusou flight) fechou=$(contar_evento "$INICIO" disjuntor.fechou flight)"
done

# Deixa o imdtravel com a configuração do compose (sem BREAKER_THRESHOLD do experimento).
recriar_imdtravel
