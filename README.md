# fiapx-infra-k8s

Infraestrutura AWS do FIAP X gerenciada com Terraform. Este repositório provê a
rede, o cluster EKS, o Cluster Autoscaler e um repositório ECR para cada serviço.
Os módulos VPC e EKS reutilizam os módulos Terraform AWS empregados na fase 4.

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
de memória; a capacidade para executar simultaneamente todas as APIs não foi
validada. Se houver pods pendentes ou pressão de memória, aumente o tamanho ou
a quantidade de nodes desse grupo, considerando o custo adicional.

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

## CI/CD do Terraform

O workflow [terraform.yml](.github/workflows/terraform.yml) valida cada PR e
push para `main` com `terraform fmt`, `validate` e TFLint. Em PRs da própria
organização, assume uma role AWS de leitura via OIDC, executa o plan usando o
state S3 e publica/atualiza o resultado como comentário. PRs de forks não
recebem credenciais AWS e não executam o plan.

No primeiro plan, antes de existir state, o workflow planeja apenas
`module.kubernetes` e `module.ecr`: a release Helm e os recursos de IAM/ASG do
Cluster Autoscaler são planejados depois que o EKS existir. Com state
estabelecido, o plan cobre a configuração completa.

Após merge em `main`, o workflow executa o apply usando a role de escrita via
OIDC e o GitHub Environment `aws`. Configure o environment com required
reviewers para exigir aprovação manual. Configure também proteção de branch
para `main`: exigir PR aprovado e os checks `Terraform Validate` e
`Terraform Plan`; o environment não substitui a proteção contra push direto.

Configure estas variáveis do repositório (ou do environment, onde aplicável):

- `TF_STATE_BUCKET`: bucket existente e versionado que contém o state.
- `TF_PLAN_ROLE_ARN`: role AWS exclusiva para plans.
- `TF_APPLY_ROLE_ARN`: role AWS para apply, usada no environment `aws`.
- `AWS_REGION`: opcional; default `us-east-1`.

Na AWS, crie o provedor OIDC do GitHub (`token.actions.githubusercontent.com`,
audience `sts.amazonaws.com`) e restrinja as trust policies por subject:

- Plan: `repo:FiapXHacka/fiapx-infra-k8s:pull_request`.
- Apply: `repo:FiapXHacka/fiapx-infra-k8s:environment:aws`.

A role de plan precisa ler o state e adquirir/liberar o lockfile S3 (acesso
limitado ao bucket/prefixo deste state), além de permissões de leitura para
consultar os recursos do Terraform. Como o módulo do Cluster Autoscaler usa
Helm, ela também precisa de acesso EKS/RBAC de leitura suficiente para consultar
o cluster e o estado da release; não conceda permissões de alteração. A role de
apply precisa das permissões de gerenciamento dos recursos definidos, com
`iam:PassRole` limitado às roles necessárias. Restrinja ambas as roles ao
mínimo necessário.

## Destruir e controlar custos

EKS (control plane), instâncias dos node groups e NAT Gateway geram custo
recorrente enquanto existirem. Há também custos de armazenamento/transferência
do ECR e do state S3. Use o ambiente AWS para testes integrados e gravação e
destrua-o quando não estiver em uso. O node group `processing` mantém ao menos
uma instância compute-optimized mesmo sem pods; o destroy é o que encerra esse
custo de cluster, nodes e NAT. O valor efetivo depende da região, duração de
uso, armazenamento e tráfego; consulte a AWS Pricing Calculator para estimar a
conta antes de provisionar.

Antes do destroy, remova workloads e recursos Kubernetes que criem load
balancers ou volumes persistentes, para evitar dependências AWS pendentes. Então:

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
- `moved.tf`: preserva endereços do state da configuração anterior ao mover os recursos para módulos.
