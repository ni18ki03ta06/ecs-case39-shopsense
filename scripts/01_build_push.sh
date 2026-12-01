#!/usr/bin/env bash
# Build the Docker image and push it to Amazon ECR.  Usage: ./01_build_push.sh [tag]
set -euo pipefail
. "$(dirname "$0")/env.sh"
TAG="${1:-v1}"
aws ecr describe-repositories --repository-names recs-api >/dev/null 2>&1 || \
  aws ecr create-repository --repository-name recs-api --image-scanning-configuration scanOnPush=true >/dev/null
aws ecr get-login-password | docker login --username AWS --password-stdin "$ECR"
docker build --platform linux/amd64 -t "recs-api:$TAG" "$(winpath "$ROOT_DIR/app")"
docker tag "recs-api:$TAG" "$ECR/recs-api:$TAG"
docker push "$ECR/recs-api:$TAG"
save IMAGE_TAG "$TAG"
echo "Pushed $ECR/recs-api:$TAG"
