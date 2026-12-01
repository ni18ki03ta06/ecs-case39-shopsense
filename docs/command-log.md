# Command Log

All commands run and key outputs recorded phase by phase.

---

## Phase 0 (Step a) - Local Flask & Docker Verification

### 1. Check installed CLI tools
```powershell
python --version; docker --version; git --version; gh --version; aws --version
```
Key output:
- `Python 3.12.7`
- `Docker version 29.9.3, build 5457199`
- `git version 2.46.0.windows.1`
- `gh`: not installed
- `aws`: failed inside sandbox (`Illegal System DLL Relocation`); will run outside sandbox when needed

### 2. Create virtual environment & install dependencies
```powershell
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r app\requirements.txt
```
Key output: Installed `flask==3.0.3`, `gunicorn==22.0.0` (and dependencies) into `.venv` (added `.venv/` to `.gitignore`).

### 3. Test local Flask app routes
```powershell
$p = Start-Process -FilePath ".\.venv\Scripts\python.exe" -ArgumentList "app\app.py" -PassThru -WindowStyle Hidden
Start-Sleep -Seconds 2
curl.exe -s -o NUL -w "GET / -> HTTP %{http_code}`n" http://127.0.0.1:5000/
curl.exe -i -s http://127.0.0.1:5000/health
curl.exe -s http://127.0.0.1:5000/api/info
curl.exe -s "http://127.0.0.1:5000/api/products?category=Audio&q=wireless"
curl.exe -s "http://127.0.0.1:5000/api/recommend?product_id=1"
curl.exe -i -s "http://127.0.0.1:5000/api/recommend?product_id=999"
curl.exe -s "http://127.0.0.1:5000/cpu?seconds=0.5"
Stop-Process -Id $p.Id -Force
```
Key output:
- `GET /` -> `HTTP 200`
- `GET /health` -> `HTTP 200`, `{"status":"ok","uptime_seconds":1}`, header `X-Served-By: AsusTuf`
- `GET /api/info` -> `{"availability_zone":"local","environment":"dev","requests_served":2,"running_on":"local","service":"shopsense-recommendation-api","task_id":"AsusTuf","uptime_seconds":1,"version":"v1"}`
- `GET /api/products?category=Audio&q=wireless` -> `{"count":2,...}` (Aurora Wireless Headphones, Pulse Bluetooth Speaker)
- `GET /api/recommend?product_id=1` -> `200`, top 4 recommendations returned
- `GET /api/recommend?product_id=999` -> `HTTP 404`, `{"error":"product not found"}`
- `GET /cpu?seconds=0.5` -> `{"load":"done","seconds":0.5,"task_id":"AsusTuf"}`

### 4. Build local Docker image
```powershell
docker build -t recs-api:local app
```
Key output:
- Built `recs-api:local` (`python:3.12-slim`, Flask + Gunicorn, `EXPOSE 5000`).

### 5. Run Docker container and test all routes
```powershell
docker run -d --name recs-local -p 5000:5000 recs-api:local
curl.exe -s -o NUL -w "HTTP %{http_code}`n" http://127.0.0.1:5000/
curl.exe -s -o NUL -w "HTTP %{http_code}`n" http://127.0.0.1:5000/static/style.css
curl.exe -s -o NUL -w "HTTP %{http_code}`n" http://127.0.0.1:5000/static/app.js
curl.exe -i -s http://127.0.0.1:5000/health
curl.exe -s http://127.0.0.1:5000/api/info
curl.exe -s "http://127.0.0.1:5000/api/products?category=Audio&q=wireless"
curl.exe -s "http://127.0.0.1:5000/api/recommend?product_id=1"
curl.exe -i -s "http://127.0.0.1:5000/api/recommend?product_id=999"
curl.exe -s "http://127.0.0.1:5000/cpu?seconds=0.5"
docker logs recs-local
docker rm -f recs-local
```
Key output:
- Gunicorn 22.0.0 (`gthread`, 2 workers, 4 threads) booted on `0.0.0.0:5000`.
- `GET /`, `GET /static/style.css`, `GET /static/app.js` -> `HTTP 200`
- `GET /health` -> `HTTP 200`, `{"status":"ok","uptime_seconds":2}`, `X-Served-By: 6ddb3d0978a0`
- `GET /api/info` -> `HTTP 200`, `service: shopsense-recommendation-api`, `task_id: 6ddb3d0978a0`, `running_on: local`
- `GET /api/products?category=Audio&q=wireless` -> `HTTP 200`, `count: 2`
- `GET /api/recommend?product_id=1` -> `HTTP 200`, 4 scored recommendations
- `GET /api/recommend?product_id=999` -> `HTTP 404`, `{"error":"product not found"}`
- `GET /cpu?seconds=0.5` -> `HTTP 200`, `{"load":"done","seconds":0.5,"task_id":"6ddb3d0978a0"}`
- Container removed cleanly (`recs-local`).

---

## Phase 0 (Step b) - Git Initialization & Commit

### 1. Initialize git repository and commit initial project files
```powershell
git init -b main
git add .
git commit -m "Initial commit: ShopSense app, infra templates, scripts, and checklist"
```
Key output:
- Committed 22 files (`1c2df75`), added `origin` (`https://github.com/ni18ki03ta06/ecs-case39-shopsense.git`), and pushed `main`.

