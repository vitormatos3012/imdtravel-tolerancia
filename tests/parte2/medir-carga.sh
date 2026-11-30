#!/usr/bin/env bash
#
# medir-carga.sh — calibração (passo 8): tempos das dependências e das compras sob carga,
# SEM falha. Cada rodada recria as dependências (estoque cheio) e dispara N compras ao mesmo
# tempo; no fim, percentis (ms) por endpoint a partir dos eventos dependencia.resposta do log
# do IMDTravel, e percentis do tempo total das compras.
#
# Uso: tests/parte2/medir-carga.sh            (3 rodadas de 25 compras)
#      RODADAS=5 N=25 tests/parte2/medir-carga.sh

set -u
cd "$(dirname "$0")/../.." || exit 2
. tests/parte2/lib.sh

RODADAS="${RODADAS:-3}"
N="${N:-25}"
P="m$(date +%s)"
TEMPOS="$TMP/tempos-carga.txt"
: > "$TEMPOS"

titulo "Medida sob carga: $RODADAS rodada(s) de $N compras simultâneas, sem falha"
r=1
while [ "$r" -le "$RODADAS" ]; do
    pref="$P-$r"
    subir_limpo
    comprar_varias "$N" 0 "$VOO" "$DIA" "$pref" "$pref"
    linha "rodada $r: $(histograma_status "$pref" "$N"); maior tempo: $(maior_tempo "$pref" "$N") ms"
    i=1
    while [ "$i" -le "$N" ]; do
        tempo_de "$pref-$i" >> "$TEMPOS"
        i=$(( i + 1 ))
    done
    r=$(( r + 1 ))
done

titulo "Tempo total das compras (ms, todas as rodadas)"
sort -n "$TEMPOS" | awk '
    function pct(q,   i) { i = int(NR * q) + 1; if (i > NR) i = NR; return v[i] }
    { v[NR] = $1 }
    END {
        if (NR == 0) { print "   sem dados"; exit }
        printf "   n=%d  p50=%s  p95=%s  p99=%s  max=%s\n", NR, pct(0.50), pct(0.95), pct(0.99), v[NR]
    }'

titulo "Tempo por endpoint, visto pelo IMDTravel (ms)"
docker compose logs --no-log-prefix imdtravel 2>/dev/null \
    | jq -cR 'fromjson? // empty' \
    | jq -rs --arg p "$P" '
        [ .[] | select(.event == "dependencia.resposta" and ((.cid // "") | tostring | startswith($p))) ]
        | group_by(.path)
        | .[]
        | (map(.ms) | sort) as $m
        | ($m | length) as $n
        | "   \(.[0].path)  n=\($n)  p50=\($m[($n * 0.5 | floor)])  p95=\($m[($n * 0.95 | floor)])  max=\($m[-1])"'
