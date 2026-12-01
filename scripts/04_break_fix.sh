#!/usr/bin/env bash
# Inject or repair the three Case-39 failures.  Usage: ./04_break_fix.sh break|fix A|B|C
#  A = wrong health-check path   B = wrong health-check port   C = security group blocks the ALB
set -euo pipefail
. "$(dirname "$0")/env.sh"
ACTION="${1:?break|fix}"; CASE="${2:?A|B|C}"
case "$ACTION$CASE" in
  breakA) aws elbv2 modify-target-group --target-group-arn "$TG_ARN" --health-check-path /wrong >/dev/null ;;
  fixA)   aws elbv2 modify-target-group --target-group-arn "$TG_ARN" --health-check-path /health >/dev/null ;;
  breakB) aws elbv2 modify-target-group --target-group-arn "$TG_ARN" --health-check-port 8080 >/dev/null ;;
  fixB)   aws elbv2 modify-target-group --target-group-arn "$TG_ARN" --health-check-port traffic-port >/dev/null ;;
  breakC) aws ec2 revoke-security-group-ingress --group-id "$TASK_SG" --protocol tcp --port 5000 --source-group "$ALB_SG" >/dev/null ;;
  fixC)   aws ec2 authorize-security-group-ingress --group-id "$TASK_SG" --protocol tcp --port 5000 --source-group "$ALB_SG" >/dev/null ;;
  *) echo "usage: $0 break|fix A|B|C"; exit 1 ;;
esac
echo "$ACTION $CASE applied. Wait ~60-90 seconds, then run: ./06_evidence.sh <label>"