---

## Phase A - Healthy Deployment (`ap-southeast-2`, SCP-allowed region)

### 1. Build and push Docker image to ECR (`01_build_push.sh v1`)
```bash
./scripts/01_build_push.sh v1
```
Key output:
- `Login Succeeded`
- Built `recs-api:v1` (`--platform linux/amd64`)
- `v1: digest: sha256:6039cdcdc28c24ce78b8221998aa4afa83e86bbbed58c3e8621919ac6fc225dc size: 856`
- `Pushed 630584541306.dkr.ecr.ap-southeast-2.amazonaws.com/recs-api:v1`

### 2. Create CloudWatch Log Group, IAM role, Security Groups, Target Group, ALB (`02_network_alb.sh`)
```bash
./scripts/02_network_alb.sh
```
Key output:
- `ALB ready: http://recs-alb-2142972922.ap-southeast-2.elb.amazonaws.com`

### 3. Register task definition, create ECS cluster & service (`03_ecs_deploy.sh`)
```bash
./scripts/03_ecs_deploy.sh
```
Key output:
- Initial attempt failed on `CreateService` because `AWSServiceRoleForECS` was still propagating (`07:52:57Z`); re-ran `./scripts/03_ecs_deploy.sh`.
- Registered `arn:aws:ecs:ap-southeast-2:630584541306:task-definition/recs-api:2`
- Created `recs-cluster` and `recs-svc` (desired 2, Fargate, `awsvpc`).
- Both targets healthy: `172.31.7.252` (`ap-southeast-2a`), `172.31.40.116` (`ap-southeast-2b`).

### 4. Collect healthy baseline evidence & verify ALB endpoints (`06_evidence.sh healthy`)
```bash
./scripts/06_evidence.sh healthy
curl.exe -s -i "http://recs-alb-2142972922.ap-southeast-2.elb.amazonaws.com/health"
curl.exe -s "http://recs-alb-2142972922.ap-southeast-2.elb.amazonaws.com/api/info"
```
Key output:
- Evidence saved: `docs/evidence/20261201-133221-healthy.txt`
- `GET / -> HTTP 200`, `GET /health -> HTTP 200` (`{"status":"ok","uptime_seconds":349}`, `X-Served-By: 5756afeaa861`)
- `GET /api/info` -> `running_on: "AWS ECS Fargate"`, `availability_zone: "ap-southeast-2b"`, `task_id: "4a0b1c7bc941"`
- CloudWatch: `HealthyHostCount=2.0`, `UnHealthyHostCount=0.0`, `TargetResponseTime=0.00142s`

---

## Phase B - Failure Injection, Diagnosis & Fix

### Failure A: Wrong Health-Check Path (`/wrong`)
```bash
./scripts/04_break_fix.sh break A
./scripts/06_evidence.sh failureA
```
Key output:
- Evidence saved: `docs/evidence/20261201-133714-failureA.txt`
- `describe-target-health`: `unhealthy` (`Target.ResponseCodeMismatch`, `[404]`)
- `describe-tasks`: `ServiceSchedulerInitiated`, `Task failed ELB health checks`
- Container logs: `GET /wrong HTTP/1.1 404` from `ELB-HealthChecker/2.0`
- CloudWatch: `HealthyHostCount` `2.0 -> 0.0`, `UnHealthyHostCount` `0.0 -> 2.0`
- `GET / -> HTTP 200` (demonstrates ALB fail-open when all targets are unhealthy)

