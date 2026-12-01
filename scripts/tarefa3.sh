#!/bin/sh
# Tarefa 3 — Concorrência e versões
#   - O que um cliente vê, o outro vê?
#   - Onde fica a versão antiga?
#   - O que acontece com dois escritores?
#
# Analogia: um quadro branco (a memória) e um único atendente (a thread do Redis)
# que executa um pedido de cada vez. Não há rascunhos nem versões antigas.
# Para vários pedidos irem juntos, o cliente usa um envelope: MULTI ... EXEC.
#
# O script sobe uma instância própria do redis-server (porta 6381) para controlar
# quando os snapshots (fotos do quadro) são tirados, sem mexer no servidor principal.

set -u
H=127.0.0.1
P=6381
DIR=${TAREFA3_DIR:-/saida/tarefa3}     # snapshots ficam visíveis no host em ./saida/tarefa3
K=leitura:A320:10h

cli()    { redis-cli -h "$H" -p "$P" "$@"; }
titulo() {
  echo
  echo "=================================================================="
  echo " $*"
  echo "=================================================================="
}
info()   { echo "redis> INFO $1   (trecho)"; cli INFO "$1" | tr -d '\r' | grep -E "$2"; echo; }
# A e B são conexões diferentes (cada chamada abre a sua conexão)
A()      { echo "[cliente A] redis> $*"; cli "$@" | sed 's/^$/(nil)/'; echo; }
B()      { echo "[cliente B] redis> $*"; cli "$@" | sed 's/^$/(nil)/'; echo; }

# "Foto": estado do quadro visto pelos dois clientes num mesmo instante
foto() {
  echo "---- FOTO $(date +%H:%M:%S) — $* ----"
  echo "  cliente A vê: $(cli HGETALL "$K" | tr '\n' ' ')"
  echo "  cliente B vê: $(cli HGETALL "$K" | tr '\n' ' ')"
  echo
}

# Snapshot em disco: BGSAVE (fork + copy-on-write) e cópia com nome próprio
snapshot() {   # $1 = nome do arquivo
  cli BGSAVE > /dev/null
  sleep 0.3
  while cli INFO persistence | tr -d '\r' | grep -q '^rdb_bgsave_in_progress:1'; do sleep 0.2; done
  cp "$DIR/dump.rdb" "$DIR/$1"
  echo "\$ BGSAVE -> $DIR/$1"
  info persistence '^(rdb_last_bgsave_status|rdb_changes_since_last_save|rdb_last_cow_size):'
}

# Valores legíveis dentro de um arquivo .rdb (rdbcompression no)
no_arquivo() { tr -c '[:print:]' '\n' < "$1" | grep -E '^[0-9]+\.[0-9]$|^[0-9]+h$' | tr '\n' ' '; }

# Sessão persistente do cliente A (mantém a mesma conexão aberta entre os passos)
sessao_A_abre()  { rm -f "$DIR/a.in" "$DIR/a.out"; mkfifo "$DIR/a.in"
                   cli < "$DIR/a.in" > "$DIR/a.out" & APID=$!; exec 3> "$DIR/a.in"; }
sessao_A_envia() { echo "[cliente A, mesma conexão] redis> $*"; echo "$*" >&3; sleep 0.4; }
sessao_A_mostra(){ echo "  respostas recebidas por A até agora:"; sed 's/^$/(nil)/; s/^/    /' "$DIR/a.out"; echo; }
sessao_A_fecha() { exec 3>&-; wait "$APID"; rm -f "$DIR/a.in" "$DIR/a.out"; }

# ------------------------------------------------------------------
titulo "0. SUBINDO O SERVIDOR (snapshots só quando o script pedir)"
rm -rf "$DIR" && mkdir -p "$DIR"
redis-server --port "$P" --bind "$H" --dir "$DIR" --appendonly no --save "" \
  --rdbcompression no --daemonize no --logfile "$DIR/redis.log" &
SPID=$!
until cli PING 2>/dev/null | grep -q PONG; do sleep 0.2; done
info server '^(redis_version|process_id|tcp_port):'
echo "redis> CONFIG GET io-threads    (um único atendente executa os comandos)"
cli CONFIG GET io-threads
echo

# ------------------------------------------------------------------
titulo "1. O QUE UM VÊ, O OUTRO VÊ? -> sim, imediatamente (um quadro só)"
A HSET "$K" sensor A320 hora 10h temp 27.9
B HGET "$K" temp
A HSET "$K" temp 28.0
B HGET "$K" temp
foto "depois das escritas de A"

# ------------------------------------------------------------------
titulo "2. ONDE FICA A VERSÃO ANTIGA? -> na memória, em lugar nenhum"
A HSET "$K" temp 27.9
snapshot snapshot-1.rdb
foto "momento do snapshot-1"

