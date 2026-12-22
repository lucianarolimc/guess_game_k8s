# Guess Game — Infraestrutura com Docker Compose

Orquestração do [jogo de adivinhação](https://github.com/fams/guess_game) com
Docker Compose: backend Flask (2 instâncias), banco Postgres com volume persistente e
NGINX como proxy reverso, balanceador de carga e servidor do frontend React.
O código-fonte das aplicações **não foi alterado**.

## URL de acesso

Após `docker compose up -d --build`, acesse: **http://localhost**

(se `HTTP_PORT` for alterado no `.env`, use `http://localhost:<HTTP_PORT>`)

<table>
  <tr>
    <td align="center"><img src="img/jogo-inicio.png" width="380" alt="Tela inicial do jogo"></td>
    <td align="center"><img src="img/jogo-acerto.png" width="380" alt="Palpite correto"></td>
  </tr>
  <tr>
    <td align="center"><sub>Tela inicial em <code>http://localhost</code></sub></td>
    <td align="center"><sub>Palpite correto: frontend → NGINX → backend → Postgres</sub></td>
  </tr>
</table>

## Arquitetura

```mermaid
flowchart LR
    user["Navegador<br/>localhost"]

    subgraph web["rede web"]
        nginx["frontend<br/>NGINX :80"]
        b1["backend1<br/>Flask :5000"]
        b2["backend2<br/>Flask :5000"]
    end

    subgraph data["rede data"]
        db[("db<br/>Postgres")]
    end

    vol[("volume<br/>pgdata")]

    user -->|porta 80| nginx
    nginx -->|/api| b1
    nginx -->|/api| b2
    b1 --> db
    b2 --> db
    db -.-> vol

    classDef browser fill:#ede9fe,stroke:#7c3aed,color:#1e1b4b
    classDef proxy fill:#dbeafe,stroke:#2563eb,color:#0f172a
    classDef api fill:#ffedd5,stroke:#ea580c,color:#0f172a
    classDef database fill:#dcfce7,stroke:#16a34a,color:#0f172a
    classDef volume fill:#ccfbf1,stroke:#0d9488,color:#0f172a
    class user browser
    class nginx proxy
    class b1,b2 api
    class db database
    class vol volume
    style web fill:#eff6ff,stroke:#2563eb,stroke-dasharray: 5 5
    style data fill:#f0fdf4,stroke:#16a34a,stroke-dasharray: 5 5
```

- O **NGINX** (container `frontend`) é a única porta de entrada: entrega os arquivos do
  React em `/` e repassa `/api/*` aos backends, alternando entre eles (round-robin).
- Os **backends** participam das duas redes: recebem pedidos do NGINX pela rede `web` e
  acessam o banco pela rede `data`. O NGINX não alcança o banco.
- O **Postgres** grava os dados no volume `pgdata`, que sobrevive à remoção dos containers.

| Serviço  | Imagem                               | Função                               |
|----------|--------------------------------------|--------------------------------------|
| db       | `postgres:${POSTGRES_VERSION}`       | Banco de dados (volume `pgdata`)     |
| backend1 | `guess-backend:${BACKEND_VERSION}`   | API Flask (instância 1)              |
| backend2 | `guess-backend:${BACKEND_VERSION}`   | API Flask (instância 2)              |
| frontend | `guess-frontend:${FRONTEND_VERSION}` | NGINX: frontend + proxy + balanceador |

## Arquivos adicionados

| Arquivo               | Descrição                                                   |
|-----------------------|-------------------------------------------------------------|
| `docker-compose.yml`  | Serviços, redes, volume, healthchecks e política de reinício |
| `.env`                | Versões das imagens, credenciais e porta                    |
| `Dockerfile.backend`  | Imagem Python 3.12 com a aplicação Flask                    |
| `Dockerfile.frontend` | Build multi-stage: Node 18 compila o React → NGINX serve    |
| `nginx/nginx.conf`    | Proxy reverso `/api/` e upstream com balanceamento          |
| `.dockerignore`       | Exclui arquivos desnecessários do contexto de build         |

## Pré-requisitos

Para rodar o projeto só é preciso ter instalado:

| Ferramenta     | Versão testada | Versão mínima | Observação                            |
|----------------|----------------|---------------|---------------------------------------|
| Docker Engine  | 28.1.1         | 24.0          | ou Docker Desktop 4.x (Windows/macOS) |
| Docker Compose | 2.35.1         | 2.20 (v2)     | comando `docker compose` (com espaço) |
| Git            | 2.25.1         | 2.x           | para clonar o repositório             |

Também é preciso ter a porta 80 livre (ou alterar `HTTP_PORT` no `.env`).

Python, Node e Postgres **não** precisam estar instalados: rodam dentro dos containers,
nas versões abaixo.

| Componente      | Imagem base            | Versão                         |
|-----------------|------------------------|--------------------------------|
| Backend (Flask) | `python:3.12-slim`     | Python 3.12, Flask 3.0.3       |
| Build do React  | `node:18-alpine`       | Node 18, React 18              |
| Proxy / frontend| `nginx:1.28-alpine`    | NGINX 1.28 (exige ≥ 1.27.3)    |
| Banco de dados  | `postgres:16-alpine`   | PostgreSQL 16                  |

## Instalação e execução

```bash
git clone https://github.com/lucianarolimc/guess_game.git
cd guess_game
docker compose up -d --build
docker compose ps        # aguarde todos "healthy" / "running"
```

Acesse **http://localhost**.

**Resultado obtido** (`docker compose ps`):

```diff
+ NAME                    IMAGE                  SERVICE    STATUS
+ guess-game-backend1-1   guess-backend:1.0.0    backend1   Up 2 minutes (healthy)
+ guess-game-backend2-1   guess-backend:1.0.0    backend2   Up 2 minutes (healthy)
+ guess-game-db-1         postgres:16-alpine     db         Up 2 minutes (healthy)
+ guess-game-frontend-1   guess-frontend:1.0.0   frontend   Up 2 minutes   0.0.0.0:80->80/tcp
```

- Parar mantendo os dados: `docker compose down`
- Parar e apagar os dados: `docker compose down -v`

## Decisões de design

### Serviços

- **Backend com 2 instâncias explícitas** (`backend1`, `backend2`), definidas a partir de um
  único bloco YAML (`x-backend`) para evitar duplicação. Nomes explícitos deixam o
  balanceamento visível no `nginx.conf` e facilitam testes de falha por instância.
  *Alternativa considerada:* um único serviço com `deploy.replicas`. Foi descartada porque
  o balanceamento ficaria implícito (DNS do Docker) e menos demonstrável.
- **NGINX + frontend no mesmo container**: o React é compilado (build multi-stage) e os
  arquivos estáticos são servidos pelo mesmo NGINX que faz o proxy reverso.
- **URL da API relativa (`/api`)**: `REACT_APP_BACKEND_URL` é definida no build como `/api`.
  O navegador chama o próprio NGINX, que encaminha ao backend removendo o prefixo. Não há
  CORS nem endereço fixo no frontend, e o código-fonte não é alterado.

### Balanceamento de carga

- Bloco `upstream` com **round-robin** (padrão do NGINX). O backend é *stateless* (todo o
  estado está no Postgres), então qualquer instância atende qualquer requisição.
- `max_fails=3 fail_timeout=10s` + `proxy_next_upstream`: uma instância com falha é retirada
  temporariamente e a requisição é reenviada à outra.
- `resolver 127.0.0.11` + parâmetro `resolve` (NGINX ≥ 1.27.3): o NGINX reconsulta o DNS do
  Docker e acompanha backends recriados com outro IP.
- O cabeçalho `X-Upstream` nas respostas de `/api/` mostra qual instância atendeu.

### Redes

- `web`: frontend ↔ backends.
- `data`: backends ↔ banco.
- O NGINX não alcança o banco e o Postgres não publica porta no host.

### Volumes

- Volume nomeado `pgdata` em `/var/lib/postgresql/data`: os dados sobrevivem à remoção e à
  atualização dos containers.

### Resiliência

- `restart: unless-stopped` em todos os serviços: reinício automático em caso de falha e
  após reinício do Docker/host; respeita paradas manuais.
- Healthchecks: `pg_isready` no banco e rota `/health` nos backends.
- Ordem de inicialização com `depends_on: condition: service_healthy`:
  `db → backend1 → backend2 → frontend`. O backend2 aguarda o backend1 porque, se subirem
  juntos no primeiro start, ambos executam `CREATE TABLE IF NOT EXISTS` ao mesmo tempo e um
  deles falha com `UniqueViolation`.

### Configuração

- Variáveis no `.env` com valores padrão no compose (`${VAR:-padrão}`): o projeto sobe mesmo
  sem `.env`. O `.env` está versionado por ser um ambiente acadêmico; em produção as
  credenciais ficariam fora do repositório (secrets).

## Testes

Os blocos **Resultado obtido** (em verde) mostram a saída real de cada teste.

### Balanceamento

```bash
for i in 1 2 3 4; do
  curl -s -o /dev/null -D - -X POST http://localhost/api/create \
       -H "Content-Type: application/json" -d '{"password":"teste"}' | grep -i x-upstream
done
```

**Resultado obtido:** as requisições alternam entre as duas instâncias.

```diff
+ X-Upstream: 172.22.0.2:5000      ← backend1
+ X-Upstream: 172.22.0.3:5000      ← backend2
+ X-Upstream: 172.22.0.2:5000
+ X-Upstream: 172.22.0.3:5000
```

### Failover

`docker compose stop backend1` e repetir o teste acima. Depois, `docker compose start backend1`.

**Resultado obtido:** nenhuma requisição falha. Quando o NGINX tenta o backend1 (parado),
reenvia a requisição ao backend2 na mesma chamada (dois endereços na mesma linha).

```diff
+ X-Upstream: 172.22.0.2:5000, 172.22.0.3:5000
+ X-Upstream: 172.22.0.3:5000
+ X-Upstream: 172.22.0.2:5000, 172.22.0.3:5000
+ X-Upstream: 172.22.0.3:5000
```

### Reinício automático

```bash
docker inspect -f '{{.RestartCount}}' guess-game-backend1-1   # antes
docker compose exec backend1 sh -c "kill -INT 1"              # simula a queda
docker compose ps
docker inspect -f '{{.RestartCount}}' guess-game-backend1-1   # depois
```

**Resultado obtido:** o Docker religou o container sozinho.

```diff
+ RestartCount antes: 0
+ guess-game-backend1-1   backend1   Up 5 seconds (healthy)
+ RestartCount depois: 1
```

### Persistência

Crie um jogo, rode `docker compose down` e `docker compose up -d`: o mesmo ID de jogo
continua válido, porque os dados estão no volume `pgdata`.

## Atualização dos componentes

Todas as versões ficam no `.env`. Para atualizar, troque a versão e recrie **apenas** o
serviço correspondente; os demais continuam rodando.

| Componente | Alteração no `.env`            | Comando                                   |
|------------|--------------------------------|-------------------------------------------|
| Backend    | `BACKEND_VERSION=1.1.0`        | ver *rolling update* abaixo               |
| Frontend   | `FRONTEND_VERSION=1.1.0`       | `docker compose up -d --build frontend`   |
| Banco      | `POSTGRES_VERSION=16.6-alpine` | `docker compose pull db` + `up -d db` *   |

\* Depois de recriar o banco, rode `docker compose restart backend1 backend2`
(ver [Limitação conhecida](#limitação-conhecida)).

Backend, uma instância por vez:

```bash
docker compose up -d --build --no-deps backend1
docker compose up -d --no-deps backend2
```

- **Backend sem indisponibilidade (rolling update):** enquanto uma instância é recriada, a
  outra atende sozinha.

**Resultado obtido** (`docker compose ps` após trocar as versões no `.env`): cada serviço foi
recriado com a nova tag.

```diff
- guess-backend:1.0.0     guess-frontend:1.0.0     postgres:16-alpine
+ NAME                    IMAGE                  SERVICE    STATUS
+ guess-game-backend1-1   guess-backend:1.0.1    backend1   Up (healthy)
+ guess-game-backend2-1   guess-backend:1.0.1    backend2   Up (healthy)
+ guess-game-db-1         postgres:16.16-alpine  db         Up (healthy)
+ guess-game-frontend-1   guess-frontend:1.0.1   frontend   Up
```

- **Rollback:** volte a versão anterior no `.env` e rode `docker compose up -d`.
- **Postgres, versão maior** (ex.: 16 → 17): o formato dos dados muda. Faça
  `docker compose exec db pg_dumpall -U guess > backup.sql` antes, suba a nova versão com um
  volume novo e restaure o backup.
- **Com registro de imagens** (Docker Hub/GHCR): com as imagens publicadas por tag, a
  atualização é `docker compose pull && docker compose up -d`.

## Limitação conhecida

O backend abre uma única conexão com o Postgres ao iniciar (comportamento do código original,
que não foi alterado). Se **apenas o banco** for reiniciado, os backends perdem a conexão;
reinicie-os com `docker compose restart backend1 backend2`.