```bash
./scripts/04_break_fix.sh fix A
./scripts/06_evidence.sh fixedA
```
Key output:
- Evidence saved: `docs/evidence/20261201-134616-fixedA.txt`
- `172.31.0.100` (`ap-southeast-2a`) and `172.31.37.249` (`ap-southeast-2b`) both `healthy`
- `HealthyHostCount` recovered `0.0 -> 2.0`, `UnHealthyHostCount` `2.0 -> 0.0`
- Container logs: `GET /health HTTP/1.1 200` from `ELB-HealthChecker/2.0`

### Failure B: Wrong Health-Check Port (`8080`)
```bash
./scripts/04_break_fix.sh break B
./scripts/06_evidence.sh failureB
```
Key output:
- Evidence saved: `docs/evidence/20261201-135204-failureB.txt`
- `describe-target-health`: `HealthCheckPort="8080"`, `unhealthy`, `Target.Timeout` (`Request timed out`)
- `describe-services`: `is unhealthy ... due to (reason Request timed out)`
- Container logs: zero `ELB-HealthChecker/2.0` hits after break; Gunicorn `Handling signal: term` on task stop
- CloudWatch: `HealthyHostCount` `2.0 -> 0.0`, `UnHealthyHostCount` `0.0 -> 3.0`

```bash
./scripts/04_break_fix.sh fix B
./scripts/06_evidence.sh fixedB
```
Key output:
- Evidence saved: `docs/evidence/20261201-135745-fixedB.txt`
- `172.31.5.46` (`ap-southeast-2a`) and `172.31.37.194` (`ap-southeast-2b`) both `healthy` (`HealthCheckPort="5000"`)
- `HealthyHostCount=2.0`, `UnHealthyHostCount=0.0`
- Container logs: `GET /health HTTP/1.1 200` from `ELB-HealthChecker/2.0`

### Failure C: Security Group Blocks ALB (`recs-task-sg`)
```bash
./scripts/04_break_fix.sh break C
./scripts/06_evidence.sh failureC
```
Key output:
- Evidence saved: `docs/evidence/20261201-140339-failureC.txt`
- `describe-target-health`: `HealthCheckPort="5000"`, `unhealthy`, `Target.Timeout` (`Request timed out`)
- `describe-target-groups`: `/health traffic-port 15 5` (valid target group config, proving network block)
- Container logs: Gunicorn listening on `0.0.0.0:5000`, zero `ELB-HealthChecker/2.0` requests after `08:31:52Z`
- CloudWatch: `HealthyHostCount` `2.0 -> 0.0`, `UnHealthyHostCount` `0.0 -> 2.0`
- `GET / -> HTTP 000` (client traffic also blocked at task SG)

```bash
./scripts/04_break_fix.sh fix C
./scripts/06_evidence.sh fixedC
```
Key output:
- Evidence saved: `docs/evidence/20261201-141125-fixedC.txt`
- `172.31.6.128` (`ap-southeast-2a`) and `172.31.38.188` (`ap-southeast-2b`) both `healthy`
- `HealthyHostCount` recovered `1.0 -> 2.0`, `UnHealthyHostCount` `2.0 -> 0.0`
- `GET / -> HTTP 200`, `GET /health -> HTTP 200`

---

## Phase C - Autoscaling

### 1. Register scalable target & target-tracking policy (`05_autoscale.sh setup`)
```bash
./scripts/05_autoscale.sh setup
```
Key output:
- `ScalableTargetARN`: `arn:aws:application-autoscaling:ap-southeast-2:630584541306:scalable-target/0ec538db1afc50044b51a83eb52621547e87` (`min=2`, `max=4`)
- `PolicyARN`: `.../policyName/cpu50` (Target `50%` `ECSServiceAverageCPUUtilization`, `ScaleOutCooldown=60`, `ScaleInCooldown=120`)
- CloudWatch alarms created: `TargetTracking-service/recs-cluster/recs-svc-AlarmHigh-60c597f1-e4f6-4d11-ace7-87aef52dfb16` and `AlarmLow-b38a23a3-e09f-4339-a338-b7136644259a`

