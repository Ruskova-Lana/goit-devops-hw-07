# goit-devops-hw-07 — Kubernetes (EKS) + ECR + Helm

Домашнє завдання до теми 7. Код лежить у папці [`lesson-7/`](lesson-7/).

Що в проєкті:

- **Terraform** створює:
  - кластер Amazon EKS у VPC з попереднього завдання (lesson-5);
  - ECR-репозиторій для образу Django;
  - S3 + DynamoDB для зберігання стейтів.
- **Docker-образ** Django-застосунку з теми 4 завантажується до ECR через AWS CLI ([`push-image.sh`](lesson-7/push-image.sh)).
- **Helm-чарт** [`charts/django-app`](lesson-7/charts/django-app/) містить:
  - Deployment з образом з ECR і змінними з ConfigMap через `envFrom`;
  - Service типу LoadBalancer;
  - HPA на 2–6 подів при навантаженні CPU > 70%;
  - ConfigMap зі змінними середовища з теми 4.

## Швидкий старт

```bash
cd lesson-7

terraform init && terraform apply                          # VPC, ECR, EKS
aws eks update-kubeconfig --region us-west-2 --name lesson-7-eks
kubectl get nodes

./push-image.sh ../../goit-devops-hw-04 latest             # образ Django → ECR

helm upgrade --install django-app ./charts/django-app \
  --set image.repository=$(terraform output -raw ecr_repository_url)

kubectl get pods,svc,hpa,configmap
```

У [lesson-7/README.md](lesson-7/README.md) описано:

- перший запуск з бекендом S3;
- команди для PowerShell;
- перевірку HPA під навантаженням;
- опис модулів;
- видалення інфраструктури.

## Структура

```
goit-devops-hw-07/
└── lesson-7/
    ├── main.tf, backend.tf, outputs.tf
    ├── push-image.sh
    ├── modules/
    │   ├── s3-backend/
    │   ├── vpc/
    │   ├── ecr/
    │   └── eks/
    └── charts/
        └── django-app/
            ├── Chart.yaml
            ├── values.yaml
            └── templates/   # deployment, service, configmap, hpa, postgres
```

> EKS, вузли EC2, NAT Gateway і LoadBalancer тарифікуються погодинно. Після перевірки виконайте
> `helm uninstall django-app` і `terraform destroy`.
