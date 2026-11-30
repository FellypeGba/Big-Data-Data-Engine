#!/bin/sh
# Tarefa 1 — Estrutura física
# Como a leitura (A320, 10h, temp = 27.9) fica armazenada no Redis:
# em memória (tipo + codificação), e no disco (snapshot RDB e log AOF).

set -u
H=redis
DATA=/data

cli()    { redis-cli -h "$H" "$@"; }
run()    { echo "redis> $*"; cli "$@"; echo; }
titulo() {
  echo
  echo "=================================================================="
  echo " $*"
  echo "=================================================================="
}
info()   { echo "redis> INFO $1   (trecho)"; cli INFO "$1" | tr -d '\r' | grep -E "$2"; echo; }
espera() { while cli INFO persistence | tr -d '\r' | grep -q "^$1:1"; do sleep 1; done; }

# ------------------------------------------------------------------
titulo "0. AMBIENTE"
info server '^(redis_version|redis_mode|os|process_id|tcp_port)'
run CONFIG GET appendonly appendfsync save dir

# ------------------------------------------------------------------
titulo "1. ESTADO LIMPO (para a demonstração ser reproduzível)"
run FLUSHALL
# reescreve o AOF: o log volta a ter só o que for feito a partir daqui
run BGREWRITEAOF
espera aof_rewrite_in_progress
sleep 1

# ------------------------------------------------------------------
titulo "2. A LEITURA COMO HASH (forma recomendada: 1 chave = 1 leitura)"
run HSET leitura:A320:10h sensor A320 hora 10h temp 27.9
run HGETALL leitura:A320:10h
run TYPE leitura:A320:10h
run OBJECT ENCODING leitura:A320:10h
run MEMORY USAGE leitura:A320:10h

# ------------------------------------------------------------------
titulo "3. A MESMA INFORMAÇÃO COMO STRING (3 codificações possíveis)"
run SET leitura:A320:10h:temp 27.9
run OBJECT ENCODING leitura:A320:10h:temp
run MEMORY USAGE leitura:A320:10h:temp

run SET leituras:total 100
run OBJECT ENCODING leituras:total

run SET leitura:A320:10h:json '{"sensor":"A320","hora":"10h","temp":27.9,"unidade":"celsius"}'
run OBJECT ENCODING leitura:A320:10h:json
run MEMORY USAGE leitura:A320:10h:json

# ------------------------------------------------------------------
titulo "4. QUANDO O HASH MUDA DE listpack PARA hashtable"
run CONFIG GET hash-max-listpack-entries hash-max-listpack-value
run COPY leitura:A320:10h leitura:A320:10h:com_obs
run HSET leitura:A320:10h:com_obs obs "Leitura registrada pelo sensor A320 na ala norte durante o turno da manha, sem anomalias"
run OBJECT ENCODING leitura:A320:10h
run OBJECT ENCODING leitura:A320:10h:com_obs
run MEMORY USAGE leitura:A320:10h
run MEMORY USAGE leitura:A320:10h:com_obs

# ------------------------------------------------------------------
titulo "5. MEMÓRIA DO SERVIDOR"
info memory '^(used_memory|used_memory_human|used_memory_dataset|used_memory_overhead|mem_allocator):'
run DBSIZE
run MEMORY STATS

# ------------------------------------------------------------------
titulo "6. SALVANDO O 'QUADRO' NO DISCO (snapshot RDB)"
info persistence '^(rdb_changes_since_last_save|rdb_last_save_time|rdb_bgsave_in_progress|rdb_last_bgsave_status):'
run BGSAVE
espera rdb_bgsave_in_progress
info persistence '^(rdb_changes_since_last_save|rdb_last_save_time|rdb_last_bgsave_status|rdb_last_cow_size):'

echo "\$ ls -l $DATA $DATA/appendonlydir"
ls -l "$DATA" "$DATA/appendonlydir"
echo

echo "\$ od -A d -c $DATA/dump.rdb    (bytes do snapshot; procure A320, 10h, 27.9)"
od -A d -c "$DATA/dump.rdb" | head -n 60
echo

# ------------------------------------------------------------------
titulo "7. O LOG DE COMANDOS (AOF) — um pedido de cada vez, em ordem"
sleep 2   # appendfsync everysec: espera o fsync do último segundo
info persistence '^(aof_enabled|aof_rewrite_in_progress|aof_last_write_status|aof_current_size|aof_base_size):'

echo "\$ cat $DATA/appendonlydir/appendonly.aof.manifest"
cat "$DATA/appendonlydir/appendonly.aof.manifest"
echo

INCR=$(ls -t "$DATA"/appendonlydir/*.incr.aof | head -n 1)
echo "\$ cat $INCR    (formato RESP: *N = nº de argumentos, \$N = tamanho em bytes)"
tr -d '\r' < "$INCR"
echo

titulo "FIM — saída salva em ./saida/tarefa1.txt"
