#!/bin/sh

set -eu

numeroMaximoTarefas=6

if [ -n "${TAREFA:-}" ]; then
  case "$TAREFA" in
    [1-"$numeroMaximoTarefas"])
      numeroInicial=$TAREFA
      numeroFinal=$TAREFA
      ;;
    *)
      echo "TAREFA deve ser um número entre 1 e $numeroMaximoTarefas." >&2
      exit 2
      ;;
  esac
else
  numeroInicial=1
  numeroFinal=$numeroMaximoTarefas
fi

for numero in $(seq "$numeroInicial" "$numeroFinal"); do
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
