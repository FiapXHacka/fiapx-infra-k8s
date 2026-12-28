# fiapx-infra-k8s

Terraform: VPC, EKS, ECR, API Gateway + add-ons (RabbitMQ, Redis, KEDA, observabilidade)

## Recursos

- VPC `10.0.0.0/16` em duas AZs, com subnets públicas e privadas.
- Um NAT Gateway compartilhado e um VPC Gateway Endpoint para S3 associado às
  route tables privadas.
- EKS com managed node groups `general` (`m7i-flex.large`) e `processing`
  (`c7i-flex.large`, compute-optimized), com a taint
  `workload=processing:NoSchedule` no segundo.
- HTTP API público com JWT authorizer, VPC Link e NLB privado para encaminhar
  tráfego às APIs no EKS, incluindo consulta autenticada de notificações.
- Cluster Autoscaler com permissões IAM via IRSA e descoberta dos node groups por
  tags nos Auto Scaling Groups.
- Repositórios ECR para `identity-service`, `video-api`, `video-processor` e
  `notification-service`, com scan no push e lifecycle para limitar imagens.

O cluster é criado na região `us-east-1` por padrão. O endpoint do Kubernetes é
público para permitir administração local; restrinja
`cluster_endpoint_public_access_cidrs` aos IPs de administração antes de usar
fora de uma demonstração.

## Pré-requisitos

- Terraform `>= 1.10`, AWS CLI autenticado com permissões para criar os recursos
  listados e `kubectl`.
- Um bucket S3 dedicado ao state Terraform. O bucket é pré-requisito e não é
  criado nem destruído por este projeto.

Crie o bucket de state uma única vez (substitua o nome por um valor globalmente
único):

```powershell
aws s3api create-bucket --bucket fiapx-terraform-state-ACCOUNT_ID --region us-east-1
aws s3api put-bucket-versioning --bucket fiapx-terraform-state-ACCOUNT_ID --versioning-configuration Status=Enabled
Copy-Item backend.hcl.example backend.hcl
```

Edite `backend.hcl` com o nome real do bucket e mantenha esse arquivo fora do
Git. O backend usa locking nativo do S3 (`use_lockfile`).

## Provisionar

```powershell
terraform init -backend-config=backend.hcl
terraform plan
terraform apply
```

Os node groups `general` e `processing` mantêm pelo menos uma instância cada,
para que ambos apareçam em `kubectl get nodes`; o Cluster Autoscaler pode
escalá-los até quatro instâncias. O mínimo de uma instância `processing` mantém
capacidade disponível para o worker e gera custo de EC2 enquanto o cluster
estiver ativo.

O `m7i-flex.large` de `general` tem 2 vCPU e 8 GiB de memória; o
`c7i-flex.large` de `processing` é compute-optimized e tem 2 vCPU e 4 GiB. O
limite de pods do kubelet segue o padrão do node group e não representa
capacidade de CPU ou memória. A capacidade para executar simultaneamente todos
os serviços do cluster não foi validada; se houver pods pendentes ou pressão de
recursos, o Cluster Autoscaler pode adicionar nós até o máximo configurado,
considerando o custo adicional.

Alterações no add-on VPC CNI ou no node group podem atualizar ou substituir
recursos durante o `terraform apply`. Revise o plan antes de aplicar,
especialmente se o cluster já estiver atendendo workloads.

Configure o acesso e confira os node groups:

```powershell
aws eks update-kubeconfig --name fiapx --region us-east-1
kubectl get nodes -L eks.amazonaws.com/nodegroup
```

O `video-processor` deve tolerar a taint do grupo `processing`:

```yaml
tolerations:
  - key: workload
    value: processing
    effect: NoSchedule
    operator: Equal
nodeSelector:
  workload: processing
```

Os URLs para publicar imagens estão em:

```powershell
terraform output ecr_repository_urls
```

Os nomes são `fiapx/identity-service`,
`fiapx/video-api`, `fiapx/video-processor` e `fiapx/notification-service`.
Tags de imagem são imutáveis; publique cada build com uma tag única.

O API Gateway publica a URL em `terraform output -raw api_gateway_url`. Configure
`Auth__Issuer` do `identity-service` com o valor de
`terraform output -raw jwt_issuer_url`, e mantenha o audience do token igual a
`fiapx-api` (ou configure `jwt_audience`). Rotas `/auth`, `/.well-known` e
`/health` são públicas; `/health` consulta `/health/ready` da `video-api`, e
`/videos`, `/me` e `GET /notifications` exigem JWT com esse issuer e audience.
`GET /notifications` retorna as notificações do usuário identificado pelo claim
`sub`.

O NLB encaminha as portas NodePort `30080`, `30081` e `30082` para os Services
`identity-gateway`, `video-api-gateway` e `notification-service-gateway` no
namespace `application_namespace`.
Por padrão, os Services selecionam pods com os labels
`app.kubernetes.io/name=identity-service` e
`app.kubernetes.io/name=video-api`, correspondentes aos manifests. O seletor
`notification_service_pod_selector` espera
`app.kubernetes.io/name=notification-service` por padrão e pode ser ajustado
para corresponder ao Deployment. Os seletores de identity e video-api também
podem ser configurados por `identity_service_pod_selector` e
`video_api_pod_selector`. Todos os Deployments devem usar os labels
correspondentes e a porta de container `8080`. O NLB só aceita conexões do VPC
Link; os NodePorts só aceitam tráfego do NLB.

