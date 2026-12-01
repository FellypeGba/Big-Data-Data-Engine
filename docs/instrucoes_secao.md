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
A fazer

## Tarefa 3
A fazer

## Tarefa 4
A Fazer

## Tarefa 5
A Fazer

## Tarefa 6
A Fazer
