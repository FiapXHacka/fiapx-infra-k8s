# fiapx-infra-k8s

Terraform: VPC, EKS, ECR, API Gateway + add-ons (RabbitMQ, Redis, KEDA, observabilidade)

## Recursos

- VPC `10.0.0.0/16` em duas AZs, com subnets públicas e privadas.
- Um NAT Gateway compartilhado e um VPC Gateway Endpoint para S3 associado às
  route tables privadas.
- EKS com managed node groups `general` (`t3.small`) e `processing`
  (`c7i-flex.large`, compute-optimized), com a taint
  `workload=processing:NoSchedule` no segundo.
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

O `t3.small` de `general` é uma configuração inicial de baixo custo, com 2 GiB
de memória. O VPC CNI usa Prefix Delegation e o kubelet aceita até 110 pods por
nó, mas esse limite de pods não representa capacidade de CPU ou memória. A
capacidade para executar simultaneamente todas as APIs não foi validada; se
houver pods pendentes ou pressão de memória, reduza a carga ou aumente os
recursos, considerando o custo adicional. Prefix Delegation precisa de blocos
IPv4 contíguos `/28` disponíveis nas subnets dos nodes.

Uma alteração no add-on VPC CNI ou no user data dos nodes pode causar rollout
dos nodes durante o `terraform apply`. Revise o plan e faça a mudança em uma
janela adequada, especialmente se o cluster já estiver atendendo workloads.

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

O pipeline de Terraform será configurado na issue #6.

## Destruir e controlar custos

EKS (control plane), instâncias dos node groups e NAT Gateway geram custo
recorrente enquanto existirem. Há também custos de armazenamento/transferência
do ECR e do state S3. Use o ambiente AWS para testes integrados e gravação e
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
- `modules/ecr/`: repositórios por serviço e políticas lifecycle.
- `providers.tf`, `variables.tf`, `outputs.tf`, `versions.tf`: configuração da raiz.
