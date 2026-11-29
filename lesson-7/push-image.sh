#!/usr/bin/env bash
# Збирає Docker-образ Django з теми 4 і завантажує його в ECR.
# Використання:
#   ./push-image.sh [шлях_до_django_проєкту] [тег]
# За замовчуванням: ../../goit-devops-hw-04  latest
set -euo pipefail

APP_DIR="${1:-../../goit-devops-hw-04}"
TAG="${2:-latest}"
REGION="${AWS_REGION:-us-west-2}"

REPO_URL=$(terraform output -raw ecr_repository_url)
REGISTRY="${REPO_URL%%/*}"

echo ">> Логін в ECR: $REGISTRY"
aws ecr get-login-password --region "$REGION" \
  | docker login --username AWS --password-stdin "$REGISTRY"

echo ">> Збірка образу з $APP_DIR (linux/amd64 — архітектура вузлів EKS)"
docker build --platform linux/amd64 -t "django-app:$TAG" "$APP_DIR"

echo ">> Push $REPO_URL:$TAG"
docker tag "django-app:$TAG" "$REPO_URL:$TAG"
docker push "$REPO_URL:$TAG"

echo ">> Образи в репозиторії:"
aws ecr describe-images --region "$REGION" \
  --repository-name "${REPO_URL#*/}" \
  --query 'imageDetails[].{tags:imageTags,pushedAt:imagePushedAt}' --output table
