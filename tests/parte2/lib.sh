#!/usr/bin/env bash
#
# lib.sh — funções comuns dos scripts de propriedade (tests/parte2/p*.sh).
# Carregar a partir da raiz do repositório:  . tests/parte2/lib.sh
#
# Ao ser carregado só define variáveis e funções, cria o diretório temporário, limpa as
# FAULT_* herdadas do terminal e instala o trap de restauração. Não toca nos serviços.

export LC_ALL=C   # ponto decimal em curl/awk/jq, qualquer que seja o idioma do terminal

IMDTRAVEL="${IMDTRAVEL:-http://localhost:${IMDTRAVEL_HOST_PORT:-8080}}"
VOO="IMD200"
DIA="2026-12-05"
# Identificador desta execução: entra nos cids. O IMDTravel guarda o resultado por cid no
# banco (que sobrevive a reinícios), então reaproveitar um cid devolveria a resposta velha.
EXEC_ID="$(date +%s)"
TMP="$(mktemp -d)"
FALHAS=0
FALHAS_LISTA=""
RESTAURAR=0
SERVICOS_PAUSADOS=""
INICIO=""
CID_AQUECIMENTO=""
AQUEC_USD=""
AQUEC_RATE=""
AQUEC_RATEASOF=""

# Numa pasta com só o compose do Docker Hub (sem docker-compose.yml), usa ele.
if [ -z "${COMPOSE_FILE:-}" ] && [ ! -f docker-compose.yml ] && [ ! -f compose.yaml ] \
        && [ -f docker-compose.hub.yml ]; then
    export COMPOSE_FILE=docker-compose.hub.yml
fi

for dep in docker curl jq awk; do
    command -v "$dep" >/dev/null 2>&1 || { echo "falta o comando: $dep" >&2; exit 2; }
done

# Nenhuma falha herdada do terminal: só as que cada script liga de propósito.
for v in $(env | grep -o '^FAULT_[A-Z_]*'); do unset "$v"; done

titulo() { printf '\n\033[1m== %s\033[0m\n' "$*"; }
linha()  { printf '   %s\n' "$*"; }

abortar() {
    echo "$1" >&2
    exit "${2:-2}"
}

# --- asserções ----------------------------------------------------------------------------

# verificar "descrição" <comando de teste>   ex.: verificar "x < 5000" [ "$x" -lt 5000 ]
verificar() {
    local descricao="$1"
    shift
    if "$@" 2>/dev/null; then
        echo "  ok $descricao"
    else
        echo "  FALHOU $descricao"
        FALHAS=$(( FALHAS + 1 ))
        FALHAS_LISTA="${FALHAS_LISTA}${descricao}"$'\n'
    fi
}

resumo() {
    echo
    if [ "$FALHAS" -eq 0 ]; then
        echo "== PASSOU"
        return 0
    fi
    echo "== FALHOU ($FALHAS critério(s))"
    printf '%s' "$FALHAS_LISTA" | while IFS= read -r criterio; do
        [ -n "$criterio" ] && echo "   - $criterio"
    done
    return 1
}

# --- subir, falhar, pausar e restaurar ------------------------------------------------------

# Recria os três serviços de dependência (estoque cheio, pontos zerados) com as FAULT_* dadas.
_recriar_dependencias() {
    env "$@" docker compose up -d --force-recreate --wait airlineshub exchange fidelity \
        > "$TMP/up.log" 2>&1
}

# Reiniciar o IMDTravel zera os caches em memória (preço e taxa) e as conexões abertas.
reiniciar_imdtravel() {
    docker compose restart imdtravel >/dev/null 2>&1
    docker compose up -d --no-deps --wait imdtravel >/dev/null 2>&1
}

