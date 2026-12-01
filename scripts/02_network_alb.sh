#!/usr/bin/env bash
# Log group, IAM role, security groups, target group, ALB and listener (default VPC).
set -euo pipefail
. "$(dirname "$0")/env.sh"

aws logs create-log-group --log-group-name /ecs/recs-api 2>/dev/null || true
aws logs put-retention-policy --log-group-name /ecs/recs-api --retention-in-days 7

if ! aws iam get-role --role-name ecsTaskExecutionRole >/dev/null 2>&1; then
  cat > "$SCRIPTS_DIR/trust.json" <<'JSON'
{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"ecs-tasks.amazonaws.com"},"Action":"sts:AssumeRole"}]}
JSON
  aws iam create-role --role-name ecsTaskExecutionRole \
    --assume-role-policy-document "file://$(winpath "$SCRIPTS_DIR/trust.json")" >/dev/null
  aws iam attach-role-policy --role-name ecsTaskExecutionRole \
    --policy-arn arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy
  rm -f "$SCRIPTS_DIR/trust.json"; sleep 10
fi

VPC_ID=$(aws ec2 describe-vpcs --filters Name=isDefault,Values=true --query 'Vpcs[0].VpcId' --output text)
save VPC_ID "$VPC_ID"
# one default subnet from each of two different AZs
read -r SUBNET1 SUBNET2 < <(aws ec2 describe-subnets \
  --filters Name=vpc-id,Values="$VPC_ID" Name=default-for-az,Values=true \
  --query 'Subnets[].[AvailabilityZone,SubnetId]' --output text | sort -u -k1,1 | head -2 | awk '{print $2}' | paste -sd' ')
save SUBNET1 "$SUBNET1"; save SUBNET2 "$SUBNET2"

ALB_SG=$(aws ec2 create-security-group --group-name recs-alb-sg --description "ALB for recs" --vpc-id "$VPC_ID" --query GroupId --output text)
aws ec2 authorize-security-group-ingress --group-id "$ALB_SG" --protocol tcp --port 80 --cidr 0.0.0.0/0 >/dev/null
TASK_SG=$(aws ec2 create-security-group --group-name recs-task-sg --description "Fargate tasks for recs" --vpc-id "$VPC_ID" --query GroupId --output text)
aws ec2 authorize-security-group-ingress --group-id "$TASK_SG" --protocol tcp --port 5000 --source-group "$ALB_SG" >/dev/null
save ALB_SG "$ALB_SG"; save TASK_SG "$TASK_SG"

TG_ARN=$(aws elbv2 create-target-group --name recs-tg --protocol HTTP --port 5000 --vpc-id "$VPC_ID" \
  --target-type ip --health-check-path /health --health-check-interval-seconds 15 \
  --health-check-timeout-seconds 5 --healthy-threshold-count 2 --unhealthy-threshold-count 2 \
  --query 'TargetGroups[0].TargetGroupArn' --output text)
save TG_ARN "$TG_ARN"

ALB_ARN=$(aws elbv2 create-load-balancer --name recs-alb --subnets "$SUBNET1" "$SUBNET2" \
  --security-groups "$ALB_SG" --query 'LoadBalancers[0].LoadBalancerArn' --output text)
save ALB_ARN "$ALB_ARN"
aws elbv2 create-listener --load-balancer-arn "$ALB_ARN" --protocol HTTP --port 80 \
  --default-actions Type=forward,TargetGroupArn="$TG_ARN" >/dev/null
aws elbv2 wait load-balancer-available --load-balancer-arns "$ALB_ARN"
ALB_DNS=$(aws elbv2 describe-load-balancers --load-balancer-arns "$ALB_ARN" --query 'LoadBalancers[0].DNSName' --output text)
save ALB_DNS "$ALB_DNS"
echo "ALB ready: http://$ALB_DNS"
