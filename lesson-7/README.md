# Lesson 7 — Kubernetes (EKS) + ECR + Helm

Terraform-проєкт розгортає в AWS (регіон `us-west-2`) кластер Kubernetes і репозиторій образів.
Django-застосунок з теми 4 встановлюється в кластер Helm-чартом.

- **S3 + DynamoDB** — віддалене зберігання стейтів з блокуванням;
- **VPC** — та сама мережа, що й у lesson-5: 3 публічні та 3 приватні підмережі, IGW, NAT Gateway;
- **ECR** — приватний репозиторій для Docker-образу Django;
- **EKS** — кластер Kubernetes з Managed Node Group у приватних підмережах і add-on `metrics-server` для HPA;
- **Helm chart `django-app`** — Deployment, Service (LoadBalancer), HPA (2–6 подів при CPU > 70%), ConfigMap зі змінними середовища.

## Структура проєкту

```
lesson-7/
│
├── main.tf                  # Провайдер AWS і підключення модулів
├── backend.tf               # Бекенд для стейтів (S3 + DynamoDB)
├── outputs.tf               # Загальні виводи ресурсів
├── push-image.sh            # Збірка образу Django і push до ECR
│
├── modules/
│   ├── s3-backend/          # S3-бакет і DynamoDB-таблиця
│   │   ├── s3.tf
│   │   ├── dynamodb.tf
│   │   ├── variables.tf
│   │   └── outputs.tf
│   │
│   ├── vpc/                 # VPC, підмережі, IGW, NAT, маршрути
│   │   ├── vpc.tf
│   │   ├── routes.tf
│   │   ├── variables.tf
│   │   └── outputs.tf
│   │
│   ├── ecr/                 # ECR-репозиторій
│   │   ├── ecr.tf
│   │   ├── variables.tf
│   │   └── outputs.tf
│   │
│   └── eks/                 # Кластер Kubernetes
│       ├── eks.tf
│       ├── variables.tf
│       └── outputs.tf
│
└── charts/
    └── django-app/
        ├── templates/
        │   ├── _helpers.tpl
        │   ├── deployment.yaml
        │   ├── service.yaml
        │   ├── configmap.yaml
        │   ├── hpa.yaml
        │   ├── postgres.yaml   # PostgreSQL для застосунку (опційно)
        │   └── NOTES.txt
        ├── Chart.yaml
        └── values.yaml         # Параметри образу, сервісу, ConfigMap та autoscaler
```

## Передумови

- Terraform `>= 1.5`, AWS CLI v2, kubectl, Helm 3, Docker;
- `aws configure` з правами на S3, DynamoDB, EC2/VPC, ECR, EKS, IAM;
- назви S3-бакетів глобальні, тому за потреби замініть `goit-devops-lesson-7-tfstate`
  на свою назву **в обох місцях** — у `main.tf` і в `backend.tf`.

## 1. Створення інфраструктури (VPC, ECR, EKS)

### Перший запуск (bootstrap бекенду)

Бекенд посилається на бакет і таблицю, які створює цей же проєкт, тому:

1. Закоментуйте блок `backend "s3" { ... }` у `backend.tf`.
2. Створіть інфраструктуру (EKS створюється ~10–15 хв):

   ```bash
   terraform init
   terraform plan
   terraform apply
   ```

3. Розкоментуйте блок `backend "s3"` і перенесіть стейт у S3:

   ```bash
   terraform init -migrate-state
   ```

### Доступ до кластера через kubectl

```bash
aws eks update-kubeconfig --region us-west-2 --name lesson-7-eks
# (ця ж команда є у виводі: terraform output -raw kubeconfig_command)

kubectl get nodes
kubectl get pods -n kube-system   # coredns, aws-node, kube-proxy, metrics-server
```

Користувач, який створив кластер, автоматично отримує права cluster-admin
(`bootstrap_cluster_creator_admin_permissions = true`).

## 2. Завантаження образу Django до ECR

Скрипт бере URL репозиторію з `terraform output`, логіниться в ECR, збирає образ з проєкту теми 4
і пушить його:

```bash
./push-image.sh ../../goit-devops-hw-04 latest
```

Або вручну через AWS CLI:

```bash
REPO_URL=$(terraform output -raw ecr_repository_url)
aws ecr get-login-password --region us-west-2 | docker login --username AWS --password-stdin "${REPO_URL%%/*}"
docker build --platform linux/amd64 -t django-app:latest ../../goit-devops-hw-04
docker tag django-app:latest "$REPO_URL:latest"
docker push "$REPO_URL:latest"
```

PowerShell:

```powershell
$REPO_URL = terraform output -raw ecr_repository_url
$REGISTRY = $REPO_URL.Split('/')[0]
aws ecr get-login-password --region us-west-2 | docker login --username AWS --password-stdin $REGISTRY
docker build --platform linux/amd64 -t django-app:latest ..\..\goit-devops-hw-04
docker tag django-app:latest "${REPO_URL}:latest"
docker push "${REPO_URL}:latest"
```

