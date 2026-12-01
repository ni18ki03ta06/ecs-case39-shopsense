#!/usr/bin/env bash
# Delete everything created by the project (stops all charges).
set -uo pipefail
. "$(dirname "$0")/env.sh"
RES="service/recs-cluster/recs-svc"
aws application-autoscaling deregister-scalable-target --service-namespace ecs --resource-id "$RES" --scalable-dimension ecs:service:DesiredCount 2>/dev/null
aws ecs update-service --cluster recs-cluster --service recs-svc --desired-count 0 >/dev/null 2>&1
aws ecs delete-service --cluster recs-cluster --service recs-svc --force >/dev/null 2>&1
echo "Waiting for tasks to stop..."; sleep 45
aws ecs delete-cluster --cluster recs-cluster >/dev/null 2>&1
aws elbv2 delete-load-balancer --load-balancer-arn "$ALB_ARN" 2>/dev/null
echo "Waiting for ALB deletion..."; sleep 60
aws elbv2 delete-target-group --target-group-arn "$TG_ARN" 2>/dev/null
for sg in "$TASK_SG" "$ALB_SG"; do
  for i in 1 2 3 4 5 6; do aws ec2 delete-security-group --group-id "$sg" 2>/dev/null && break; sleep 20; done
done
aws ecr delete-repository --repository-name recs-api --force >/dev/null 2>&1
aws logs delete-log-group --log-group-name /ecs/recs-api 2>/dev/null
rm -f "$STATE_FILE"
echo "Cleanup finished. Verify in the console that no ALB, cluster or ECR repo remains."
