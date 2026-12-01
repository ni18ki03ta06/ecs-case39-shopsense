#!/usr/bin/env bash
# Enable target-tracking autoscaling (2-4 tasks, 50% CPU) or generate load.  Usage: ./05_autoscale.sh setup|load
set -euo pipefail
. "$(dirname "$0")/env.sh"
RES="service/recs-cluster/recs-svc"
case "${1:-setup}" in
  setup)
    aws application-autoscaling register-scalable-target --service-namespace ecs --resource-id "$RES" \
      --scalable-dimension ecs:service:DesiredCount --min-capacity 2 --max-capacity 4
    aws application-autoscaling put-scaling-policy --policy-name cpu50 --service-namespace ecs \
      --resource-id "$RES" --scalable-dimension ecs:service:DesiredCount \
      --policy-type TargetTrackingScaling \
      --target-tracking-scaling-policy-configuration "file://$(winpath "$ROOT_DIR/infra/scaling.json")" ;;
  load)
    echo "Sending load to http://$ALB_DNS/cpu for a few minutes (Ctrl+C to stop)..."
    for round in 1 2 3 4 5 6; do
      seq 1 200 | xargs -P 25 -I{} curl -s -o "$DEVNULL" "http://$ALB_DNS/cpu?seconds=3"
      aws ecs describe-services --cluster recs-cluster --services recs-svc \
        --query 'services[0].[desiredCount,runningCount]' --output text
    done ;;
esac
