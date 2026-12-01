# Evidence checklist (take these screenshots yourself, save in docs/screenshots/)
Name each file exactly as shown.

| # | File name | What to capture |
|---|-----------|-----------------|
| 1 | 01-ecr-image.png | ECR > recs-api repository showing tag v1 |
| 2 | 02-task-definition.png | ECS > Task definitions > recs-api (awsvpc, Fargate, port 5000, awslogs) |
| 3 | 03-service-running.png | ECS > recs-cluster > recs-svc, 2 tasks RUNNING |
| 4 | 04-target-healthy.png | EC2 > Target groups > recs-tg > Targets, both healthy |
| 5 | 05-app-browser.png | Browser on the ALB URL showing the ShopSense page + load balancer test result |
| 6 | 06-failureA-unhealthy.png | Targets unhealthy, reason shows 404 (wrong path) |
| 7 | 07-failureB-unhealthy.png | Targets unhealthy, reason shows timeout (wrong port) |
| 8 | 08-failureC-sg.png | Task security group inbound rules with the ALB rule removed + unhealthy targets |
| 9 | 09-ecs-events.png | ECS service > Events tab during a failure |
| 10 | 10-cloudwatch-logs.png | CloudWatch > Log groups > /ecs/recs-api (health check requests) |
| 11 | 11-alb-metrics.png | ALB monitoring: HealthyHostCount / UnHealthyHostCount graph |
| 12 | 12-fixed-healthy.png | Targets healthy again after the fix |
| 13 | 13-autoscaling.png | ECS service showing desired/running tasks increased to 3-4 |
| 14 | 14-cleanup.png | Billing/console showing no ALB, cluster or ECR repo left |