### 2. Generate CPU load & record scaling (`05_autoscale.sh load` + `06_evidence.sh autoscaled`)
```bash
./scripts/05_autoscale.sh load
aws ecs describe-services --region ap-southeast-2 --cluster recs-cluster --services recs-svc --query "services[0].[desiredCount,runningCount]" --output text
aws cloudwatch describe-alarms --region ap-southeast-2 --alarm-name-prefix "TargetTracking-service/recs-cluster/recs-svc" --query "MetricAlarms[].[AlarmName,StateValue,StateReason]" --output text
aws application-autoscaling describe-scaling-activities --region ap-southeast-2 --service-namespace ecs --resource-id "service/recs-cluster/recs-svc" --query "ScalingActivities[0:5].[StartTime,StatusCode,Description]" --output text
./scripts/06_evidence.sh autoscaled
```
Key output:
- During the 6 load rounds (`09:29Z–09:34Z`): `desired=2, running=2` while 1-minute CloudWatch CPU datapoints accumulated (`85.79%`, `93.98%`, `88.38%`, `81.75%`, `91.90%` avg; `100%` max).
- High alarm entered `ALARM` (`3 datapoints [88.38, 93.98, 85.79] > 50.0`), scaling activity `Setting desired count to 4` fired, and service reached `desiredCount=4, runningCount=4`.
- Evidence saved: `docs/evidence/20261201-150848-autoscaled.txt`
- All 4 targets healthy across `ap-southeast-2a` and `ap-southeast-2b`; `HealthyHostCount Average=4.0`, `TargetResponseTime Average=4.42s–4.71s` during load.

---

## Phase D - Documentation
- Created `docs/report.md` (9 sections + architecture & troubleshooting Mermaid diagrams).
- Updated `README.md` with local run, AWS deploy, failure-injection, autoscaling, and cleanup instructions.
- Verified `docs/troubleshooting.md`, `docs/EVIDENCE_CHECKLIST.md`, and `docs/command-log.md` match observed outputs.

---

## Phase E - Cleanup & Verification

### 1. Run teardown script (`99_cleanup.sh`)
```bash
./scripts/99_cleanup.sh
```
Key output:
- Deregistered scalable target, scaled `recs-svc` to 0 and deleted service & `recs-cluster`
- Deleted `recs-alb` and `recs-tg`
- Deleted security groups `sg-091ff2a22c63cd695` (`recs-task-sg`) and `sg-0f498cdacc4844942` (`recs-alb-sg`) (`"Return": true`)
- Deleted ECR repository `recs-api` and CloudWatch log group `/ecs/recs-api`; removed `scripts/.state`

### 2. Verify zero project resources remain
```powershell
aws elbv2 describe-load-balancers --region ap-southeast-2 --query "LoadBalancers[?LoadBalancerName=='recs-alb'].LoadBalancerName" --output json
aws elbv2 describe-target-groups --region ap-southeast-2 --query "TargetGroups[?TargetGroupName=='recs-tg'].TargetGroupName" --output json
aws ecs list-clusters --region ap-southeast-2 --output json
aws ecr describe-repositories --region ap-southeast-2 --query "repositories[?repositoryName=='recs-api'].repositoryName" --output json
aws logs describe-log-groups --region ap-southeast-2 --log-group-name-prefix /ecs/recs-api --output json
aws ec2 describe-security-groups --region ap-southeast-2 --filters Name=group-name,Values=recs-alb-sg,recs-task-sg --query "SecurityGroups[].GroupName" --output json
aws application-autoscaling describe-scalable-targets --region ap-southeast-2 --service-namespace ecs --resource-ids service/recs-cluster/recs-svc --output json
```
Key output:
- ALB: `[]`
- Target Group: `[]`
- ECS Clusters: `{"clusterArns": []}`
- ECR Repositories: `[]`
- CloudWatch Log Groups: `{"logGroups": []}`
- Project Security Groups: `[]`
- Scalable Targets: `{"ScalableTargets": []}`
