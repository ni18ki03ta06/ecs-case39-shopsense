# ShopSense - ECS Fargate Case Study 39

Product-recommendation microservice (Flask + Gunicorn) deployed on **Amazon ECS Fargate** behind an **Application Load Balancer (ALB)**, built to demonstrate, diagnose, and fix the **"ECS service unhealthy behind load balancer"** failure mode, validate CPU autoscaling, and tear down cleanly.

## Architecture
- **Flow:** User -> Internet-facing ALB (`recs-alb`, port `80`, 2 AZs) -> Target Group (`recs-tg`, `target-type ip`, `/health` on port `5000`) -> ECS Fargate Service (`recs-svc` in `recs-cluster`, `awsvpc`, `256` CPU / `512` MB, 2–4 tasks) -> CloudWatch Logs (`/ecs/recs-api`)
- **Container Registry:** Amazon ECR (`recs-api:v1`, `linux/amd64`)
- **Security Groups:** `recs-alb-sg` (TCP `80` from `0.0.0.0/0`), `recs-task-sg` (TCP `5000` only from `recs-alb-sg`)

## Run Locally
```bash
# Option 1: Python (Flask dev server on http://localhost:5000)
python -m venv .venv
source .venv/bin/activate   # PowerShell: .\.venv\Scripts\Activate.ps1
pip install -r app/requirements.txt
python app/app.py

# Option 2: Docker (Gunicorn on http://localhost:5000)
docker build -t recs-api:local app
docker run -d --name recs-local -p 5000:5000 recs-api:local
curl http://localhost:5000/health
docker rm -f recs-local
```

## Deploy to AWS (Git Bash / Linux / macOS)
Prerequisites: AWS CLI configured (`aws sts get-caller-identity` succeeds) and Docker Desktop running.  
*(Note: [scripts/env.sh](scripts/env.sh) defaults `REGION` to `ap-southeast-2`; override with `REGION=ap-south-1 ./scripts/...` if `ap-south-1` is permitted by your account.)*

```bash
cd scripts
./01_build_push.sh v1      # Create ECR repo, build linux/amd64 image, push v1
./02_network_alb.sh        # Create log group, ecsTaskExecutionRole, SGs, target group, ALB
./03_ecs_deploy.sh         # Register task definition, create cluster & Fargate service (2 tasks)
./06_evidence.sh healthy   # Capture healthy baseline evidence
```

## Case Study Experiments (Failure Injection & Autoscaling)
Wait 60–90 seconds after every `break` or `fix` before capturing evidence.
```bash
cd scripts
./04_break_fix.sh break A && sleep 75 && ./06_evidence.sh failureA && ./04_break_fix.sh fix A && sleep 75 && ./06_evidence.sh fixedA
./04_break_fix.sh break B && sleep 75 && ./06_evidence.sh failureB && ./04_break_fix.sh fix B && sleep 75 && ./06_evidence.sh fixedB
./04_break_fix.sh break C && sleep 75 && ./06_evidence.sh failureC && ./04_break_fix.sh fix C && sleep 75 && ./06_evidence.sh fixedC

./05_autoscale.sh setup    # Min 2, Max 4, 50% CPU target tracking
./05_autoscale.sh load     # Generate CPU load on /cpu?seconds=3
./06_evidence.sh autoscaled
```

## Clean Up (Stops All Charges)
```bash
cd scripts
./99_cleanup.sh
```
Verify afterward that no ALB, target group, ECS cluster, ECR repository, CloudWatch log group, or `recs-*` security groups remain.

## Documentation & Evidence
- Full Technical Report: [docs/report.md](docs/report.md)
- Failure Troubleshooting Table: [docs/troubleshooting.md](docs/troubleshooting.md)
- Command & Output Log: [docs/command-log.md](docs/command-log.md)
- Evidence Outputs: `docs/evidence/`
- Console Screenshot Checklist (14 items): [docs/EVIDENCE_CHECKLIST.md](docs/EVIDENCE_CHECKLIST.md) (save in `docs/screenshots/`)