`--platform linux/amd64` потрібен, щоб образ, зібраний на Apple Silicon, запускався на вузлах `t3.medium` (x86_64).

## 3. Встановлення застосунку Helm-чартом

```bash
helm upgrade --install django-app ./charts/django-app \
  --set image.repository=$(terraform output -raw ecr_repository_url) \
  --set image.tag=latest
```

Перевірка:

```bash
kubectl get pods,svc,hpa,configmap
kubectl get svc django-app -o jsonpath='{.status.loadBalancer.ingress[0].hostname}'
```

Відкрийте отриманий DNS-адрес LoadBalancer у браузері (`http://<hostname>`). DNS з'являється через 1–3 хвилини.
Сторінка показує `Connected to PostgreSQL: ...`, тобто змінні з ConfigMap дійшли до застосунку.

### Що в чарті

| Шаблон | Опис |
|---|---|
| `deployment.yaml` | Образ Django з ECR, змінні середовища з ConfigMap через `envFrom`, readiness/liveness-проби, CPU/memory requests (без них HPA не порахує %) |
| `service.yaml` | `type: LoadBalancer`, порт 80 → 8000 контейнера |
| `hpa.yaml` | `autoscaling/v2`, `minReplicas: 2`, `maxReplicas: 6`, ціль: середнє використання CPU 70% |
| `configmap.yaml` | Змінні з теми 4: `POSTGRES_DB`, `POSTGRES_USER`, `POSTGRES_PASSWORD`, `POSTGRES_HOST`, `POSTGRES_PORT`, `DJANGO_DEBUG`, `DJANGO_SECRET_KEY` |
| `postgres.yaml` | PostgreSQL 16 (аналог сервісу `db` з docker-compose теми 4). Вимикається через `postgresql.enabled=false` |

Образ з теми 4 під час старту виконує `migrate`, тож без доступної БД контейнер падає. Тому чарт містить
PostgreSQL, а в Deployment є init-контейнер, який чекає, поки БД прийматиме з'єднання.
Дані PostgreSQL зберігаються в `emptyDir` і зникають разом з подом, що підходить лише для навчального стенду.
Для зовнішньої БД (наприклад, RDS):

```bash
helm upgrade --install django-app ./charts/django-app \
  --set image.repository=$(terraform output -raw ecr_repository_url) \
  --set postgresql.enabled=false \
  --set config.POSTGRES_HOST=<rds-endpoint>
```

> Паролі та `DJANGO_SECRET_KEY` за умовою завдання лежать у ConfigMap. У реальному проєкті їх варто винести
> в Kubernetes Secret або AWS Secrets Manager.

### Перевірка HPA

```bash
kubectl get hpa django-app --watch
# в іншому терміналі — навантаження:
kubectl run load --rm -it --image=busybox:1.36 --restart=Never -- \
  sh -c "while true; do wget -q -O- http://django-app > /dev/null; done"
```

Коли середнє CPU перевищить 70% від requests, кількість подів зросте (максимум 6), а після зняття навантаження
повернеться до 2.

## Модуль `eks`

| Ресурс | Призначення |
|---|---|
| `aws_iam_role.cluster` | Роль control plane з `AmazonEKSClusterPolicy` |
| `aws_eks_cluster` | Кластер у публічних і приватних підмережах VPC, публічний і приватний endpoint API, автентифікація через Access Entries |
| `aws_iam_role.node` | Роль вузлів: `AmazonEKSWorkerNodePolicy`, `AmazonEKS_CNI_Policy`, `AmazonEC2ContainerRegistryReadOnly` (pull з ECR) |
| `aws_eks_node_group` | Managed Node Group `t3.medium` (min 1 / desired 2 / max 3) у приватних підмережах |
| `aws_eks_addon.metrics_server` | metrics-server: джерело метрик CPU для HPA |

Підмережі VPC мають теги `kubernetes.io/role/elb` (публічні) та `kubernetes.io/role/internal-elb` (приватні).
За ними Kubernetes обирає, де створити LoadBalancer для Service.

Змінні: `cluster_name`, `cluster_version`, `public_subnet_ids`, `private_subnet_ids`, `public_access_cidrs`,
`node_instance_types`, `node_capacity_type`, `node_disk_size`, `node_desired_size`, `node_min_size`, `node_max_size`,
`enable_metrics_server`, `tags`.
Виводи: `cluster_name`, `cluster_arn`, `cluster_endpoint`, `cluster_version`, `cluster_certificate_authority_data`,
`cluster_security_group_id`, `node_group_name`, `node_role_arn`.

## Видалення

Спочатку видаліть Helm-реліз, бо інакше LoadBalancer, створений Kubernetes, залишиться у VPC і заблокує `terraform destroy`:

```bash
helm uninstall django-app
```

Потім поверніть стейт локально і знищіть інфраструктуру:

1. Закоментуйте блок `backend "s3"` у `backend.tf`.
2. `terraform init -migrate-state`
3. `terraform destroy`

> EKS control plane (~$0.10/год), вузли EC2, NAT Gateway і LoadBalancer тарифікуються погодинно.
> Не залишайте інфраструктуру запущеною без потреби.
