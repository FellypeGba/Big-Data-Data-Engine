# Redis — Data Engine (Big Data)

Documento que relata com detalhes cada objetivo das saídas das demonstrações feitas pelos scripts.  
Cada documento de saida na pasta **saida** do repositório.

# O que cada seção mostra

## Tarefa 1
| Seção | Comandos | O que evidencia |
|---|---|---|
| 2 | `HSET`, `TYPE`, `OBJECT ENCODING`, `MEMORY USAGE` | A leitura vira um *hash* guardado em **listpack** (bloco contínuo e compacto de memória) |
| 3 | `SET` + `OBJECT ENCODING` | Strings podem ser `int`, `embstr` ou `raw`; `27.9` não é inteiro, então é guardado como texto |
| 4 | `COPY`, `HSET` | Ao passar do limite (valor > 64 bytes), o hash vira **hashtable** e ocupa mais memória |
| 5 | `INFO memory`, `MEMORY STATS` | Visão geral da memória do servidor |
| 6 | `INFO persistence`, `BGSAVE`, `od` | O "quadro" salvo no disco: `dump.rdb`, com os bytes da leitura visíveis |
| 7 | arquivos do AOF | O log com cada comando de escrita, na ordem em que foi executado |
| `benchmark.sh` | `io-threads`, `redis-benchmark` | Benchmark de comandos, separado da demonstração D1 |

## Tarefa 2
| Seção | Comandos/arquivos | O que evidencia |
|---|---|---|
| 0 | `INFO server`, `CONFIG GET`, `appendonly yes`, `appendfsync everysec`, `save ""` | A demonstração usa uma instância própria do Redis com o AOF ligado e o RDB desligado |
| 1 | `INFO persistence`, `cat` do manifesto, `ls -l` | O AOF (`appendonly.aof.1.incr.aof`) é o log que protege as escritas; o manifesto relaciona os arquivos base e incremental |
| 2 | `HSET`, `DBSIZE`, `INFO persistence`, `tail` | O log incremental cresce a cada lote de escritas e registra os comandos no formato RESP |
| 3 | `DBSIZE`, `HGETALL`, `INFO persistence` | O estado do banco antes da queda e a confirmação de que o AOF está sendo gravado sem erro |
| 4 | `kill -9`, `ps`, `redis-check-aof`, `ls -l` | A queda abrupta interrompe o processo sem desligamento limpo, mas mantém o AOF no disco e permite verificar sua integridade |
| 5 | novo `redis-server`, `INFO server`, `grep`, `DBSIZE`, `HGETALL` | O novo processo reexecuta o AOF, recupera as chaves e confirma que nenhuma escrita registrada foi perdida |

## Tarefa 3
A fazer

## Tarefa 4
A Fazer

## Tarefa 5
A Fazer

## Tarefa 6
A Fazer
