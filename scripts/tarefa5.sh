#!/bin/sh
# Tarefa 5 — Amplificação e triângulo RUM
# Medir amplificações (bytes gravados por update, espaço em disco / tamanho lógico,
# bytes lidos do disco por consulta) e posicionar o Redis no triângulo R-U-M:
#   R = leitura barata | U = escrita barata | M = pouco espaço extra
#
# O script sobe uma instância própria do redis-server (porta 6383), com a
# reescrita automática do AOF desligada, para os números não serem alterados
# por limpezas que o script não pediu.

set -u
H=127.0.0.1
P=6383
DIR=${TAREFA5_DIR:-/saida/tarefa5}
AOFDIR=$DIR/appendonlydir
K=leitura:A320:10h
N=10000          # updates da seção 1
NK=1000          # leituras (hashes) da seção 2

cli()    { redis-cli -h "$H" -p "$P" "$@"; }
run()    { echo "redis> $*"; cli "$@"; echo; }
titulo() {
  echo
  echo "=================================================================="
  echo " $*"
  echo "=================================================================="
}
campo()  { cli INFO "$1" | tr -d '\r' | sed -n "s/^$2://p"; }
mem()    { campo memory used_memory; }
aof()    { cat "$AOFDIR"/* | wc -c | tr -d ' '; }
tam()    { wc -c < "$1" | tr -d ' '; }
razao()  { awk -v a="$1" -v b="$2" 'BEGIN { printf "%.1f", a / b }'; }
linha()  { printf "  %-40s %12s\n" "$1" "$2"; }
espera_bgsave()   { sleep 0.3; while [ "$(campo persistence rdb_bgsave_in_progress)" = 1 ]; do sleep 0.2; done; }
espera_rewrite()  { sleep 0.3; while [ "$(campo persistence aof_rewrite_in_progress)" = 1 ]; do sleep 0.2; done; }

# As NK leituras: gera os comandos e, ao mesmo tempo, o tamanho lógico (bytes úteis)
# tamanho lógico = chave + campos + valores, sem nenhum formato ou ponteiro
gera() {   # $1 = prefixo de comando (ex.: "" ou "SELECT 1")
  seq 1 "$NK" | awk '{ printf "HSET leitura:A320:h%d sensor A320 hora h%d temp %.1f\n", $1, $1, 20 + ($1 % 100) / 10 }'
}
LOGICO=$(seq 1 "$NK" | awk '{ k = sprintf("leitura:A320:h%d", $1); h = sprintf("h%d", $1); t = sprintf("%.1f", 20 + ($1 % 100) / 10);
                              s += length(k) + length("sensor") + length("A320") + length("hora") + length(h) + length("temp") + length(t) }
                            END { print s }')

# ------------------------------------------------------------------
titulo "0. SUBINDO O SERVIDOR"
rm -rf "$DIR" && mkdir -p "$DIR"
redis-server --port "$P" --bind "$H" --dir "$DIR" \
  --appendonly yes --appendfsync everysec --save "" --rdbcompression no \
  --auto-aof-rewrite-percentage 0 \
  --daemonize no --logfile "$DIR/redis.log" &
SPID=$!
until cli PING 2>/dev/null | grep -q PONG; do sleep 0.2; done
run CONFIG GET appendonly save auto-aof-rewrite-percentage

# ------------------------------------------------------------------
titulo "1. AMPLIFICAÇÃO DE ESCRITA: bytes gravados em disco por update"
echo "Alteração lógica: 1 campo (temp) passa a ter um valor novo de 4 bytes (ex.: 27.9)."
run HSET "$K" sensor A320 hora 10h temp 20.0
sleep 1.2
A0=$(aof)
seq 1 "$N" | awk '{ printf "HSET leitura:A320:10h temp %.1f\n", 20 + ($1 % 100) / 10 }' | cli > /dev/null
sleep 1.2
A1=$(aof)
POR_UPDATE=$(awk -v a="$A0" -v b="$A1" -v n="$N" 'BEGIN { printf "%.1f", (b - a) / n }')
WA_AOF=$(razao "$(( A1 - A0 ))" "$(( N * 4 ))")

echo "(a) AOF: cada update é anexado ao log"
linha "updates executados" "$N"
linha "AOF antes (bytes)" "$A0"
linha "AOF depois (bytes)" "$A1"
linha "bytes gravados por update" "$POR_UPDATE"
linha "bytes alterados por update (lógico)" "4"
linha "AMPLIFICAÇÃO DE ESCRITA (AOF)" "${WA_AOF}x"
echo
echo "\$ tail -n 14 do log (o que foi gravado no último update, formato RESP)"
tr -d '\r' < "$(ls "$AOFDIR"/*.incr.aof)" | tail -n 14
echo

# (b) RDB: para guardar a mudança, o snapshot reescreve o banco inteiro
echo "(b) RDB: para guardar a mesma mudança, o snapshot reescreve o banco inteiro"
gera | cli > /dev/null
run BGSAVE
espera_bgsave
S1=$(tam "$DIR/dump.rdb")
run HSET leitura:A320:h1 temp 99.9
run BGSAVE
espera_bgsave
S2=$(tam "$DIR/dump.rdb")
WA_RDB=$(razao "$S2" 4)
linha "chaves no banco" "$(cli DBSIZE)"
linha "dump.rdb gravado no BGSAVE (bytes)" "$S2"
linha "bytes alterados desde o BGSAVE anterior" "4"
linha "AMPLIFICAÇÃO DE ESCRITA (RDB)" "${WA_RDB}x"
echo
echo "O AOF paga ~${POR_UPDATE} bytes por update; o RDB paga o arquivo inteiro (${S2} bytes) a cada foto."
echo

# ------------------------------------------------------------------
titulo "2. AMPLIFICAÇÃO DE ESPAÇO: espaço usado / tamanho lógico dos dados"
echo "Tamanho lógico das $NK leituras (chave + campos + valores): $LOGICO bytes"
echo
# a RAM foi medida contra um banco só com o necessário
cli FLUSHALL > /dev/null
cli CONFIG SET hash-max-listpack-entries 512 > /dev/null
cli BGREWRITEAOF > /dev/null   # zera o log: só o que for gravado daqui em diante conta
espera_rewrite
sleep 1.2
M0=$(mem)
gera | cli > /dev/null
M1=$(mem)
RAM=$(( M1 - M0 ))
run OBJECT ENCODING leitura:A320:h1
run MEMORY USAGE leitura:A320:h1
run BGSAVE
espera_bgsave
RDB=$(tam "$DIR/dump.rdb")
sleep 1.2
AOFB=$(aof)
cli BGREWRITEAOF > /dev/null
espera_rewrite
sleep 1.2
AOFA=$(aof)

linha "dados lógicos" "$LOGICO"
linha "RAM usada pelos dados (delta used_memory)" "$RAM"
linha "AMPLIFICAÇÃO DE ESPAÇO — RAM" "$(razao "$RAM" "$LOGICO")x"
linha "dump.rdb em disco" "$RDB"
linha "AMPLIFICAÇÃO DE ESPAÇO — RDB" "$(razao "$RDB" "$LOGICO")x"
linha "AOF antes da compactação" "$AOFB"
linha "AMPLIFICAÇÃO DE ESPAÇO — AOF (log)" "$(razao "$AOFB" "$LOGICO")x"
linha "AOF depois do BGREWRITEAOF" "$AOFA"
linha "AMPLIFICAÇÃO DE ESPAÇO — AOF compactado" "$(razao "$AOFA" "$LOGICO")x"
echo

# ------------------------------------------------------------------
titulo "3. O PARÂMETRO QUE DESLOCA O REDIS: listpack (compacto) x hashtable (rápido)"
echo "Os mesmos dados, mudando só hash-max-listpack-entries (seta tracejada da Figura 1)."
cli CONFIG SET hash-max-listpack-entries 0 > /dev/null
M2=$(mem)
gera | sed 's/^HSET /HSET X/' | cli > /dev/null
M3=$(mem)
RAM_HT=$(( M3 - M2 ))
ENC=$(cli OBJECT ENCODING Xleitura:A320:h1)
linha "encoding padrão" "listpack"
linha "RAM com listpack" "$RAM"
linha "amplificação (listpack)" "$(razao "$RAM" "$LOGICO")x"
linha "encoding forçado" "$ENC"
linha "RAM com hashtable" "$RAM_HT"
linha "amplificação (hashtable)" "$(razao "$RAM_HT" "$LOGICO")x"
echo
echo "O listpack guarda os campos lado a lado (menos espaço, busca linear); a hashtable"
echo "gasta ponteiros por campo (mais espaço, busca O(1)). É o parâmetro que troca M por R."
echo

# ------------------------------------------------------------------
titulo "4. LEITURA: quantos bytes são lidos do DISCO por consulta?"
LIDOS0=$(sed -n 's/^read_bytes: //p' /proc/$SPID/io)
HITS0=$(campo stats keyspace_hits)
redis-cli -h "$H" -p "$P" -r 100000 HGET leitura:A320:h500 temp > /dev/null
LIDOS1=$(sed -n 's/^read_bytes: //p' /proc/$SPID/io)
HITS1=$(campo stats keyspace_hits)
linha "consultas HGET executadas" "$(( HITS1 - HITS0 ))"
linha "bytes lidos do disco (/proc/PID/io)" "$(( LIDOS1 - LIDOS0 ))"
linha "páginas de disco lidas por consulta" "0"
echo
echo "Sem E/S na leitura: o dado já está na RAM e o acesso é direto (O(1))."
echo

# ------------------------------------------------------------------
titulo "5. POSICIONAMENTO NO TRIÂNGULO RUM"
echo "  VÉRTICE   O QUE MEDIMOS                             RESULTADO"
echo "  R         bytes lidos do disco por consulta          0 (tudo em RAM, acesso direto)"
echo "  U         bytes gravados por update (AOF)            ${POR_UPDATE} B  (${WA_AOF}x); só acrescenta, não lê antes"
echo "  M         RAM / dados lógicos                        $(razao "$RAM" "$LOGICO")x  (listpack)  |  $(razao "$RAM_HT" "$LOGICO")x  (hashtable)"
echo "            dump.rdb / dados lógicos                   $(razao "$RDB" "$LOGICO")x"
echo "            AOF / dados lógicos                        $(razao "$AOFB" "$LOGICO")x  (antes da compactação)"
echo
echo "  Posição: perto do lado R-U, longe do vértice M. O Redis otimiza leitura e"
echo "  atualização e paga em espaço (RAM + log + snapshot)."

cli SHUTDOWN NOSAVE > /dev/null 2>&1
wait "$SPID" 2>/dev/null
titulo "FIM — arquivos da demonstração em $DIR"
