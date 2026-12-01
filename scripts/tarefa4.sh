#!/bin/sh
# Tarefa 4 — Limpeza
# Quem remove o que ficou velho (VACUUM, eviction, compactação, nada)?
# Mostrar o "antes" e o "depois" com números.
#
# Resposta do Redis:
#   - na memória: NADA a varrer. Não existem versões antigas (o valor é
#     sobrescrito no lugar), então não há VACUUM;
#   - no disco: COMPACTAÇÃO do log (BGREWRITEAOF), onde as versões antigas se acumulam;
#   - dados com prazo: EXPIRAÇÃO (TTL), removidos pelo próprio servidor;
#   - falta de memória: EVICTION (maxmemory), que descarta chaves pela política.
#
# O script sobe uma instância própria do redis-server (porta 6382), com a
# reescrita automática do AOF desligada, para que cada limpeza aconteça só
# quando o script pedir.

set -u
H=127.0.0.1
P=6382
DIR=${TAREFA4_DIR:-/saida/tarefa4}
AOFDIR=$DIR/appendonlydir
K=leitura:A320:10h
N=10000

cli()    { redis-cli -h "$H" -p "$P" "$@"; }
run()    { echo "redis> $*"; cli "$@"; echo; }
titulo() {
  echo
  echo "=================================================================="
  echo " $*"
  echo "=================================================================="
}
campo()  { cli INFO "$1" | tr -d '\r' | sed -n "s/^$2://p"; }   # um número do INFO
mem()    { campo memory used_memory; }
aof()    { cat "$AOFDIR"/* | wc -c | tr -d ' '; }                 # bytes de todos os arquivos do AOF
expira() { campo keyspace db0 | sed -n 's/.*expires=\([0-9]*\).*/\1/p'; }
linha()  { printf "  %-28s %14s %14s\n" "$1" "$2" "$3"; }
cab()    { linha "" "ANTES" "DEPOIS"; linha "" "-----" "------"; }
espera_rewrite() {
  sleep 0.3
  while [ "$(campo persistence aof_rewrite_in_progress)" = 1 ] || \
        [ "$(campo persistence aof_rewrite_scheduled)" = 1 ]; do sleep 0.2; done
}

# ------------------------------------------------------------------
titulo "0. SUBINDO O SERVIDOR"
rm -rf "$DIR" && mkdir -p "$DIR"
redis-server --port "$P" --bind "$H" --dir "$DIR" \
  --appendonly yes --appendfsync everysec --save "" \
  --auto-aof-rewrite-percentage 0 \
  --daemonize no --logfile "$DIR/redis.log" &
SPID=$!
until cli PING 2>/dev/null | grep -q PONG; do sleep 0.2; done
run CONFIG GET appendonly auto-aof-rewrite-percentage maxmemory maxmemory-policy hz

# ------------------------------------------------------------------
titulo "1. SOBRESCREVER $N VEZES: A MEMÓRIA NÃO ACUMULA LIXO (nada a varrer)"
run HSET "$K" sensor A320 hora 10h temp 20.0
sleep 1.2
M0=$(cli MEMORY USAGE "$K"); D0=$(cli DBSIZE); A0=$(aof)

seq 1 "$N" | awk '{ printf "HSET leitura:A320:10h temp %.1f\n", 20 + ($1 % 100) / 10 }' | cli > /dev/null
run HSET "$K" temp 27.9
sleep 1.2
M1=$(cli MEMORY USAGE "$K"); D1=$(cli DBSIZE); A1=$(aof)

cab
linha "chaves (DBSIZE)"        "$D0" "$D1"
linha "bytes da chave (MEMORY USAGE)" "$M0" "$M1"
linha "log AOF em disco (bytes)" "$A0" "$A1"
echo
echo "Na memória continua 1 chave com 1 valor: cada HSET apagou o anterior no lugar."
echo "No log, porém, estão as $N versões antigas, uma por comando."
echo

# ------------------------------------------------------------------
titulo "2. COMPACTAÇÃO DO LOG: BGREWRITEAOF  <-- SEÇÃO PRINCIPAL DA TAREFA"
echo "\$ ls -l $AOFDIR    (antes)"
ls -l "$AOFDIR"
echo
R0=$(campo persistence aof_rewrites)
run BGREWRITEAOF
espera_rewrite
sleep 1.2
A2=$(aof); R1=$(campo persistence aof_rewrites)
echo "\$ ls -l $AOFDIR    (depois)"
ls -l "$AOFDIR"
echo
cab
linha "log AOF em disco (bytes)" "$A1" "$A2"
linha "reescritas (aof_rewrites)" "$R0" "$R1"
linha "chaves (DBSIZE)"         "$D1" "$(cli DBSIZE)"
echo
echo "O log antigo (base + incr) foi substituído por uma foto do estado atual."
echo "As $N versões antigas sumiram; o dado atual continua intacto:"
run HGETALL "$K"

# ------------------------------------------------------------------
titulo "3. EXPIRAÇÃO (TTL): O SERVIDOR REMOVE O QUE VENCEU"
seq 1 1000 | awk '{ printf "SET leitura:A320:tmp%d %.1f EX 2\n", $1, 20 + ($1 % 100) / 10 }' | cli > /dev/null
run TTL leitura:A320:tmp1
E0=$(campo stats expired_keys); D0=$(cli DBSIZE); X0=$(expira); M0=$(mem)
echo "Aguardando 3 s, SEM nenhum cliente acessar essas chaves..."
sleep 3
E1=$(campo stats expired_keys); D1=$(cli DBSIZE); X1=$(expira); M1=$(mem)
cab
linha "chaves (DBSIZE)"          "$D0" "$D1"
linha "chaves com TTL (expires)" "$X0" "${X1:-0}"
linha "removidas (expired_keys)" "$E0" "$E1"
linha "RAM usada (used_memory)"   "$M0" "$M1"
echo
echo "Quem removeu foi o ciclo ativo de expiração do servidor (roda 'hz' vezes por segundo)."
echo

# ------------------------------------------------------------------
titulo "4. EVICTION: SEM ESPAÇO, O SERVIDOR DESCARTA CHAVES"
LIMITE=$(( $(mem) + 1048576 ))   # memória atual + 1 MB
run CONFIG SET maxmemory "$LIMITE"
run CONFIG SET maxmemory-policy allkeys-lru
V0=$(campo stats evicted_keys); D0=$(cli DBSIZE); M0=$(mem)
echo "\$ gravando 20000 leituras (~2-3 MB) num espaço de 1 MB"
seq 1 20000 | awk '{ printf "HSET leitura:A320:h%d sensor A320 hora h%d temp %.1f obs registro-do-sensor-A320-na-ala-norte\n", $1, $1, 20 + ($1 % 100) / 10 }' | cli > /dev/null
V1=$(campo stats evicted_keys); D1=$(cli DBSIZE); M1=$(mem)
cab
linha "chaves gravadas"          "-" "20000"
linha "chaves (DBSIZE)"          "$D0" "$D1"
linha "descartadas (evicted_keys)" "$V0" "$V1"
linha "RAM usada (used_memory)"   "$M0" "$M1"
linha "limite (maxmemory)"       "$LIMITE" "$LIMITE"
echo
echo "As chaves menos usadas recentemente (LRU) foram descartadas para caber no limite."
echo

# ------------------------------------------------------------------
titulo "5. RESUMO: QUEM LIMPA O QUÊ NO REDIS"
cat <<'FIM'
  MECANISMO          O QUE REMOVE                       QUANDO
  VACUUM             não existe (sem versões antigas)   -
  BGREWRITEAOF       versões antigas no log em disco    manual ou auto-aof-rewrite-*
  Expiração (TTL)    chaves com prazo vencido           contínuo (hz) e ao acessar
  Eviction           chaves pela política (LRU...)      ao atingir maxmemory
FIM

cli SHUTDOWN NOSAVE > /dev/null 2>&1
wait "$SPID" 2>/dev/null
titulo "FIM — arquivos da demonstração em $DIR"
