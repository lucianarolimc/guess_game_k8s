# Guess Game no Kubernetes (k3d + Helm)

Implantação do [jogo de adivinhação](https://github.com/fams/guess_game) em Kubernetes com um
Helm Chart: frontend React servido pelo NGINX, backend Flask com autoscale (HPA) e banco
Postgres com volume persistente. O código-fonte das aplicações **não foi alterado** e as
imagens estão prontas no Docker Hub: **não é preciso construir nada**.

A versão anterior, com Docker Compose, está em
[docs/README-docker-compose.md](docs/README-docker-compose.md).

## Pré-requisitos

| Ferramenta | Versão              | Conferir com               |
|------------|---------------------|----------------------------|
| Docker     | 20.10 ou mais nova  | `docker version`           |
| k3d        | 5.x                 | `k3d version`              |
| kubectl    | 1.23 ou mais nova   | `kubectl version --client` |
| Helm       | 3.x                 | `helm version`             |

A porta **8080** precisa estar livre. Se o Helm não estiver instalado:

```bash
curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash
```

## Instalação

```bash
# 1. Baixar o projeto
git clone https://github.com/lucianarolimc/guess_game_k8s.git
cd guess_game_k8s

# 2. Criar o cluster (a porta 8080 da máquina aponta para o NodePort 30080)
k3d cluster create guess-game --agents 1 -p "8080:30080@loadbalancer"

# 3. Instalar o jogo
helm install guess-game ./k8s/guess-game \
  --namespace guess-game --create-namespace --wait --timeout 10m

# 4. Conferir: todos os pods devem estar Running
kubectl get pods,svc,hpa,pvc -n guess-game
```

Acesse **http://localhost:8080**.

O HPA mostra `<unknown>` no primeiro minuto, até o metrics-server coletar as primeiras medidas.

### Acesso por port-forward (alternativa)

Para usar um cluster que já existe, criado sem o mapeamento de porta, faça os passos 1 e 3 e rode:

```bash
kubectl port-forward -n guess-game svc/guess-game-frontend 8080:80
```

### Como jogar

1. Em **Maker**, digite uma palavra secreta e clique em *Create Game*. Copie o *Game ID*.
2. Em **Breaker**, informe o *Game ID* e um palpite e clique em *Submit Guess*.

## Arquitetura

```mermaid
flowchart LR
    user["Navegador<br/>localhost:8080"]
    subgraph cluster["Cluster k3d - namespace guess-game"]
        fsvc["Service frontend<br/>NodePort 30080"]
        f["Pods NGINX + React<br/>2 réplicas"]
        bsvc["Service backend<br/>ClusterIP 5000"]
        b["Pods Flask<br/>2 a 6 réplicas"]
        hpa["HPA<br/>CPU 50%"]
        psvc["Service postgres<br/>headless 5432"]
        p[("Pod Postgres<br/>StatefulSet")]
        pvc[("PVC pgdata<br/>1Gi")]
    end
    user --> fsvc --> f
    f -->|/api| bsvc --> b
    hpa -.->|ajusta réplicas| b
    b --> psvc --> p --> pvc
```

O NGINX é a única porta de entrada. Ele entrega as páginas do React em `/` e repassa `/api/*`
ao Service do backend, que distribui as conexões entre os pods Flask.

## Componentes instalados

Todos os objetos ficam no namespace `guess-game`.

| Componente | Objeto                  | Nome                             | Função                                                    |
|------------|-------------------------|----------------------------------|-----------------------------------------------------------|
| Frontend   | Deployment              | `guess-game-frontend`            | 2 pods NGINX com o React compilado                        |
| Frontend   | Service (NodePort)      | `guess-game-frontend`            | Entrada do sistema, porta 30080                           |
| Frontend   | ConfigMap               | `guess-game-nginx`               | `nginx.conf` com o proxy reverso para o backend           |
| Backend    | Deployment              | `guess-game-backend`             | Pods da API Flask                                         |
| Backend    | Service (ClusterIP)     | `guess-game-backend`             | Endereço interno fixo e balanceamento entre os pods       |
| Backend    | HorizontalPodAutoscaler | `guess-game-backend`             | De 2 a 6 pods, com alvo de 50% de CPU                     |
| Banco      | StatefulSet             | `guess-game-postgres`            | 1 pod Postgres 16                                         |
| Banco      | Service (headless)      | `guess-game-postgres`            | Nome DNS do banco dentro do cluster                       |
| Banco      | PersistentVolumeClaim   | `pgdata-guess-game-postgres-0`   | Volume de 1Gi com os dados do jogo                        |
| Banco      | Secret                  | `guess-game-postgres`            | Nome do banco, usuário e senha                            |

O k3d já traz o metrics-server (fornece o uso de CPU ao HPA) e o local-path-provisioner (cria o
volume do banco).

### Imagens

| Componente | Imagem                                                  |
|------------|---------------------------------------------------------|
| Backend    | `rolimluc/guess-backend:1.0.0`             |
| Frontend   | `rolimluc/guess-frontend:1.0.0`            |
| Banco      | `postgres:16-alpine` (imagem oficial)                   |

### Estrutura do chart

```
k8s/guess-game/
├── Chart.yaml                     # nome e versão do chart
├── values.yaml                    # imagens, réplicas, recursos, HPA e banco
└── templates/
    ├── _helpers.tpl               # labels compartilhadas
    ├── frontend-*.yaml            # Deployment, Service e ConfigMap
    ├── backend-*.yaml             # Deployment, Service e HPA
    └── postgres-*.yaml            # StatefulSet, Service e Secret
```

## Decisões de design

- **NodePort no frontend:** atende ao acesso direto pela porta do frontend, sem ingress-controller.
- **`nginx.conf` em ConfigMap:** a configuração dentro da imagem foi feita para o Docker Compose
  (DNS do Docker e nomes `backend1`/`backend2`). O ConfigMap a substitui sem mudar a imagem.
- **Balanceamento pelo Service:** o NGINX conhece um único nome, `guess-game-backend`. Pods criados
  ou removidos pelo HPA entram e saem do balanceamento sem mudar o NGINX.
- **StatefulSet para o banco:** o pod mantém o nome e volta sempre com o mesmo volume.
- **`requests.cpu` no backend:** o HPA calcula a porcentagem de uso sobre esse valor (100m).
- **initContainer `prepara-banco`:** espera o Postgres e cria a tabela. Evita o erro do código
  original quando duas instâncias criam a tabela ao mesmo tempo.
- **livenessProbe que passa pelo banco:** o backend abre uma única conexão ao iniciar e não
  reconecta. A sonda faz um palpite em um jogo de teste (`healthcheck`). Se o banco reiniciar, ela
  falha e o Kubernetes reinicia o backend, em cerca de 1 minuto.
- **Senha no `values.yaml`:** escolha para ambiente acadêmico. Em produção, a senha ficaria fora do
  repositório.

## Testes

### Autoscale (HPA)

```bash
# Terminal 1: acompanhar
kubectl get hpa -n guess-game -w

# Terminal 2: gerar carga
kubectl run carga -n guess-game --image=busybox:1.36 --restart=Never -- \
  sh -c 'for i in 1 2 3 4; do (while true; do wget -q -O /dev/null http://guess-game-frontend/api/health; done) & done; wait'

# Depois de ver as réplicas subirem, parar a carga
kubectl delete pod carga -n guess-game --now
```

As réplicas sobem de 2 até no máximo 6 e voltam a 2 alguns minutos depois do fim da carga.

### Balanceamento

```bash
for i in $(seq 10); do
  curl -s -o /dev/null -X POST http://localhost:8080/api/create \
       -H "Content-Type: application/json" -d '{"password":"teste"}'
done
kubectl logs -n guess-game -l app.kubernetes.io/component=backend --prefix --tail=30 | grep create
```

As linhas `POST /create` aparecem em pods diferentes.

### Persistência

Crie um jogo e guarde o ID. Depois apague o pod do banco:

```bash
kubectl delete pod guess-game-postgres-0 -n guess-game
kubectl get pods -n guess-game -w
```

O StatefulSet recria o pod com o mesmo volume. Aguarde a coluna `RESTARTS` dos backends aumentar
(cerca de 1 minuto) e faça um palpite com o mesmo ID: o jogo continua lá.

### Recuperação de falhas

```bash
kubectl delete pod -n guess-game -l app.kubernetes.io/component=backend
kubectl get pods -n guess-game
```

O Deployment cria novos pods automaticamente.

## Atualização dos componentes

Troque a `tag` do componente em `k8s/guess-game/values.yaml` e rode:

```bash
helm upgrade guess-game ./k8s/guess-game -n guess-game --wait
```

Só os pods com mudança são recriados. No backend e no frontend a troca é gradual, sem
indisponibilidade. Para voltar à versão anterior: `helm rollback guess-game -n guess-game`.

Trocar a versão **maior** do Postgres (16 para 17) exige backup e restauração, porque o formato dos
dados muda.

## Remoção

```bash
helm uninstall guess-game -n guess-game   # remove o jogo e mantém o volume do banco
k3d cluster delete guess-game             # remove o cluster e os dados
```