A HSET "$K" temp 28.4
foto "depois de sobrescrever temp"
echo "A memória só tem um valor por campo: o novo apagou o antigo no próprio lugar."
B HGET "$K" temp
echo "Comparando o quadro (memória) com a foto em disco:"
echo "  memória agora ......... temp = $(cli HGET "$K" temp)"
echo "  snapshot-1.rdb ........ $(no_arquivo "$DIR/snapshot-1.rdb")"
echo
info persistence '^rdb_changes_since_last_save:'
echo "(1 mudança desde a foto: a versão 27.9 só existe no arquivo do snapshot)"
echo

snapshot snapshot-2.rdb
echo "\$ ls -l $DIR/*.rdb"
ls -l "$DIR"/snapshot-*.rdb
echo
echo "Conteúdo legível de cada foto:"
echo "  snapshot-1.rdb: $(no_arquivo "$DIR/snapshot-1.rdb")"
echo "  snapshot-2.rdb: $(no_arquivo "$DIR/snapshot-2.rdb")"
echo

# ------------------------------------------------------------------
titulo "3. DOIS ESCRITORES SEM ENVELOPE: atualização perdida"
echo "Cada cliente quer somar +1 em 'leituras:total' fazendo LER -> calcular -> ESCREVER."
echo "O atendente executa um pedido por vez, mas os pedidos dos dois se intercalam:"
echo
A SET leituras:total 10
va=$(cli GET leituras:total); echo "[cliente A] GET leituras:total -> $va"
vb=$(cli GET leituras:total); echo "[cliente B] GET leituras:total -> $vb"
echo "[cliente A] SET leituras:total $((va + 1))"; cli SET leituras:total $((va + 1)) > /dev/null
echo "[cliente B] SET leituras:total $((vb + 1))"; cli SET leituras:total $((vb + 1)) > /dev/null
echo
B GET leituras:total
echo "Esperado 12, ficou $(cli GET leituras:total): a escrita de A foi sobrescrita (last write wins)."
echo

# ------------------------------------------------------------------
titulo "4. DOIS ESCRITORES COM UM ÚNICO PEDIDO: INCR (ler e escrever num só comando)"
A SET leituras:total 0
echo "\$ dois clientes em paralelo, 5000 INCR cada"
redis-cli -h "$H" -p "$P" -r 5000 INCR leituras:total > /dev/null &
P1=$!
redis-cli -h "$H" -p "$P" -r 5000 INCR leituras:total > /dev/null &
P2=$!
wait "$P1" "$P2"
B GET leituras:total
echo "10000 exatos: o atendente nunca executa dois pedidos ao mesmo tempo."
echo

# ------------------------------------------------------------------
titulo "5. O ENVELOPE: MULTI ... EXEC"
foto "antes do envelope"
sessao_A_abre
sessao_A_envia MULTI
sessao_A_envia HSET "$K" temp 29.1
sessao_A_envia HSET "$K" hora 11h
sessao_A_mostra
echo "Enquanto o envelope de A está aberto, B lê o quadro:"
B HGETALL "$K"
echo "B ainda vê o valor antigo: os pedidos de A estão só na fila (QUEUED), nada foi executado."
echo
sessao_A_envia EXEC
sessao_A_mostra
sessao_A_fecha
foto "depois do EXEC"
echo "Os dois campos mudaram juntos, num único passo do atendente."
echo

# ------------------------------------------------------------------
titulo "6. DOIS ESCRITORES COM ENVELOPE VIGIADO: WATCH + MULTI/EXEC"
A SET leituras:total 10
sessao_A_abre
sessao_A_envia WATCH leituras:total
sessao_A_envia GET leituras:total
echo "A leu 10 e vai escrever 11. Antes de A entregar o envelope, B escreve:"
B SET leituras:total 11
sessao_A_envia MULTI
sessao_A_envia SET leituras:total 11
sessao_A_envia EXEC
sessao_A_mostra
sessao_A_fecha
echo "O último EXEC respondeu (nil): o envelope foi DESCARTADO porque a chave vigiada"
echo "mudou. A não sobrescreveu B; ele deve ler de novo e tentar outra vez:"
echo
sessao_A_abre
sessao_A_envia WATCH leituras:total
sessao_A_envia GET leituras:total
sessao_A_envia MULTI
sessao_A_envia SET leituras:total 12
sessao_A_envia EXEC
sessao_A_mostra
sessao_A_fecha
B GET leituras:total
echo "Agora 12: nenhuma atualização foi perdida."

cli SHUTDOWN NOSAVE > /dev/null 2>&1
wait "$SPID" 2>/dev/null
titulo "FIM — snapshots da demonstração em $DIR"