# subir_limpo [VAR=valor ...] — ponto de partida limpo, com as falhas pedidas já ligadas.
subir_limpo() {
    RESTAURAR=1
    if [ $# -gt 0 ]; then
        linha "recriando AirlinesHub, Exchange e Fidelity com: $*"
    else
        linha "recriando AirlinesHub, Exchange e Fidelity sem falha"
    fi
    if ! _recriar_dependencias "$@"; then
        tail -n 5 "$TMP/up.log" >&2
        abortar "os serviços não subiram com essa configuração" 2
    fi
    reiniciar_imdtravel
}

# ligar_falha <serviço> VAR=valor ... — recria SÓ esse serviço, SEM reiniciar o IMDTravel:
# assim o cache aquecido continua valendo. Atenção: recriar o airlineshub zera o estoque e
# recriar o fidelity zera os pontos. O IMDTravel (requests) resolve o nome a cada chamada,
# então o IP novo não atrapalha.
ligar_falha() {
    local svc="$1"
    shift
    RESTAURAR=1
    linha "ligando falha em $svc: $*"
    if ! env "$@" docker compose up -d --no-deps --force-recreate --wait "$svc" \
            > "$TMP/falha-$svc.log" 2>&1; then
        tail -n 5 "$TMP/falha-$svc.log" >&2
        abortar "não consegui recriar $svc com a falha" 2
    fi
}

# desligar_falha <serviço> — recria o serviço sem nenhuma FAULT_* (já foram limpas no início).
desligar_falha() {
    local svc="$1"
    linha "desligando a falha de $svc"
    if ! docker compose up -d --no-deps --force-recreate --wait "$svc" \
            > "$TMP/desliga-$svc.log" 2>&1; then
        tail -n 5 "$TMP/desliga-$svc.log" >&2
        abortar "não consegui recriar $svc sem falha" 2
    fi
}

pausar() {
    RESTAURAR=1
    docker compose pause "$1" >/dev/null 2>&1 || abortar "não consegui pausar $1" 2
    SERVICOS_PAUSADOS="$SERVICOS_PAUSADOS $1"
    linha "pausado: $1"
}

despausar() {
    docker compose unpause "$1" >/dev/null 2>&1
    SERVICOS_PAUSADOS="$(echo "$SERVICOS_PAUSADOS" | sed "s/ $1//")"
    linha "despausado: $1"
}

# Roda na saída normal, em erro ou com Ctrl-C: despausa tudo e recria os serviços sem falha,
# para o próximo teste (ou o próximo humano) não herdar um ambiente quebrado.
restaurar_tudo() {
    trap - EXIT INT TERM
    local s
    for s in $SERVICOS_PAUSADOS; do
        docker compose unpause "$s" >/dev/null 2>&1
    done
    if [ "$RESTAURAR" = "1" ]; then
        echo
        echo "   restaurando: serviços sem falha e IMDTravel reiniciado"
        _recriar_dependencias >/dev/null 2>&1 && reiniciar_imdtravel
    fi
    rm -rf "$TMP"
}
trap restaurar_tudo EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# --- compras --------------------------------------------------------------------------------

agora_iso() { date -u +%Y-%m-%dT%H:%M:%SZ; }

# O --since do docker tem granularidade de segundo: o sleep 1 evita pegar eventos anteriores.
marcar_inicio() {
    INICIO="$(agora_iso)"
    sleep 1
}

# comprar <voo> <dia> <usuário> <cid> — grava $TMP/<cid>.corpo e $TMP/<cid>.res ("status ms").
comprar() {
    local voo="$1" dia="$2" usuario="$3" cid="$4" r status tempo ms
    : > "$TMP/$cid.corpo"
    r="$(curl -s --max-time 30 -o "$TMP/$cid.corpo" -w '%{http_code} %{time_total}' \
        -X POST "$IMDTRAVEL/buyTicket" -H 'Content-Type: application/json' \
        -H "X-Correlation-Id: $cid" \
        -d "{\"flight\":\"$voo\",\"day\":\"$dia\",\"user\":\"$usuario\"}")"
    [ -z "$r" ] && r="000 0"
    status="${r%% *}"
    tempo="${r##* }"
    ms="$(awk -v t="$tempo" 'BEGIN { printf "%d", t * 1000 + 0.5 }')"
    echo "$status $ms" > "$TMP/$cid.res"
}

# comprar_varias <N> <intervalo_s> <voo> <dia> <usuário> <prefixo> — cids <prefixo>-1..N.
# Não espera a anterior terminar (como o cenario.sh): várias caem na mesma janela de falha.
comprar_varias() {
    local n="$1" intervalo="$2" voo="$3" dia="$4" usuario="$5" prefixo="$6" i=1
    while [ "$i" -le "$n" ]; do
        comprar "$voo" "$dia" "$usuario" "$prefixo-$i" &
        i=$(( i + 1 ))
        [ "$i" -le "$n" ] && sleep "$intervalo"
    done
    wait
}

status_de() {
    [ -f "$TMP/$1.res" ] || { echo 000; return; }
    cut -d' ' -f1 "$TMP/$1.res"
}

tempo_de() {
    [ -f "$TMP/$1.res" ] || { echo 0; return; }
    cut -d' ' -f2 "$TMP/$1.res"
}

corpo_de() { echo "$TMP/$1.corpo"; }

# maior_tempo <prefixo> <N> — maior tempo (ms) entre <prefixo>-1..N.
maior_tempo() {
    local prefixo="$1" n="$2" i=1 t maior=0
    while [ "$i" -le "$n" ]; do
        t="$(tempo_de "$prefixo-$i")"
        [ "$t" -gt "$maior" ] && maior="$t"
        i=$(( i + 1 ))
    done
    echo "$maior"
}

# histograma_status <prefixo> <N> — ex.: "201=3 503=2 "
histograma_status() {
    local prefixo="$1" n="$2" i=1
    while [ "$i" -le "$n" ]; do
        status_de "$prefixo-$i"
        i=$(( i + 1 ))
    done | sort | uniq -c | awk '{ printf "%s=%s ", $2, $1 }'
}

# fora_da_faixa <valor> <min> <max> — sucesso (0) se o valor é não numérico ou está fora.
fora_da_faixa() {
    awk -v r="$1" -v mn="$2" -v mx="$3" \
        'BEGIN { exit !(r !~ /^[0-9.]+$/ || r + 0 < mn + 0 || r + 0 > mx + 0) }'
}

# --- leituras nos serviços --------------------------------------------------------------------

# Lê o estoque direto no AirlinesHub (como o cenario.sh), sem passar pelo IMDTravel.
estoque() {
    docker compose exec -T airlineshub curl -s --max-time 300 \
        -H "X-Correlation-Id: lib-estoque-${EXEC_ID}" \
        "http://localhost:8080/flight?flight=$1&day=$2" | jq -r '.seatsAvailable // empty'
}

vendas_de() {
    curl -s "$IMDTRAVEL/sales" | jq -c --arg u "$1" '[.. | objects | select(.user? == $u)]'
}

contar_vendas_de() { vendas_de "$1" | jq 'length'; }

pontos_de() {
    docker compose exec -T imdtravel curl -s --max-time 5 "http://fidelity:8080/points?user=$1"
}

cids_pontos_de() { pontos_de "$1" | jq -r '.entries[]?.cid'; }

# --- logs -------------------------------------------------------------------------------------

# logs_desde <instante ISO UTC> [serviço ...] — linhas JSON dos logs (como o cenario.sh).
logs_desde() {
    local desde="$1"
    shift
    docker compose logs --no-log-prefix --since "$desde" "$@" 2>/dev/null \
        | jq -cR 'fromjson? // empty'
}

# contar_chegadas <serviço> <regex do path> <instante> — eventos requisicao.recebida.
contar_chegadas() {
    docker compose logs --no-log-prefix --since "$3" "$1" 2>/dev/null \
        | jq -nR --arg re "$2" \
            '[inputs | fromjson? | objects
              | select(.event == "requisicao.recebida" and ((.path // "") | test($re)))]
             | length'
}

# chegadas_do_cid <serviço> <regex do path> <cid> <instante> — o mesmo, só desse cid.
chegadas_do_cid() {
    docker compose logs --no-log-prefix --since "$4" "$1" 2>/dev/null \
        | jq -nR --arg re "$2" --arg cid "$3" \
            '[inputs | fromjson? | objects
              | select(.event == "requisicao.recebida" and .cid == $cid
                       and ((.path // "") | test($re)))]
             | length'
}

# contar_evento <instante> <evento> <alvo> — eventos do IMDTravel (ex.: disjuntor.abriu).
contar_evento() {
    logs_desde "$1" imdtravel \
        | jq -s --arg e "$2" --arg a "$3" \
            '[.[] | objects | select(.event == $e and .alvo == $a)] | length'
}

# aquecer <voo> <dia> — uma compra normal que enche os caches de preço e de taxa.
# Guarda AQUEC_USD, AQUEC_RATE e AQUEC_RATEASOF (como literais JSON, para --argjson).
# SUPOSIÇÃO: se o aquecimento não der 201 o teste não tem ponto de partida válido: aborta (2).
aquecer() {
    local voo="$1" dia="$2" cid ini corpo tentativa=1 chegadas=""
    cid="aquec-${EXEC_ID}-$RANDOM"
    ini="$(agora_iso)"
    sleep 1
    comprar "$voo" "$dia" aquecimento "$cid"
    corpo="$(corpo_de "$cid")"
    linha "aquecimento: status $(status_de "$cid"), $(tempo_de "$cid") ms"
    [ "$(status_de "$cid")" = "201" ] || abortar "aquecimento não deu 201: sem cache aquecido o teste não vale" 2
    CID_AQUECIMENTO="$cid"
    AQUEC_USD="$(jq -c '.valueUSD' "$corpo")"
    AQUEC_RATE="$(jq -c '.rate' "$corpo")"
    AQUEC_RATEASOF="$(jq -c '.rateAsOf' "$corpo")"
    # Sanidade: o /sell dessa compra TEM de aparecer no log. Se não aparecer, o formato do
    # log não é o que os testes esperam e qualquer "0 chegadas" passaria no vazio.
    while [ "$tentativa" -le 3 ]; do
        chegadas="$(chegadas_do_cid airlineshub '^/sell' "$cid" "$ini")"
        [ "$chegadas" = "1" ] && break
        sleep 1
        tentativa=$(( tentativa + 1 ))
    done
    [ "$chegadas" = "1" ] || abortar "formato de log inesperado: o teste não pode provar nada" 2
    linha "aquecimento: usd=$AQUEC_USD rate=$AQUEC_RATE rateAsOf=$AQUEC_RATEASOF (log ok)"
}
