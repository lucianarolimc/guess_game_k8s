# Guess Game no Kubernetes (k3d + Helm)

Este projeto implanta o [jogo de adivinhação](https://github.com/fams/guess_game) em Kubernetes com
um Helm Chart. O frontend React é servido pelo NGINX, o backend Flask tem autoscale (HPA) e o banco
Postgres guarda os dados em um volume persistente. O código-fonte das aplicações **não foi
alterado**. As imagens estão prontas no Docker Hub, então **não é preciso construir nada**.

A versão anterior, com Docker Compose, está em
[docs/README-docker-compose.md](docs/README-docker-compose.md).

## Onde executar cada etapa

| Onde                         | O que fazer                                                              |
|------------------------------|--------------------------------------------------------------------------|
| **Máquina virtual do curso** | Todos os comandos deste README (`git`, `k3d`, `helm`, `kubectl`, `curl`) |
| **Computador hospedeiro**    | Abrir o jogo no navegador, em http://localhost:8080                      |

Sem máquina virtual, tudo é feito no mesmo computador.

## Pré-requisitos

Estas ferramentas precisam estar instaladas na máquina virtual:

| Ferramenta | Versão mínima | Versão testada        | Conferir com               |
|------------|---------------|-----------------------|----------------------------|
| Docker     | 20.10         | 29.4.0                | `docker version`           |
| k3d        | 5.x           | 5.8.3 (k3s v1.31.5)   | `k3d version`              |
| kubectl    | 1.23          | 1.34.5                | `kubectl version --client` |
| Helm       | 3.x           | 3.22.2                | `helm version`             |

Testado na máquina virtual do curso (Ubuntu 24.04), com 4 CPUs e 4 GB de RAM.

A porta **8080** precisa estar livre. Se o Helm não estiver instalado, use o comando
abaixo:

```bash
curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash
```

## Instalação

Execute no terminal da **máquina virtual**, um passo por vez.

**Passo 1.** Baixe o projeto por HTTPS:

```bash
git clone https://github.com/lucianarolimc/guess_game_k8s.git
```

Se houver uma chave cadastrada no GitHub, também dá para baixar por SSH:

```bash
git clone git@github.com:lucianarolimc/guess_game_k8s.git
```

**Passo 2.** Entre na pasta do projeto. Os próximos comandos precisam ser executados dentro dela:

```bash
cd guess_game_k8s
```

**Passo 3.** Crie o cluster. A porta 8080 da máquina virtual aponta para o NodePort 30080:

```bash
k3d cluster create guess-game --agents 1 -p "8080:30080@loadbalancer"
```

**Passo 4.** Instale o jogo. O comando pode levar alguns minutos e termina com `STATUS: deployed`:

```bash
helm install guess-game ./k8s/guess-game \
  --namespace guess-game --create-namespace --wait --timeout 10m
```

**Passo 5.** Confira se todos os pods estão `Running`:

```bash
kubectl get pods,svc,hpa,pvc -n guess-game
```

**Passo 6.** No navegador do **computador hospedeiro**, acesse **http://localhost:8080**.

> **Rodando em uma VM do VirtualBox com rede NAT?** Para abrir o jogo no navegador do computador
> hospedeiro, crie esta regra em *Configurações → Rede → Avançado → Redirecionamento de Portas*,
> com os campos de IP em branco:
>
> | Nome | Protocolo | Porta do hospedeiro | Porta do convidado |
> |------|-----------|---------------------|--------------------|
> | jogo | TCP       | 8080                | 8080               |
>
> **Sugestão opcional.** Com uma segunda regra, `ssh`, TCP, da porta 2222 do hospedeiro para a 22
> do convidado, dá para usar a VM pelo terminal do hospedeiro e copiar e colar os comandos. O jogo
> não depende dela. Para conectar, use:
>
> ```bash
> ssh -p 2222 USUARIO_DA_VM@localhost
> ```

O HPA mostra `<unknown>` no primeiro minuto, até o metrics-server coletar as primeiras medidas.

### Como jogar

Depois de acessar o site em **http://localhost:8080**, siga estes passos:

1. No menu **Maker**, digite uma palavra secreta e clique em *Create Game*. Copie o *Game ID*.
2. No menu **Breaker**, informe o *Game ID* e um palpite e clique em *Submit Guess*.
3. O jogo mostra quantas letras estão certas. Quando o palpite é igual à palavra secreta, aparece
   `Correct`.

![Palpite correto no navegador](docs/img/k8s-jogo-correto.png)

## Arquitetura

![Arquitetura com navegador, frontend, backend e banco no cluster k3d](docs/img/k8s-arquitetura.png)

### Como funciona o fluxo

1. O navegador acessa `localhost:8080`, e o k3d encaminha para o NodePort 30080 do frontend.
2. O Service do frontend entrega a requisição a um dos 2 pods NGINX, que responde com as páginas
   do React.
3. Ao criar um jogo ou enviar um palpite, o React chama `/api`. O NGINX repassa essa chamada ao
   Service do backend, que escolhe um dos pods Flask.
4. O Flask grava ou consulta o jogo no Postgres, que guarda os dados no volume persistente.
5. A resposta volta pelo mesmo caminho até o navegador.

Enquanto isso, o HPA acompanha o uso de CPU do backend e ajusta a quantidade de pods, de 2 a 6. O
Service passa a incluir os pods novos automaticamente.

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

As duas imagens próprias são públicas no Docker Hub.

![Imagens públicas no Docker Hub](docs/img/k8s-dockerhub.png)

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

- **Helm Chart.** Reuni todos os objetos em um chart para instalar o sistema com um único comando.
  Imagens, versões, réplicas e senha ficam no `values.yaml`, então atualizo um componente trocando
  apenas a `tag` dele.
- **Reaproveitamento das imagens do trabalho I.** Não alterei o código do jogo. Publiquei as imagens
  no meu Docker Hub e adaptei ao Kubernetes só o que era diferente, por configuração.
- **NodePort no frontend.** Escolhi NodePort porque o enunciado pede acesso direto à porta do
  frontend, sem ingress-controller. O backend e o banco só são acessíveis dentro do cluster.
- **NGINX configurado por ConfigMap.** A configuração que está na imagem usa o DNS do Docker e os
  nomes `backend1` e `backend2`, que não existem no Kubernetes. O ConfigMap substitui esse arquivo.
- **Balanceamento pelo Service.** No Docker Compose, o NGINX conhecia cada backend pelo nome. Aqui
  ele aponta para o Service, que distribui as conexões entre os pods. Assim, os pods criados pelo
  HPA recebem requisições sem mudar o NGINX.
- **HPA de 2 a 6 pods, com alvo de 50% de CPU.** O mínimo de 2 mantém o jogo no ar se um pod cair, e
  o máximo de 6 respeita os recursos da máquina virtual. A porcentagem é calculada sobre o
  `requests.cpu` de 100m.
- **StatefulSet com volume persistente para o Postgres.** O pod do banco volta sempre com o mesmo
  nome e o mesmo volume. Por isso os jogos continuam salvos quando ele é recriado.
- **initContainer no backend.** Espera o banco responder e cria a tabela antes de o Flask iniciar.
  Isso evita erro quando dois backends sobem ao mesmo tempo.
- **livenessProbe que consulta o banco.** O backend não refaz a conexão se o Postgres reiniciar, e a
  rota `/health` não percebe isso. A verificação faz um palpite em um jogo de teste chamado
  `healthcheck`. Se falhar 3 vezes seguidas, o Kubernetes reinicia o container.
- **Senha no `values.yaml`.** É uma senha de exemplo, para uso acadêmico. Em produção, ela ficaria
  fora do repositório.

## Testes e resultados

Todos os comandos desta seção são executados na **máquina virtual**.

### Instalação

Esta é a saída resumida de `kubectl get pods,svc,hpa,pvc -n guess-game`, cerca de 3 minutos após a
instalação:

```
NAME                                       READY   STATUS    RESTARTS
pod/guess-game-backend-94db66c78-dd9m5     1/1     Running   0
pod/guess-game-backend-94db66c78-kbwqd     1/1     Running   0
pod/guess-game-backend-94db66c78-rfmfd     1/1     Running   0
pod/guess-game-frontend-675f7fd589-6xw2m   1/1     Running   0
pod/guess-game-frontend-675f7fd589-jxv4f   1/1     Running   0
pod/guess-game-postgres-0                  1/1     Running   0

NAME                          TYPE        PORT(S)
service/guess-game-backend    ClusterIP   5000/TCP
service/guess-game-frontend   NodePort    80:30080/TCP
service/guess-game-postgres   ClusterIP   5432/TCP

NAME                 TARGETS        MINPODS   MAXPODS   REPLICAS
guess-game-backend   cpu: 28%/50%   2         6         3

NAME                           STATUS   CAPACITY   STORAGECLASS
pgdata-guess-game-postgres-0   Bound    1Gi        local-path
```

O HPA pode criar um terceiro pod logo após a instalação, por causa de picos curtos de CPU. Neste
teste, ele voltou a 2 réplicas sozinho.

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

**Resultado.** Com a carga, a CPU chegou a 357% e o HPA foi de 2 para 6 réplicas. Depois que a carga
parou, as réplicas desceram aos poucos até voltar a 2, em cerca de 7 minutos.

Abaixo estão trechos da saída de `kubectl get hpa -n guess-game -w`:

```
TARGETS         MINPODS   MAXPODS   REPLICAS   AGE
cpu: 40%/50%    2         6         2          22m   <- antes da carga
cpu: 129%/50%   2         6         2          22m   <- carga iniciada
cpu: 357%/50%   2         6         6          22m   <- subiu para 6
cpu: 193%/50%   2         6         6          23m
cpu: 54%/50%    2         6         6          24m   <- carga encerrada
cpu: 38%/50%    2         6         5          25m   <- começou a descer
cpu: 30%/50%    2         6         4          26m
cpu: 41%/50%    2         6         3          26m
cpu: 32%/50%    2         6         2          30m   <- voltou a 2
```

### Balanceamento

```bash
for i in $(seq 10); do
  curl -s -o /dev/null -X POST http://localhost:8080/api/create \
       -H "Content-Type: application/json" -d '{"password":"teste"}'
done
kubectl logs -n guess-game -l app.kubernetes.io/component=backend --prefix --tail=30 | grep create
```

**Resultado.** Dos 10 jogos criados, 6 foram atendidos por um pod e 4 pelo outro, como
mostra este trecho dos logs:

```
[pod/guess-game-backend-94db66c78-dd9m5/backend] "POST /create HTTP/1.0" 200 -
[pod/guess-game-backend-94db66c78-kbwqd/backend] "POST /create HTTP/1.0" 200 -
```

### Persistência

Crie um jogo e guarde o ID. Depois apague o pod do banco:

```bash
kubectl delete pod guess-game-postgres-0 -n guess-game
kubectl get pods -n guess-game -w
```

O StatefulSet recria o pod com o mesmo volume. Aguarde a coluna `RESTARTS` dos backends aumentar
(cerca de 1 minuto) e faça um palpite com o mesmo ID. O jogo continua salvo.

**Resultado.** O banco foi recriado, os dois backends reiniciaram sozinhos e o jogo criado antes
(`p6joqykT`) continuou respondendo `Correct`. Os pods ficaram assim:

```
NAME                                   READY   STATUS    RESTARTS        AGE
guess-game-backend-94db66c78-dd9m5     1/1     Running   1 (3m33s ago)   43m
guess-game-backend-94db66c78-kbwqd     1/1     Running   1 (3m18s ago)   43m
guess-game-postgres-0                  1/1     Running   0               4m23s
```

### Recuperação de falhas

```bash
kubectl delete pod -n guess-game -l app.kubernetes.io/component=backend
kubectl get pods -n guess-game
```

O Deployment cria novos pods automaticamente.

**Resultado.** Os pods `dd9m5` e `kbwqd` foram apagados, e 18 segundos depois havia dois novos
prontos. Os backends ficaram assim:

```
NAME                                 READY   STATUS    RESTARTS   AGE
guess-game-backend-94db66c78-qf8ps   1/1     Running   0          18s
guess-game-backend-94db66c78-s6ldj   1/1     Running   0          18s
```

## Atualização dos componentes

Na **máquina virtual**, troque a `tag` do componente em `k8s/guess-game/values.yaml` e rode
o comando abaixo:

```bash
helm upgrade guess-game ./k8s/guess-game -n guess-game --wait
```

Só os pods com mudança são recriados. No backend e no frontend a troca é gradual, sem
indisponibilidade. Para voltar à versão anterior, use
`helm rollback guess-game -n guess-game`.

Trocar a versão **maior** do Postgres (16 para 17) exige backup e restauração, porque o formato dos
dados muda.

## Como desinstalar o jogo e apagar o cluster

Na **máquina virtual**, rode estes comandos quando não for mais usar o sistema:

```bash
# Remove o jogo, mas mantém o cluster e os dados do banco
helm uninstall guess-game -n guess-game

# Apaga o cluster inteiro, inclusive os dados
k3d cluster delete guess-game
```