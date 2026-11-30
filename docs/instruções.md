# Redis — Data Engine (Big Data)

Só é preciso ter o **Docker** (Docker Desktop no Windows/macOS). O Redis vem da imagem oficial `redis:7.4-alpine`; nada é instalado na sua máquina.

## Estrutura

```
.
├── docker-compose.yml
├── scripts/
│   ├── tarefa1.sh      # demonstração D1: estrutura física
│   └── benchmark.sh    # benchmark separado da tarefa D1
├── dados/              # criada pelo Docker: dump.rdb e appendonlydir/ (arquivos reais do Redis)
└── saida/              # criada pelo Docker: arquivos com a saída dos scripts
```

## Rodar (um comando)

```bash
docker compose run --rm tarefa1
```

Na primeira vez o Docker baixa a imagem. Depois ele sobe o servidor Redis, espera ficar saudável, executa todos os comandos e imprime a saída na tela (e em `saida/tarefa1.txt`). Pode rodar de novo quantas vezes quiser: o script limpa o banco e reescreve o AOF no início.

O `tarefa1.sh` executa somente a demonstração de estrutura física D1. O benchmark, que não faz parte dessa tarefa, foi separado:

```bash
docker compose run --rm benchmark
```

Essa execução salva a saída em `saida/benchmark.txt`.

## Outros comandos úteis

```bash
docker compose exec redis redis-cli          # explorar o banco à mão
docker compose logs redis                    # logs do servidor (mostra os saves em disco)
docker compose down                          # desligar tudo
```

## O que cada seção mostra (para o relatório)

| Seção | Comandos | O que evidencia |
|---|---|---|
| 2 | `HSET`, `TYPE`, `OBJECT ENCODING`, `MEMORY USAGE` | A leitura vira um *hash* guardado em **listpack** (bloco contínuo e compacto de memória) |
| 3 | `SET` + `OBJECT ENCODING` | Strings podem ser `int`, `embstr` ou `raw`; `27.9` não é inteiro, então é guardado como texto |
| 4 | `COPY`, `HSET` | Ao passar do limite (valor > 64 bytes), o hash vira **hashtable** e ocupa mais memória |
| 5 | `INFO memory`, `MEMORY STATS` | Visão geral da memória do servidor |
| 6 | `INFO persistence`, `BGSAVE`, `od` | O "quadro" salvo no disco: `dump.rdb`, com os bytes da leitura visíveis |
| 7 | arquivos do AOF | O log com cada comando de escrita, na ordem em que foi executado |
| `benchmark.sh` | `io-threads`, `redis-benchmark` | Benchmark de comandos, separado da demonstração D1 |
