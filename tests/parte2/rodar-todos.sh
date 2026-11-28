#!/usr/bin/env bash
#
# rodar-todos.sh — roda p1..p7 em sequência.
#
# Uso: tests/parte2/rodar-todos.sh [nome]     (nome padrão: $USER)
# Cada p<n> escreve na tela e em tests/parte2/fault-tolerant/saida-<nome>-p<n>.txt.
# Ao final imprime uma tabela e sai com 1 se algum não passou.
# Não apaga nada (SUPOSIÇÃO: a saída de uma execução anterior com o mesmo nome é
# sobrescrita pelo tee; nenhum outro arquivo é tocado).

set -u
cd "$(dirname "$0")/../.." || exit 2

NOME="${1:-${USER:-aluno}}"
SAIDA="tests/parte2/fault-tolerant"
mkdir -p "$SAIDA"

TABELA=""
ALGUM_FALHOU=0
for n in 1 2 3 4 5 6 7; do
    script="$(ls tests/parte2/p${n}-*.sh 2>/dev/null | head -n 1)"
    if [ -z "$script" ]; then
        TABELA="${TABELA}p${n} NÃO ENCONTRADO"$'\n'
        ALGUM_FALHOU=1
        continue
    fi
    echo
    echo "################ p${n}: $script"
    bash "$script" 2>&1 | tee "$SAIDA/saida-${NOME}-p${n}.txt"
    codigo="${PIPESTATUS[0]}"
    case "$codigo" in
        0) TABELA="${TABELA}p${n} PASSOU"$'\n' ;;
        1) TABELA="${TABELA}p${n} FALHOU"$'\n'; ALGUM_FALHOU=1 ;;
        *) TABELA="${TABELA}p${n} ABORTOU (código $codigo)"$'\n'; ALGUM_FALHOU=1 ;;
    esac
done

echo
echo "================ Resumo ($NOME)"
printf '%s' "$TABELA"
[ "$ALGUM_FALHOU" -eq 0 ] && exit 0
exit 1
