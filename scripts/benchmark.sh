#!/bin/sh
# Benchmark de comandos Redis — separado da demonstração D1.

set -u
H=redis

cli()    { redis-cli -h "$H" "$@"; }
run()    { echo "redis> $*"; cli "$@"; echo; }
titulo() {
  echo
  echo "=================================================================="
  echo " $*"
  echo "=================================================================="
}
titulo "TESTE. 'MUITO RÁPIDO': UMA THREAD EXECUTANDO COMANDOS"
run CONFIG GET io-threads
echo "redis> INFO stats   (trecho)"
cli INFO stats | tr -d '\r' | grep -E '^(total_commands_processed|instantaneous_ops_per_sec):'
echo
echo "\$ redis-benchmark -h $H --dbnum 1 -q -n 100000 -t set,get"
redis-benchmark -h "$H" --dbnum 1 -q -n 100000 -t set,get 2>&1 | tr '\r' '\n' | grep "requests per second"
echo
echo "redis> INFO stats   (trecho)"
cli INFO stats | tr -d '\r' | grep -E '^(total_commands_processed):'
echo
cli -n 1 FLUSHDB > /dev/null   # remove as chaves de teste do benchmark

titulo "FIM — saída salva em ./saida/benchmark.txt"
