#!/bin/sh

set -eu

numeroMaximoTarefas=6

for numero in $(seq 1 "$numeroMaximoTarefas"); do
  nome="tarefa${numero}"
  script="/scripts/${nome}.sh"
  saida="/saida/${nome}.txt"

  echo
  echo "========== ${nome} =========="

  if [ ! -f "$script" ]; then
    mensagem="${nome} ainda não implementada; execução ignorada."
    printf '%s\n' "$mensagem" > "$saida"
    echo "$mensagem"
    continue
  fi

  if tr -d '\r' < "$script" | sh > "$saida" 2>&1; then
    cat "$saida"
  else
    status=$?
    cat "$saida"
    echo "Erro ao executar ${nome} (código ${status})." >&2
    exit "$status"
  fi
done
