#!/bin/sh
# Tarefa 2 — Escrita e durabilidade
# Qual log protege a escrita? Mostrar o log crescendo, derrubar o processo
# com kill -9 e mostrar a recuperação.
#
# O script sobe uma instância própria do redis-server dentro deste container
# (mesma imagem do servidor principal). Assim ele pode matar o processo com
# kill -9 e religá-lo sem derrubar o restante do ambiente.
# O RDB fica DESLIGADO (save ""): se os dados voltarem, foi o AOF que os protegeu.

set -u
H=127.0.0.1
P=6380
DIR=${TAREFA2_DIR:-/saida/tarefa2}     # dados ficam visíveis no host em ./saida/tarefa2
AOFDIR=$DIR/appendonlydir
LOTES=5
POR_LOTE=200

cli()    { redis-cli -h "$H" -p "$P" "$@"; }
run()    { echo "redis> $*"; cli "$@"; echo; }
titulo() {
  echo
  echo "=================================================================="
  echo " $*"
  echo "=================================================================="
}
info()   { echo "redis> INFO $1   (trecho)"; cli INFO "$1" | tr -d '\r' | grep -E "$2"; echo; }

sobe() {   # $1 = nome do arquivo de log do processo
  redis-server --port "$P" --bind "$H" --dir "$DIR" \
    --appendonly yes --appendfsync everysec --save "" \
    --daemonize no --logfile "$DIR/$1" &
  PID=$!   # processo filho deste script: o wait abaixo recolhe o processo morto
  until cli PING 2>/dev/null | grep -q PONG; do sleep 0.2; done
  while cli INFO persistence | tr -d '\r' | grep -q '^loading:1'; do sleep 0.2; done
}

tamanho_aof() { cat "$AOFDIR"/*.incr.aof | wc -c | tr -d ' '; }

# ------------------------------------------------------------------
titulo "0. SUBINDO O SERVIDOR (AOF ligado, RDB desligado)"
rm -rf "$DIR" && mkdir -p "$DIR"
sobe redis-processo1.log
info server '^(redis_version|process_id|run_id|tcp_port):'
run CONFIG GET appendonly appendfsync save appenddirname

# ------------------------------------------------------------------
titulo "1. QUAL LOG PROTEGE A ESCRITA? -> AOF (Append Only File)"
info persistence '^(aof_enabled|rdb_bgsave_in_progress):'
echo "\$ cat $AOFDIR/appendonly.aof.manifest"
cat "$AOFDIR/appendonly.aof.manifest"
echo
echo "\$ ls -l $DIR $AOFDIR"
ls -l "$DIR" "$AOFDIR"
echo

# ------------------------------------------------------------------
titulo "2. O LOG CRESCENDO A CADA LOTE DE ESCRITAS"
printf "%-6s %-10s %-18s %-20s\n" "lote" "DBSIZE" "aof_current_size" "bytes no .incr.aof"
printf "%-6s %-10s %-18s %-20s\n" "0" "$(cli DBSIZE)" \
  "$(cli INFO persistence | tr -d '\r' | sed -n 's/^aof_current_size://p')" "$(tamanho_aof)"
lote=1
while [ "$lote" -le "$LOTES" ]; do
  ini=$(( (lote - 1) * POR_LOTE + 1 ))
  fim=$(( lote * POR_LOTE ))
  # cada leitura: sensor A320, hora h<i>, temperatura determinística
  seq "$ini" "$fim" | awk '{ printf "HSET leitura:A320:h%d sensor A320 hora h%d temp %.1f\n", $1, $1, 20 + ($1 % 100) / 10 }' \
    | cli > /dev/null
  sleep 1.2   # appendfsync everysec: espera o fsync do último segundo
  printf "%-6s %-10s %-18s %-20s\n" "$lote" "$(cli DBSIZE)" \
    "$(cli INFO persistence | tr -d '\r' | sed -n 's/^aof_current_size://p')" "$(tamanho_aof)"
  lote=$(( lote + 1 ))
done
echo

# a leitura do enunciado, gravada por último
run HSET leitura:A320:10h sensor A320 hora 10h temp 27.9
sleep 1.2

INCR=$(ls "$AOFDIR"/*.incr.aof)
echo "\$ tail -n 18 $INCR    (últimos comandos no log, formato RESP)"
tr -d '\r' < "$INCR" | tail -n 18
echo

# ------------------------------------------------------------------
titulo "3. ESTADO ANTES DA QUEDA"
run DBSIZE
run HGETALL leitura:A320:10h
run HGETALL leitura:A320:h1000
info persistence '^(aof_current_size|aof_last_write_status):'
ANTES=$(cli DBSIZE)

# ------------------------------------------------------------------
titulo "4. DERRUBANDO O PROCESSO COM kill -9 (SIGKILL, sem desligamento limpo)"
echo "\$ ps | grep redis-server"
ps | grep '[r]edis-server'
echo
echo "\$ kill -9 $PID"
kill -9 "$PID"
wait "$PID"
echo "código de saída do processo: $?   (137 = 128 + 9 -> morto pelo sinal 9, SIGKILL)"
echo
echo "\$ ps | grep redis-server    (nenhum processo)"
ps | grep '[r]edis-server' || echo "(vazio)"
echo
echo "redis> PING"
cli PING 2>&1
echo
echo "\$ tail -n 3 $DIR/redis-processo1.log    (nenhuma mensagem de shutdown: o processo morreu sem aviso)"
tail -n 3 "$DIR/redis-processo1.log"
echo
echo "\$ ls -l $DIR $AOFDIR    (o log continua no disco; não existe dump.rdb)"
ls -l "$DIR" "$AOFDIR"
echo
echo "\$ redis-check-aof $AOFDIR/appendonly.aof.manifest    (integridade do log após a queda)"
redis-check-aof "$AOFDIR/appendonly.aof.manifest"
echo

# ------------------------------------------------------------------
titulo "5. RECUPERAÇÃO: NOVO PROCESSO REEXECUTA O AOF"
sobe redis-processo2.log
info server '^(process_id|run_id|uptime_in_seconds):'
echo "\$ grep do log do novo processo"
grep -E "Reading RDB|DB loaded|Done loading|Ready to accept" "$DIR/redis-processo2.log"
echo
run DBSIZE
run HGETALL leitura:A320:10h
run HGETALL leitura:A320:h1000
info persistence '^(aof_enabled|aof_current_size|aof_last_write_status):'

DEPOIS=$(cli DBSIZE)
echo "Chaves antes do kill -9: $ANTES | depois da recuperação: $DEPOIS"
if [ "$ANTES" = "$DEPOIS" ]; then echo "RESULTADO: nenhuma escrita confirmada foi perdida."; else echo "RESULTADO: diferença de $((ANTES - DEPOIS)) chaves."; fi

cli SHUTDOWN NOSAVE > /dev/null 2>&1
wait "$PID" 2>/dev/null
titulo "FIM — arquivos da demonstração em $DIR"
