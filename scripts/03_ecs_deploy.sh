#!/usr/bin/env bash
# Register the task definition, create the cluster and the Fargate service behind the ALB.
set -euo pipefail
. "$(dirname "$0")/env.sh"
TAG="${IMAGE_TAG:-v1}"
sed -e "s/__ACCOUNT_ID__/$ACCOUNT_ID/g" -e "s/__REGION__/$REGION/g" -e "s/__TAG__/$TAG/g" \
  "$ROOT_DIR/infra/taskdef.template.json" > "$ROOT_DIR/infra/taskdef.json"
aws ecs register-task-definition --cli-input-json "file://$(winpath "$ROOT_DIR/infra/taskdef.json")" \
  --query 'taskDefinition.taskDefinitionArn' --output text
aws ecs create-cluster --cluster-name recs-cluster >/dev/null
aws ecs create-service --cluster recs-cluster --service-name recs-svc \
  --task-definition recs-api --desired-count 2 --launch-type FARGATE \
  --network-configuration "awsvpcConfiguration={subnets=[$SUBNET1,$SUBNET2],securityGroups=[$TASK_SG],assignPublicIp=ENABLED}" \
  --load-balancers "targetGroupArn=$TG_ARN,containerName=recs-api,containerPort=5000" \
  --health-check-grace-period-seconds 30 >/dev/null
echo "Waiting for service to become stable (2-4 minutes)..."
aws ecs wait services-stable --cluster recs-cluster --services recs-svc
aws elbv2 describe-target-health --target-group-arn "$TG_ARN" \
  --query 'TargetHealthDescriptions[].[Target.Id,TargetHealth.State]' --output table
echo "Open: http://$ALB_DNS"
