# Projeto de Análise de Data Engine para Redis  

Este projeto serve como atividade prática da disciplina de Big Data e tem como função apresentar uma análise da tecnologia **Redis** como uma Data Engine, mostrando com saídas reais o funcionamento dele em diversos as aspectos.

## Demonstrações Disponíveis:
### 1. Estrutura física  	
### 2. Escrita e durabilidade  
### 3. Concorrência e versões  
### 4. Limpeza  
### 5. Posição RUM  
### 6. Uma extensão  

## Entregáveis  
Este projeto contempla três entregáveis:  
- Código Reprodutível através de Docker, presente na pasta **`/scripts`**;  
- Saídas reais da execução na pasta **`/saida`**, que são escritas pelo código;
- Relatório do processo de produção do código e resultados, na pasta **`/docs`**;

## Estrutura

```
.
├── docker-compose.yml
├── scripts/
│   ├── executar_tarefas.sh # executor sequencial das tarefas disponíveis
│   ├── tarefa1.sh      # demonstração D1: estrutura física
│   ├── tarefa2.sh      # demonstração D2: escrita e durabilidade
│   ├── tarefa3.sh      # demonstração D3: concorrência e versões
│   ├── tarefa4.sh      # demonstração D4: limpeza
│   ├── tarefa5.sh      # demonstração D5: posição RUM
│   └── tarefa6.sh      # demonstração D6: extensão
├── dados/              # criada pelo Docker: dump.rdb e appendonlydir/ (arquivos do Redis)
└── saida/              # criada pelo Docker: arquivos com a saída dos scripts
```

## Como Rodar

```bash
docker compose run --rm tarefas
```

Na primeira vez o Docker baixa a imagem. Depois ele sobe o servidor Redis, espera ficar saudável e executa em sequência os scripts `tarefa1.sh` a `tarefa6.sh` que estiverem presentes. A saída de cada script fica em `saida/tarefaN.txt`. Tarefas sem script são indicadas como pendentes e ignoradas; assim, novas tarefas podem ser adicionadas sem alterar o executor.

Para executar somente uma tarefa, informe seu número com `TAREFA`. Por exemplo, a tarefa 2 sobe seu próprio Redis, então não precisa iniciar o serviço `redis`:

```bash
docker compose run --rm -e TAREFA=2 --no-deps tarefas
```

A tarefa 1 usa o serviço `redis`; para executá-la sozinha, mantenha as dependências habilitadas:

```bash
docker compose run --rm -e TAREFA=1 tarefas
```

Sem `TAREFA`, o executor continua rodando todas as tarefas em sequência.

## Outros comandos úteis

```bash
docker compose exec redis redis-cli          #explorar o banco à mão
docker compose logs redis                    # logs do servidor (mostra os saves em disco)
docker compose down                          # desligar tudo
```

## Explorando Cada Seção
Na pasta **docs** existe um documento de **[instrucoes](docs/instrucoes_secao.md)** de instruções detalhadas para entedimento das seções de cada uma das demonstrações do projeto.  
