#!/bin/sh
# Tarefa 6 — Índice secundário especializado: BUSCA TEXTUAL
#   - Onde o índice mora?
#   - Ele é atualizado junto com o dado? (Teste: grave e busque imediatamente.)
#
# O índice é um ÍNDICE INVERTIDO montado com estruturas nativas do Redis.
#   idx:t:<termo>   SET   termo -> chaves que contêm o termo (também sensor:A320, hora:10h)
#   idx:doc:<chave> SET   chave -> termos que ela contém (para saber o que remover ao alterar)
#   idx:temp        ZSET  faixa numérica de temperatura (score = temp, membro = chave)
# Os dados continuam sendo hashes leitura:<sensor>:<id> (campos sensor, hora, temp, obs).
# Quem mantém o índice em dia é a APLICAÇÃO (um script Lua atômico), não o servidor.
#
# O script sobe uma instância própria do redis-server (porta 6384).

set -u
H=127.0.0.1
P=6384
DIR=${TAREFA6_DIR:-/saida/tarefa6}
NK=${TAREFA6_DOCS:-20000}       # leituras (hashes) com o prefixo leitura:
SPID=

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
linha()  { printf "  %-46s %14s\n" "$1" "$2"; }
razao()  { awk -v a="$1" -v b="$2" 'BEGIN { if (b == 0) print "n/d"; else printf "%.2f", a / b }'; }
usec()   { cli INFO commandstats | tr -d '\r' | grep -i "^cmdstat_$1:" | sed -n 's/.*usec_per_call=\([0-9.]*\).*/\1/p'; }
# nº de chaves que respondem a uma busca por AND de termos (ex.: busca pico detectado)
busca()  { n=$#; set -- $(for t in "$@"; do echo "idx:t:$t"; done); cli SINTERCARD "$n" "$@"; }
# soma de bytes (MEMORY USAGE) de todas as chaves de um padrão
bytes()  { cli --scan --pattern "$1" | awk '{ print "MEMORY USAGE " $0 }' | cli | awk '{ s += $1 } END { print s + 0 }'; }

sobe() {
  redis-server --port "$P" --bind "$H" --dir "$DIR" --save "" --appendonly no \
    --daemonize no --logfile "$DIR/redis.log" &
  SPID=$!
  until cli PING 2>/dev/null | grep -q PONG; do sleep 0.2; done
  while cli INFO persistence | tr -d '\r' | grep -q '^loading:1'; do sleep 0.2; done
}

# ---- Lua: o mesmo código mantém dado e índice, de forma atômica --------------------
LUA_COMUM=$(cat <<'EOF'
local function desindexa(k)
  for _, w in ipairs(redis.call('SMEMBERS', 'idx:doc:' .. k)) do redis.call('SREM', 'idx:t:' .. w, k) end
  redis.call('DEL', 'idx:doc:' .. k)
  redis.call('ZREM', 'idx:temp', k)
end
local function indexa(k)
  local f = redis.call('HMGET', k, 'sensor', 'hora', 'temp', 'obs')
  local termos = {}
  if f[4] then for w in string.gmatch(string.lower(f[4]), '%w+') do termos[#termos + 1] = w end end
  if f[1] then termos[#termos + 1] = 'sensor:' .. f[1] end
  if f[2] then termos[#termos + 1] = 'hora:' .. f[2] end
  for _, w in ipairs(termos) do
    redis.call('SADD', 'idx:t:' .. w, k)
    redis.call('SADD', 'idx:doc:' .. k, w)
  end
  if f[3] then redis.call('ZADD', 'idx:temp', f[3], k) end
end
EOF
)
LUA_GRAVA=$(cat <<'EOF'
desindexa(KEYS[1])
redis.call('HSET', KEYS[1], 'sensor', ARGV[1], 'hora', ARGV[2], 'temp', ARGV[3], 'obs', ARGV[4])
indexa(KEYS[1])
return 1
EOF
)
LUA_APAGA=$(cat <<'EOF'
desindexa(KEYS[1])
return redis.call('DEL', KEYS[1])
EOF
)
LUA_BACKFILL=$(cat <<'EOF'
local c, n = '0', 0
repeat
  local r = redis.call('SCAN', c, 'MATCH', 'leitura:*', 'COUNT', 1000)
  c = r[1]
  for _, k in ipairs(r[2]) do indexa(k) n = n + 1 end
until c == '0'
return n
EOF
)
LUA_VARREDURA=$(cat <<'EOF'
local n = 0
for _, k in ipairs(redis.call('KEYS', 'leitura:*')) do
  local f = redis.call('HMGET', k, 'sensor', 'obs')
  if f[1] == 'A320' and f[2] and string.find(string.lower(f[2]), 'turbulencia', 1, true) then n = n + 1 end
end
return n
EOF
)
grava()   { cli EVAL "$LUA_COMUM $LUA_GRAVA" 1 "$@"; }     # chave sensor hora temp obs
apaga()   { cli EVAL "$LUA_COMUM $LUA_APAGA" 1 "$@"; }

# ------------------------------------------------------------------
titulo "0. SUBINDO O SERVIDOR"
rm -rf "$DIR" && mkdir -p "$DIR"
sobe
cli INFO server | tr -d '\r' | grep -E '^(redis_version|process_id|tcp_port):'
echo
echo "Escolha desta tarefa: BUSCA TEXTUAL, com índice invertido em SET/ZSET (sem módulos)."

# ------------------------------------------------------------------
titulo "1. OS DADOS: $NK HASHES COM O PREFIXO leitura:  (AINDA SEM ÍNDICE)"
seq 1 "$NK" | awk '
  BEGIN { split("A320 B737 A380", S, " ")
          split("leitura normal sem anomalias na ala norte|pico de temperatura detectado durante a decolagem|oscilacao registrada no cruzeiro|sensor recalibrado apos manutencao programada|queda de temperatura na descida", F, "|") }
  { s = S[$1 % 3 + 1]; h = ($1 % 24) "h"; t = sprintf("%.1f", 20 + ($1 % 100) / 10)
    o = F[$1 % 5 + 1]; if ($1 % 25 == 2) o = o " com turbulencia forte"
    printf "HSET leitura:%s:%d sensor %s hora %s temp %s obs \"%s\"\n", s, $1, s, h, t, o }' | cli > /dev/null
run HSET leitura:A320:10h sensor A320 hora 10h temp 27.9 obs "pico de temperatura detectado na ala norte"
run DBSIZE
run HGETALL leitura:A320:10h
M_SEM=$(mem)
D_SEM=$(cli DBSIZE)
echo "Sem índice, buscar por 'turbulencia' não acha nada (o Redis não procura dentro de valores):"
echo "redis> SINTERCARD 1 idx:t:turbulencia"
cli SINTERCARD 1 idx:t:turbulencia
echo

# ------------------------------------------------------------------
titulo "2. ONDE O ÍNDICE MORA?  <-- RESPONDE À 1ª PERGUNTA"
echo "Construindo o índice sobre os hashes que já existem (SCAN por prefixo leitura:*):"
echo "redis> EVAL <backfill> 0"
cli EVAL "$LUA_COMUM $LUA_BACKFILL" 0
echo
M_COM=$(mem)
D_COM=$(cli DBSIZE)
echo "O índice é feito de chaves comuns, no mesmo banco e na mesma RAM dos dados:"
linha "DBSIZE antes do índice" "$D_SEM"
linha "DBSIZE depois do índice" "$D_COM"
linha "chaves novas (termos + documentos + temp)" "$(( D_COM - D_SEM ))"
echo
run TYPE idx:t:turbulencia
run SCARD idx:t:turbulencia
run MEMORY USAGE idx:t:turbulencia
run TYPE idx:temp
run SMEMBERS idx:doc:leitura:A320:10h
echo "O que cada estrutura guarda:"
echo "redis> ZRANGEBYSCORE idx:temp 27.9 27.9 LIMIT 0 3"
cli ZRANGEBYSCORE idx:temp 27.9 27.9 LIMIT 0 3
echo
echo "Quanto de RAM o índice custa:"
B_T=$(bytes 'idx:t:*'); B_D=$(bytes 'idx:doc:*'); B_N=$(cli MEMORY USAGE idx:temp)
NTERMOS=$(cli --scan --pattern 'idx:t:*' | wc -l | tr -d ' ')
linha "termos distintos (chaves idx:t:*)" "$NTERMOS"
linha "listas invertidas idx:t:* (bytes)" "$B_T"
linha "termos por documento idx:doc:* (bytes)" "$B_D"
linha "faixa numérica idx:temp (bytes)" "$B_N"
linha "used_memory antes do índice (bytes)" "$M_SEM"
linha "used_memory depois do índice (bytes)" "$M_COM"
linha "RAM acrescentada pelo índice (bytes)" "$(( M_COM - M_SEM ))"
linha "índice / dados (RAM)" "$(razao "$(( M_COM - M_SEM ))" "$M_SEM")x"
echo

# ------------------------------------------------------------------
titulo "3. A BUSCA FUNCIONANDO (TEXTO + TAG + FAIXA NUMÉRICA)"
echo "Documentos com 'turbulencia' (AND com sensor A320):"
run SINTERCARD 1 idx:t:turbulencia
run SINTERCARD 2 idx:t:turbulencia idx:t:sensor:A320
echo "Texto 'pico' AND 'detectado' AND sensor A320 (SINTER cruza as listas invertidas):"
run SINTER idx:t:pico idx:t:detectado idx:t:sensor:A320 idx:t:hora:10h
echo "Faixa numérica de temperatura 27.9 a 27.9, cruzada com 'pico':"
cli ZRANGESTORE tmp:faixa idx:temp 27.9 27.9 BYSCORE > /dev/null
cli EXPIRE tmp:faixa 5 > /dev/null
run SINTER idx:t:pico tmp:faixa idx:t:sensor:A320
echo "A leitura do enunciado (A320, 10h, 27.9):"
run SINTER idx:t:sensor:A320 idx:t:hora:10h tmp:faixa

# ------------------------------------------------------------------
titulo "4. ATUALIZADO JUNTO COM O DADO? TESTE: GRAVE E BUSQUE IMEDIATAMENTE"
echo "(a) Gravação comum (só HSET), depois busca imediata:"
run HSET leitura:A320:novo1 sensor A320 hora 11h temp 28.1 obs "sinal inedito zebra detectado"
echo "redis> HGET leitura:A320:novo1 obs"; cli HGET leitura:A320:novo1 obs
echo "redis> SINTERCARD 1 idx:t:zebra   (o dado existe, mas a busca não o vê)"
cli SINTERCARD 1 idx:t:zebra
echo
echo "(b) Gravação pelo script (dado + índice no mesmo passo atômico), depois busca imediata:"
echo "redis> EVAL <grava> 1 leitura:A320:novo2 A320 11h 28.1 'sinal inedito zebra detectado'"
grava leitura:A320:novo2 A320 11h 28.1 "sinal inedito zebra detectado"
echo "redis> SINTERCARD 1 idx:t:zebra"
cli SINTERCARD 1 idx:t:zebra
echo
echo "(c) Repetindo 300 vezes, com um termo único em cada gravação:"
OK_SEM=0; OK_COM=0; i=1
while [ "$i" -le 300 ]; do
  cli HSET "leitura:A320:s$i" sensor A320 hora 12h temp 25.0 obs "marcasem$i" > /dev/null
  [ "$(busca "marcasem$i")" = "1" ] && OK_SEM=$(( OK_SEM + 1 ))
  grava "leitura:A320:c$i" A320 12h 25.0 "marcacom$i" > /dev/null
  [ "$(busca "marcacom$i")" = "1" ] && OK_COM=$(( OK_COM + 1 ))
  i=$(( i + 1 ))
done
linha "gravações seguidas de busca imediata" "300"
linha "achadas com HSET comum" "$OK_SEM"
linha "achadas com o script (dado + índice)" "$OK_COM"
echo
echo "(d) ALTERAR o texto pelo script: o termo antigo sai do índice e o novo entra:"
linha "'zebra' (leitura:A320:novo2) antes" "$(busca zebra)"
grava leitura:A320:novo2 A320 11h 28.1 "sinal inedito girafa detectado" > /dev/null
echo "  (o 'zebra' restante é o de novo1, gravado sem script)"
linha "'zebra' depois da alteração" "$(busca zebra)"
linha "'girafa' depois da alteração" "$(busca girafa)"
echo
echo "(e) APAGAR pelo script: o documento sai do índice:"
linha "'girafa' antes do apagar" "$(busca girafa)"
apaga leitura:A320:novo2 > /dev/null
linha "'girafa' depois do apagar" "$(busca girafa)"
echo
echo "(f) EXPIRAR (TTL): o servidor apaga o dado, mas NÃO conhece o índice:"
grava leitura:A320:efemero A320 13h 26.0 "registro efemero" > /dev/null
cli EXPIRE leitura:A320:efemero 2 > /dev/null
linha "'efemero' logo após gravar" "$(busca efemero)"
sleep 3
linha "'efemero' após 3 s (índice desatualizado)" "$(busca efemero)"
linha "a chave ainda existe? (EXISTS)" "$(cli EXISTS leitura:A320:efemero)"
echo "A busca devolve uma chave que não existe mais. Limpeza pelo script:"
apaga leitura:A320:efemero > /dev/null
linha "'efemero' depois da limpeza" "$(busca efemero)"
echo

# ------------------------------------------------------------------
titulo "5. POR QUE VALE A MEMÓRIA: ÍNDICE x VARREDURA DE TODAS AS CHAVES"
cli CONFIG RESETSTAT > /dev/null
redis-cli -h "$H" -p "$P" -r 20 SINTERCARD 2 idx:t:turbulencia idx:t:sensor:A320 > /dev/null
U_IDX=$(usec sintercard)
redis-cli -h "$H" -p "$P" -r 20 EVAL "$LUA_VARREDURA" 0 > /dev/null
U_SCAN=$(usec eval)
echo "Mesma pergunta ('turbulencia' no sensor A320?) sobre ~$NK documentos, média de 20 execuções:"
linha "resposta pelo índice (SINTERCARD)" "$(busca turbulencia sensor:A320)"
linha "índice — µs por consulta" "${U_IDX:-n/d}"
linha "varredura de todas as chaves — µs por consulta" "${U_SCAN:-n/d}"
linha "varredura é mais lenta, vezes" "$(razao "${U_SCAN:-0}" "${U_IDX:-0}")"
linha "preço em RAM do índice (bytes)" "$(( M_COM - M_SEM ))"
echo

# ------------------------------------------------------------------
titulo "6. O ÍNDICE SOBREVIVE A UM REINÍCIO?"
echo "\$ SHUTDOWN SAVE (grava dump.rdb) e novo redis-server"
ANTES_D=$(cli DBSIZE); ANTES_B=$(busca turbulencia sensor:A320)
cli SHUTDOWN SAVE > /dev/null 2>&1
wait "$SPID" 2>/dev/null
ls -l "$DIR/dump.rdb"
sobe
linha "DBSIZE antes / depois" "$ANTES_D / $(cli DBSIZE)"
linha "busca (turbulencia, A320) antes / depois" "$ANTES_B / $(busca turbulencia sensor:A320)"
echo "O índice voltou junto com os dados, sem reconstrução: são chaves comuns dentro do dump.rdb."
echo

# ------------------------------------------------------------------
titulo "7. RESUMO"
cat <<FIM
  PERGUNTA                      RESPOSTA (com o medido acima)
  Onde o índice mora?           Na RAM do próprio Redis, como chaves comuns (SET e ZSET) ao
                                lado dos dados. Custou $(( M_COM - M_SEM )) bytes extras ($(razao "$(( M_COM - M_SEM ))" "$M_SEM")x os dados).
                                Vai para o dump.rdb junto e volta no reinício.
  Atualiza junto com o dado?    Só quando a aplicação faz isso: HSET comum -> $OK_SEM/300 achadas;
                                script Lua atômico (dado + índice) -> $OK_COM/300 achadas.
                                Alterar e apagar pelo script atualizam o índice; um TTL não.
  O que se ganha pela RAM?      A busca pelo índice é ~$(razao "${U_SCAN:-0}" "${U_IDX:-0}") vezes mais rápida que varrer as chaves.
FIM

cli SHUTDOWN NOSAVE > /dev/null 2>&1
wait "$SPID" 2>/dev/null
titulo "FIM — arquivos da demonstração em $DIR"