O pipeline de Terraform será configurado na issue #6.

## Observabilidade

Dashboards e alertas versionados ([ADR-0015](https://github.com/FiapXHacka/fiapx/blob/main/docs/adr/0015-observabilidade-opentelemetry.md)):

- `observability/dashboards/fiapx-platform.json`: vídeos/min, falhas por código, duração p95, fila, DLQ e réplicas do worker.
- `observability/rules/fiapx.rules.yaml`: alertas de DLQ > 0, tentativas esgotadas, fila > 50 por 5 min e taxa de falha > 10% por 5 min.
- `observability/local/`: liga os arquivos acima ao `otel-lgtm` do Compose.

Para usar localmente, com o repositório `fiapx` clonado ao lado deste e o `.env` criado:

```bash
cd ../fiapx
docker compose -f docker-compose.yml \
  -f ../fiapx-infra-k8s/observability/local/docker-compose.observability.yml \
  --profile apps up -d --build
```

O dashboard fica em <http://localhost:3000/d/fiapx-platform> (`admin` / `admin`). Os painéis de réplicas só têm
dados no Kubernetes. Os alertas são avaliados pelo Prometheus; nenhum canal de notificação está configurado.

### No EKS

O módulo `modules/observability` instala no namespace `observability`: `kube-prometheus-stack`, Loki, Tempo e um
OpenTelemetry Collector por nó. Os serviços enviam OTLP para
`http://otel-collector.observability.svc.cluster.local:4317`; o Collector também lê os logs JSON do `video-processor`.

- Os dados ficam em armazenamento efêmero e se perdem se os pods forem recriados.
- O Grafana não é exposto na internet. Os comandos de acesso (usuário `admin`) saem de
  `terraform output -raw grafana_port_forward_command` e `terraform output -raw grafana_password_command`.
- O RabbitMQ é lido em `rabbitmq_metrics_target` (padrão `rabbitmq.fiapx.svc.cluster.local:15692`, plugin
  Prometheus habilitado).

### Testes das regras


```bash
docker run --rm -v "$PWD/observability/rules:/rules:ro" -w /rules \
  --entrypoint /otel-lgtm/prometheus/promtool grafana/otel-lgtm:0.41.1 test rules fiapx.rules.test.yaml
```

## Destruir e controlar custos

EKS (control plane), instâncias dos node groups, NAT Gateway e NLB geram custo
recorrente enquanto existirem; o API Gateway também pode gerar cobrança por
requisição. Há também custos de armazenamento/transferência do ECR e do state
S3. Use o ambiente AWS para testes integrados e gravação e
destrua-o quando não estiver em uso. O node group `processing` mantém ao menos
uma instância compute-optimized mesmo sem pods; o destroy é o que encerra esse
custo de cluster, nodes e NAT. O valor efetivo depende da região, duração de
uso, armazenamento e tráfego; consulte a AWS Pricing Calculator para estimar a
conta antes de provisionar.

O node group `processing` usa um volume raiz gp3 de 50 GiB. O worker grava os
frames em `emptyDir` (`/work`), que consome esse disco junto com o sistema e as
imagens de contêiner; portanto, os 50 GiB não ficam integralmente disponíveis
para os arquivos temporários do processamento.

O RDS gerenciado por `FiapXHacka/fiapx-infra-db#5` usa subnets privadas desta
VPC. Para destruir os recursos sem deixar subnets em uso, siga esta ordem:

1. Destrua os recursos do repositório `FiapXHacka/fiapx-infra-db`.
2. Remova workloads e recursos Kubernetes que criem load balancers ou volumes
   persistentes.
3. Destrua este repositório.

Para subir o ambiente, siga a ordem inversa: este repositório, `fiapx-infra-db`
e, por último, os workloads.

Neste repositório, confira o plano e execute:

```powershell
terraform plan -destroy
terraform destroy
```

O destroy remove VPC, NAT, endpoint, cluster, node groups, Cluster Autoscaler,
roles IAM e repositórios ECR (incluindo imagens, pois `force_delete` está
habilitado). Ele **não** remove o bucket externo de state, nem recursos de outros
repositórios, como RDS ou buckets S3 da aplicação. Não deixe cópias de backup do
state expostas; o state contém metadados de infraestrutura.

## Arquivos principais

- `main.tf`: composição dos módulos, como na estrutura da fase 4.
- `modules/kubernetes/`: VPC, endpoint S3, EKS e managed node groups.
- `modules/cluster-autoscaler/`: IRSA, tags dos ASGs e chart Helm do Cluster Autoscaler.
- `modules/api-gateway/`: HTTP API, JWT authorizer, VPC Link, NLB privado e
  Services NodePort para identity, video-api e notification-service.
- `modules/observability/`: Prometheus, Grafana, Loki, Tempo e OpenTelemetry Collector via Helm.
- `modules/ecr/`: repositórios por serviço e políticas lifecycle.
- `providers.tf`, `variables.tf`, `outputs.tf`, `versions.tf`: configuração da raiz.
