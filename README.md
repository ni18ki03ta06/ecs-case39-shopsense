# ShopSense - ECS Fargate Case Study 39

Product-recommendation microservice (Flask + Gunicorn) deployed on **Amazon ECS Fargate** behind an
**Application Load Balancer**, used to study and fix the "ECS service unhealthy behind load balancer" problem.

## Architecture
User -> ALB (port 80, 2 AZs) -> Target Group (ip, /health) -> ECS Service (Fargate, awsvpc, 2-4 tasks, port 5000) -> CloudWatch Logs
Image stored in Amazon ECR. Security groups: `recs-alb-sg` (80 from internet), `recs-task-sg` (5000 only from ALB SG).

## Run locally
```bash
cd app && pip install -r requirements.txt && python app.py      # http://localhost:5000
# or
docker build -t recs-api:v1 app && docker run -p 5000:5000 recs-api:v1
```

## Deploy to AWS (Git Bash / WSL / Linux / macOS, AWS CLI configured, Docker running)
```bash
cd scripts
./01_build_push.sh v1      # ECR + image
./02_network_alb.sh        # log group, role, security groups, target group, ALB
./03_ecs_deploy.sh         # task definition, cluster, service (2 tasks)
./06_evidence.sh healthy   # proof
```

## Case study experiments
```bash
./04_break_fix.sh break A  && ./06_evidence.sh failureA-wrong-path   && ./04_break_fix.sh fix A
./04_break_fix.sh break B  && ./06_evidence.sh failureB-wrong-port   && ./04_break_fix.sh fix B
./04_break_fix.sh break C  && ./06_evidence.sh failureC-sg-blocked   && ./04_break_fix.sh fix C
./05_autoscale.sh setup && ./05_autoscale.sh load && ./06_evidence.sh autoscaled
```
Wait 60-90 seconds after every break/fix before capturing evidence.

## Clean up (stops all charges)
```bash
./99_cleanup.sh
```
Evidence files are saved in `docs/evidence/`; console screenshots go in `docs/screenshots/`.
