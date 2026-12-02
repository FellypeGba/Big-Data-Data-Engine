# Redis — Data Engine (Big Data)

Documento que relata com detalhes cada objetivo das saídas das demonstrações feitas pelos scripts.  
Cada documento de saida fica na pasta **saida** do repositório.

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
| Seção | Comandos/arquivos | O que evidencia |
|---|---|---|
| 0 | `INFO server`, `CONFIG GET io-threads`, `appendonly no`, `save ""` | A demonstração usa uma instância própria do Redis, com um único atendente e snapshots feitos sob demanda |
| 1 | `HSET`, `HGET`, `HGETALL` | Clientes diferentes veem imediatamente o mesmo valor na memória; uma nova escrita substitui o valor anterior |
| 2 | `BGSAVE`, `INFO persistence`, `snapshot-1.rdb`, `snapshot-2.rdb` | A memória mantém apenas o valor atual, enquanto cada snapshot em disco preserva o estado registrado naquele momento |
| 3 | `GET`, `SET` | Dois escritores que leem, calculam e escrevem separadamente podem sobrescrever um ao outro; o resultado fica 11 em vez de 12 |
| 4 | `INCR` em paralelo | Um comando atômico combina leitura e escrita, evitando a atualização perdida; duas sequências de 5000 incrementos resultam em 10000 |
| 5 | `MULTI`, `HSET`, `EXEC` | Os comandos da transação ficam na fila até `EXEC`; os outros clientes veem os valores antigos até a execução conjunta |
| 6 | `WATCH`, `MULTI`, `SET`, `EXEC` | `WATCH` detecta que a chave mudou e cancela a transação concorrente; após reler o valor, o cliente tenta novamente sem perder a atualização |

## Tarefa 4
| Seção | Comandos/arquivos | O que evidencia |
|---|---|---|
| 0 | `CONFIG GET`, `appendonly yes`, `auto-aof-rewrite-percentage 0` | A demonstração usa uma instância própria do Redis com AOF ligado e reescrita automática desativada para controlar os testes |
| 1 | `HSET`, `DBSIZE`, `MEMORY USAGE`, tamanho do AOF | Sobrescrever 10.000 vezes mantém a mesma chave e o mesmo uso de memória, mas acumula as versões antigas no log AOF |
| 2 | `BGREWRITEAOF`, `INFO persistence`, arquivos do AOF | A reescrita compacta o AOF, removendo versões antigas do log sem alterar o dado atual |
| 3 | `TTL`, `INFO stats`, `INFO keyspace` | O ciclo ativo de expiração remove chaves vencidas mesmo sem acessos de clientes |
| 4 | `CONFIG SET maxmemory`, `CONFIG SET maxmemory-policy allkeys-lru`, `evicted_keys` | Ao atingir o limite de memória, a política LRU descarta chaves para liberar espaço |
| 5 | resumo de `VACUUM`, `BGREWRITEAOF`, TTL e eviction | Compara os mecanismos: Redis não faz VACUUM de versões na memória; reescreve o AOF, expira chaves e aplica eviction conforme a política |

## Tarefa 5
| Seção | Comandos/arquivos | O que evidencia |
|---|---|---|
| 0 | `CONFIG GET`, `appendonly yes`, `save ""`, `auto-aof-rewrite-percentage 0` | A demonstração usa uma instância própria do Redis com AOF ligado, RDB automático desligado e reescrita automática desativada |
| 1 | `HSET`, tamanho do AOF, `BGSAVE`, `dump.rdb` | Mede amplificação de escrita: o AOF acrescenta os comandos ao log, enquanto cada snapshot RDB grava o banco inteiro |
| 2 | `MEMORY USAGE`, `used_memory`, `BGSAVE`, `BGREWRITEAOF`, `OBJECT ENCODING` | Compara RAM, RDB e AOF com o tamanho lógico dos dados, antes e depois da compactação do AOF |
| 3 | `CONFIG SET hash-max-listpack-entries`, `OBJECT ENCODING` | Compara `listpack` e `hashtable`: o primeiro economiza espaço, enquanto o segundo usa mais RAM para acesso mais rápido |
| 4 | `HGET`, `keyspace_hits`, `/proc/PID/io` | Mede as leituras de disco por consulta; como os dados estão na RAM, a demonstração espera zero bytes lidos do disco |
| 5 | métricas de leitura, escrita e espaço | Posiciona o Redis no triângulo RUM: próximo ao lado R-U e distante do vértice M, pois otimiza leitura e atualização com custo de espaço |

## Tarefa 6
| Seção | Comandos/arquivos | O que evidencia |
|---|---|---|
| 0 | `INFO server`, `appendonly no`, `save ""` | Sobe uma instância própria do Redis para demonstrar busca textual com índice invertido em estruturas nativas, sem módulos |
| 1 | `HSET`, `DBSIZE`, `HGETALL` | Cria os hashes sem índice; o Redis não busca palavras dentro dos valores e a consulta por termo não encontra resultados |
| 2 | `SCAN`, `EVAL`, `SET`, `ZSET`, `MEMORY USAGE` | Constrói o índice invertido: `idx:t:*` relaciona termos a documentos, `idx:doc:*` guarda os termos por documento e `idx:temp` indexa temperaturas; mede o custo em RAM |
| 3 | `SINTERCARD`, `SINTER`, `ZRANGESTORE`, `ZRANGEBYSCORE` | Demonstra buscas por termos e interseção de tags; a combinação da faixa numérica com `SINTER` falha com `WRONGTYPE`, pois a faixa é um `ZSET` e `SINTER` requer `SET`s |
| 4 | `HSET`, `EVAL`, scripts Lua de gravação/remoção, `EXPIRE` | Mostra que `HSET` sozinho não atualiza o índice, enquanto o script Lua grava dado e índice atomicamente; alteração e remoção atualizam o índice, mas TTL pode deixar referências obsoletas |
| 5 | `SINTERCARD`, `EVAL`, `INFO commandstats` | Compara busca pelo índice com varredura das chaves: no exemplo, 149,05 µs contra 34.734,30 µs (~233 vezes), ao custo de 11.852.680 bytes extras de RAM |
| 6 | `SHUTDOWN SAVE`, `dump.rdb` | O índice, armazenado como chaves comuns do Redis, persiste no RDB e volta disponível após reiniciar o servidor |
| 7 | resumo das medições | Reúne onde o índice mora, como é atualizado e o compromisso entre desempenho de busca e uso de memória |
