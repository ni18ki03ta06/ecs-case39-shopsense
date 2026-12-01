#!/usr/bin/env bash
# Save proof (text outputs) into docs/evidence/.  Usage: ./06_evidence.sh <label>   e.g. healthy, failureA, fixA, scaled
set -uo pipefail
. "$(dirname "$0")/env.sh"
LABEL="${1:?label}"
OUT="$ROOT_DIR/docs/evidence"; mkdir -p "$OUT"
F="$OUT/$(date +%Y%m%d-%H%M%S)-$LABEL.txt"
TGDIM=$(echo "$TG_ARN" | cut -d: -f6)
LBDIM=$(echo "$ALB_ARN" | cut -d: -f6 | sed 's#loadbalancer/##')
metric() { # metric NAME STAT
  aws cloudwatch get-metric-statistics --namespace AWS/ApplicationELB --metric-name "$1" \
    --dimensions Name=TargetGroup,Value="$TGDIM" Name=LoadBalancer,Value="$LBDIM" \
    --start-time "$(ago 15)" --end-time "$(ago 0)" --period 60 --statistics "$2" \
    --query 'sort_by(Datapoints,&Timestamp)[-3:].[Timestamp,'"$2"']' --output text
}
metric_lb() { # metric_lb NAME STAT
  aws cloudwatch get-metric-statistics --namespace AWS/ApplicationELB --metric-name "$1" \
    --dimensions Name=LoadBalancer,Value="$LBDIM" \
    --start-time "$(ago 15)" --end-time "$(ago 0)" --period 60 --statistics "$2" \
    --query 'sort_by(Datapoints,&Timestamp)[-3:].[Timestamp,'"$2"']' --output text
}
{
  echo "### $LABEL  ($(date -u +%FT%TZ))"
  echo; echo "## ECS service events (latest 6)"
  aws ecs describe-services --cluster recs-cluster --services recs-svc \
    --query 'services[0].[desiredCount,runningCount,events[0:6].message]' --output json
  echo; echo "## Target health"
  aws elbv2 describe-target-health --target-group-arn "$TG_ARN" --output json
  echo; echo "## Target group health-check settings"
  aws elbv2 describe-target-groups --target-group-arns "$TG_ARN" \
    --query 'TargetGroups[0].[HealthCheckPath,HealthCheckPort,HealthCheckIntervalSeconds,HealthCheckTimeoutSeconds]' --output text
  echo; echo "## Stopped tasks (latest)"
  for t in $(aws ecs list-tasks --cluster recs-cluster --desired-status STOPPED --query 'taskArns[0:3]' --output text); do
    aws ecs describe-tasks --cluster recs-cluster --tasks "$t" --query 'tasks[0].[stoppedReason,stopCode]' --output text
  done
  echo; echo "## Recent container logs (last 5 min)"
  (aws logs tail /ecs/recs-api --since 5m 2>/dev/null || \
    aws logs filter-log-events --log-group-name /ecs/recs-api \
      --start-time "$(( ($(date +%s) - 300) * 1000 ))" \
      --query 'events[-25:].message' --output text | tr '\t' '\n') | tail -n 25
  echo; echo "## CloudWatch ALB metrics (last 3 datapoints)"
  for m in "HealthyHostCount Average" "UnHealthyHostCount Average" "HTTPCode_Target_5XX_Count Sum" "TargetResponseTime Average"; do echo "-- $m"; metric $m; done
  echo "-- HTTPCode_ELB_5XX_Count Sum"; metric_lb HTTPCode_ELB_5XX_Count Sum
  echo; echo "## HTTP check through ALB"
  curl -s -m 8 -o "$DEVNULL" -w "GET / -> HTTP %{http_code}\n" "http://$ALB_DNS/" || echo "GET / -> no response"
  curl -s -m 8 -o "$DEVNULL" -w "GET /health -> HTTP %{http_code}\n" "http://$ALB_DNS/health" || echo "GET /health -> no response"
} 2>&1 | tee "$F"
echo; echo "Saved: $F"
