# Case Study 39 — Amazon ECS Fargate Service Unhealthy Behind an Application Load Balancer

**Application:** ShopSense (Product Recommendation Microservice)  
**Repository:** https://github.com/ni18ki03ta06/ecs-case39-shopsense  
**Deployment Region:** `ap-southeast-2` *(Organization SCP `p-6p3c5cvt` blocked `ap-south-1` on account `630584541306`; scripts default to `ap-southeast-2` and can target `ap-south-1` via `REGION=ap-south-1`)*

---

## 1. Introduction and Problem Statement

In containerized cloud architectures, running an Amazon ECS service behind an Application Load Balancer (ALB) decouples clients from ephemeral container IP addresses and enables zero-downtime deployments and horizontal scaling. However, a common operational failure in ECS Fargate deployments is the **"ECS service unhealthy behind load balancer" replacement loop**:

1. ECS starts a Fargate task and registers its ENI IP address in the ALB Target Group (`target-type ip`).
2. The ALB health checker (`ELB-HealthChecker/2.0`) fails to receive a `200 OK` response within the configured threshold.
3. The target transitions to `unhealthy`, triggering ECS (`ServiceSchedulerInitiated`) to stop the task, deregister it, and launch a replacement task—repeating indefinitely while draining CPU, logs, and availability.
4. Worse, when **all** targets in a target group become unhealthy, the ALB enters **fail-open** mode and may still return `HTTP 200` on client routes (when the underlying app port is reachable), masking the outage if operators only check a browser instead of `describe-target-health` and CloudWatch metrics.

**Project Goal:** Build and containerize **ShopSense** (Flask + Gunicorn), deploy it on ECS Fargate behind an internet-facing ALB across two Availability Zones, deliberately inject and diagnose three canonical health-check failures (wrong path, wrong port, blocked security group), validate CPU target-tracking autoscaling (2–4 tasks), collect CLI/CloudWatch evidence, and clean up all billable resources.

---

## 2. Architecture

```mermaid
flowchart LR
    User["Client / curl / Browser"] -->|"HTTP :80"| ALB["Application Load Balancer (recs-alb)"]
    subgraph VPC["Default VPC (vpc-0c4c37bc8222f0003)"]
        ALBSG["SG: recs-alb-sg (Inbound 80 from 0.0.0.0/0)"] -.->|"Attached to"| ALB
        ALB -->|"Listener :80 -> Forward"| TG["Target Group (recs-tg, target-type: ip, /health :5000)"]
        subgraph AZ1["AZ: ap-southeast-2a (subnet-0c42fadf6c951b71e)"]
            T1["Fargate Task ENI (:5000) Flask + Gunicorn"]
        end
        subgraph AZ2["AZ: ap-southeast-2b (subnet-0f4ae7e891545accd)"]
            T2["Fargate Task ENI (:5000) Flask + Gunicorn"]
        end
        TASKSG["SG: recs-task-sg (Inbound 5000 ONLY from recs-alb-sg)"] -.->|"Attached to"| T1
        TASKSG -.->|"Attached to"| T2
        TG -->|"Traffic + ELB-HealthChecker/2.0"| T1
        TG -->|"Traffic + ELB-HealthChecker/2.0"| T2
    end
    T1 -->|"awslogs driver"| CW["CloudWatch Logs (/ecs/recs-api)"]
    T2 -->|"awslogs driver"| CW
    ECR["Amazon ECR (recs-api:v1)"] -->|"Image pull (ecsTaskExecutionRole)"| T1
    ECR -->|"Image pull (ecsTaskExecutionRole)"| T2
    AS["Application Auto Scaling (min 2, max 4, 50% CPU)"] -->|"Adjusts desiredCount"| SVC["ECS Service (recs-svc on recs-cluster)"]
    CWMON["CloudWatch Alarms (AlarmHigh / AlarmLow)"] --> AS
```

### Troubleshooting Flowchart (ALB Health Check Failures)

```mermaid
flowchart TD
    S["ECS tasks restarting / Target unhealthy"] --> Q1{"Check describe-target-health Reason"}
    Q1 -->|"Target.ResponseCodeMismatch (e.g. 404)"| C1["Check Target Group HealthCheckPath & container logs"]
    C1 --> F1["Fix path (/health) or app route, verify 200 OK"]
    Q1 -->|"Target.Timeout (Request timed out)"| Q2{"Check describe-target-groups HealthCheckPort"}
    Q2 -->|"Port != containerPort (e.g. 8080)"| F2["Fix HealthCheckPort to traffic-port (5000)"]
    Q2 -->|"Port == traffic-port (5000)"| Q3{"Does curl to ALB / also time out (HTTP 000 / 504)?"}
    Q3 -->|"Yes, no ELB-HealthChecker logs in /ecs/recs-api"| F3["Check task SG inbound rule (allow TCP 5000 from ALB SG) & app bind 0.0.0.0"]
    Q3 -->|"No, health endpoint slow"| F4["Increase HealthCheckTimeoutSeconds or HealthCheckGracePeriodSeconds"]
```

---

## 3. Tools and Configuration

### 3.1 Application & Container (`app/`)
- **ShopSense (`app/app.py`):** Flask 3.0.3 + Gunicorn 22.0.0 (`-w 2 --threads 4 --access-logfile -`) listening on `0.0.0.0:5000`.
  - Routes: `/` (modern responsive UI with light/dark theme, live task metadata bar, category/tag search, content-based recommendation engine, and 20-request Load Balancer demo), `/health` (`200 {"status":"ok","uptime_seconds":n}`), `/api/info` (queries `ECS_CONTAINER_METADATA_URI_V4 + "/task"` with `1.5s` timeout), `/api/products`, `/api/recommend?product_id=N`, `/cpu?seconds=n` (capped at `5s` for CPU load testing). Adds `X-Served-By: <task_id>` response header.
- **Dockerfile (`app/Dockerfile`):** `python:3.12-slim` base, installs `requirements.txt` first for Docker layer caching, copies `app.py`, `templates/`, and `static/`, exposes `5000`, built with `--platform linux/amd64`.

### 3.2 ECS Task Definition (`infra/taskdef.template.json`)
| Field | Value | Purpose |
|---|---|---|
| `family` | `recs-api` | Logical task definition name; revisions increment (`recs-api:1`, `recs-api:2`). |
| `networkMode` | `awsvpc` | Gives each task its own Elastic Network Interface (ENI) and private VPC IP (required by Fargate). |
| `requiresCompatibilities` | `["FARGATE"]` | Validates all settings against AWS Fargate serverless launch requirements. |
| `cpu` / `memory` | `"256"` / `"512"` | Minimal 0.25 vCPU and 512 MiB RAM allocation to minimize lab cost. |
| `executionRoleArn` | `arn:aws:iam::<ACCOUNT_ID>:role/ecsTaskExecutionRole` | Allows the ECS agent to pull images from ECR and stream container logs to CloudWatch Logs (`AmazonECSTaskExecutionRolePolicy`). |
| `containerDefinitions[0].name` | `recs-api` | Container identifier referenced by the ECS service load-balancer mapping. |
| `image` | `<ACCOUNT_ID>.dkr.ecr.<REGION>.amazonaws.com/recs-api:v1` | Pushed `linux/amd64` image in Amazon ECR. |
| `essential` | `true` | Marks the task as stopped if this container exits. |
| `portMappings` | `[{"containerPort": 5000, "protocol": "tcp"}]` | Exposes Gunicorn port `5000` on the task ENI (host port equals container port in `awsvpc`). |
| `environment` | `APP_ENV=demo`, `APP_VERSION=v1` | Runtime metadata surfaced by `/api/info` and the UI footer/status bar. |
| `logConfiguration` | `awslogs` (`/ecs/recs-api`, stream prefix `ecs`) | Streams stdout/stderr (Gunicorn access & worker logs) to CloudWatch Logs with 7-day retention. |

### 3.3 Networking, Security Groups, Target Group & ALB (`scripts/02_network_alb.sh`)
- **Security Group `recs-alb-sg` (`sg-0f498cdacc4844942`):** Inbound TCP `80` from `0.0.0.0/0` so internet clients reach the ALB.
- **Security Group `recs-task-sg` (`sg-091ff2a22c63cd695`):** Least-privilege inbound TCP `5000` **only** from `recs-alb-sg` (blocks direct public access to task public IPs).
- **Target Group `recs-tg`:** `HTTP` port `5000`, `target-type ip` (required for `awsvpc` tasks), health-check path `/health`, port `traffic-port`, interval `15s`, timeout `5s`, `healthy-threshold-count 2`, `unhealthy-threshold-count 2`.
- **ALB `recs-alb`:** Internet-facing Application Load Balancer spanning two subnets in separate AZs (`subnet-0c42fadf6c951b71e` in `ap-southeast-2a`, `subnet-0f4ae7e891545accd` in `ap-southeast-2b`), HTTP port `80` listener forwarding to `recs-tg`.
- **ECS Service `recs-svc` (`scripts/03_ecs_deploy.sh`):** Desired count `2`, `FARGATE`, `assignPublicIp=ENABLED` (pulls ECR image over IGW without NAT Gateway cost), `healthCheckGracePeriodSeconds=30`.

### 3.4 Autoscaling Policy (`infra/scaling.json` & `scripts/05_autoscale.sh`)
```json
{
  "TargetValue": 50.0,
  "PredefinedMetricSpecification": { "PredefinedMetricType": "ECSServiceAverageCPUUtilization" },
  "ScaleOutCooldown": 60,
  "ScaleInCooldown": 120
}
```
- **Target tracking:** Maintains average ECS service CPU near `50%` across `min-capacity 2` to `max-capacity 4`.
- **Cooldowns:** `ScaleOutCooldown=60s` prevents rapid consecutive scale-outs while new tasks boot; `ScaleInCooldown=120s` avoids flapping when burst traffic drops.

---

## 4. Implementation Steps (Phases A–D)

*(Full verbatim history is recorded in [docs/command-log.md](command-log.md).)*

### Phase 0 — Local & Docker Verification + GitHub Push
- Tested local Flask (`python app/app.py`) and Dockerized Gunicorn (`docker build -t recs-api:local app && docker run -d -p 5000:5000 recs-api:local`). All endpoints (`/`, `/static/*`, `/health`, `/api/info`, `/api/products`, `/api/recommend?product_id=1`, `product_id=999` returning `404`, `/cpu?seconds=0.5`) passed.
- Pushed repository to `https://github.com/ni18ki03ta06/ecs-case39-shopsense`.

### Phase A — Healthy Deployment
1. `./scripts/01_build_push.sh v1` -> Created ECR repo `recs-api` and pushed `630584541306.dkr.ecr.ap-southeast-2.amazonaws.com/recs-api:v1`.
2. `./scripts/02_network_alb.sh` -> Created `/ecs/recs-api`, `ecsTaskExecutionRole`, `recs-alb-sg`, `recs-task-sg`, `recs-tg`, and `recs-alb` (`http://recs-alb-2142972922.ap-southeast-2.elb.amazonaws.com`).
3. `./scripts/03_ecs_deploy.sh` -> Registered `recs-api:2`, created `recs-cluster` and `recs-svc` (`desired=2`). *(First run triggered creation of `AWSServiceRoleForECS` and required one retry after IAM propagation.)*
4. `./scripts/06_evidence.sh healthy` -> Saved `docs/evidence/20261201-133221-healthy.txt`: both targets (`172.31.7.252` in `ap-southeast-2a`, `172.31.40.116` in `ap-southeast-2b`) **`healthy`**, `HealthyHostCount=2.0`, `GET / -> HTTP 200`, `GET /health -> HTTP 200`.

### Phase B — Break, Diagnose, Fix (Cases A, B, C)
- Executed `./scripts/04_break_fix.sh break <A|B|C>`, waited 75s, captured `failure<X>` evidence via `./scripts/06_evidence.sh`, diagnosed using ECS events, target health, stopped tasks, container logs, and CloudWatch ALB metrics, then ran `./scripts/04_break_fix.sh fix <A|B|C>`, waited 75s, and captured `fixed<X>` evidence confirming `healthy` recovery.

### Phase C — Autoscaling
- Executed `./scripts/05_autoscale.sh setup` and `./scripts/05_autoscale.sh load` (6 rounds of 200 concurrent `/cpu?seconds=3` requests).
- Service scaled out from `2 -> 4` healthy tasks; captured `docs/evidence/20261201-150848-autoscaled.txt`.

---

## 5. Failure Analysis (Cases A, B, C)

| Failure Case | Injected Fault | Diagnostic Signals Observed | ALB Client Behavior | Resolution & Recovery Evidence |
|---|---|---|---|---|
| **A: Wrong Health-Check Path** | `--health-check-path /wrong` | `describe-target-health`: `Target.ResponseCodeMismatch` (`[404]`). Container logs: `ELB-HealthChecker/2.0` hitting `GET /wrong 404`. `describe-tasks`: `Task failed ELB health checks` (`ServiceSchedulerInitiated`). `HealthyHostCount` `2.0 -> 0.0`. | `GET / -> HTTP 200` (ALB fail-open when all targets unhealthy) | Restored `/health`; targets `172.31.0.100`, `172.31.37.249` returned `healthy` (`20261201-134616-fixedA.txt`). |
| **B: Wrong Health-Check Port** | `--health-check-port 8080` | `describe-target-health`: `HealthCheckPort="8080"`, `Target.Timeout` (`Request timed out`). `describe-target-groups`: `/health 8080`. Container logs: Gunicorn listening on `5000`, zero probe requests arriving, then `Handling signal: term`. `HealthyHostCount` `2.0 -> 0.0`, `UnHealthyHostCount` `0.0 -> 3.0`. | `GET / -> HTTP 200` (fail-open traffic still goes to `traffic-port` `5000`) | Restored `traffic-port` (`5000`); targets `172.31.5.46`, `172.31.37.194` returned `healthy` (`20261201-135745-fixedB.txt`). |
| **C: Security Group Blocks ALB** | Revoked TCP `5000` ingress from `recs-alb-sg` on `recs-task-sg` | `describe-target-health`: `HealthCheckPort="5000"`, `Target.Timeout` (`Request timed out`), even though `describe-target-groups` shows `/health traffic-port`. Zero probe logs in `/ecs/recs-api`. `HealthyHostCount` `2.0 -> 0.0`. | `GET / -> HTTP 000` (client traffic also dropped by `recs-task-sg`) | Re-authorized TCP `5000` from `recs-alb-sg`; targets `172.31.6.128`, `172.31.38.188` returned `healthy` (`20261201-141125-fixedC.txt`). |

---

## 6. Comparisons & Architecture Deep-Dive

### 6.1 `awsvpc` vs `bridge` Network Mode
**Important:** AWS Fargate supports **only `awsvpc`** network mode (`bridge`, `host`, and `none` are only available on EC2 launch type).

| Feature | `awsvpc` (Required on Fargate) | `bridge` (EC2 launch type only) |
|---|---|---|
| **Network interface** | Dedicated Elastic Network Interface (ENI) and private VPC IP per task. | Shares the underlying EC2 host ENI via Docker virtual bridge (`docker0`). |
| **Port mapping** | `hostPort` must match `containerPort` (no dynamic host port mapping needed). | Supports dynamic port mapping (`hostPort: 0`) to run multiple tasks on the same port per EC2 host. |
| **Security groups** | Task-level security group (`recs-task-sg`) attached directly to each task ENI. | Security group applies at the EC2 host instance level, shared by all containers on that host. |
| **ALB target type** | `ip` (`--target-type ip`), routing directly to task ENI IPs. | `instance` (`--target-type instance`), routing to EC2 instance ID + mapped host port. |
| **VPC Flow Logs & isolation** | Full per-task network isolation and per-ENI VPC Flow Logs. | Traffic from co-located containers shares one host IP. |

### 6.2 Why ECS Placement Strategies & Constraints Do Not Apply to Fargate — and What Really Causes Uneven Load
- **Placement strategies/constraints (`binpack`, `spread`, `distinctInstance`, `memberOf`)** control how ECS schedules tasks onto **EC2 container instances** you manage. In **Fargate**, AWS abstracts away the underlying compute hosts entirely—each task runs in its own isolated microVM/ENI—so ECS rejects or ignores EC2 placement strategies/constraints on Fargate services. Fargate automatically spreads tasks across the Availability Zones listed in `awsvpcConfiguration.subnets`.
- **What actually causes uneven load on Fargate behind an ALB:**
  1. **HTTP Keep-Alive / Connection Reuse:** Long-lived TCP connections from a single client or browser (or proxy) stick to the same backend target until the connection closes.
  2. **ALB Sticky Sessions (Target Group Stickiness):** Cookie-based stickiness pins clients to one task.
  3. **Imbalanced Task Distribution Across Subnets/AZs & Cross-Zone Load Balancing:** If tasks sit unevenly across AZs or cross-zone load balancing is disabled (note: ALB enables cross-zone load balancing by default at the ALB level, though target-group settings or zonal DNS affinity can skew traffic).
  4. **Slow Start / Newly Scaled Tasks:** Newly launched tasks receive fewer active pooled connections than older tasks unless ALB Slow Start or `least_outstanding_requests` routing is tuned.
  5. **Heterogeneous Request Cost:** CPU-heavy requests (like `/cpu?seconds=3`) monopolize a worker on one task while round-robin keeps sending requests equally unless switching from `round_robin` to `least_outstanding_requests`.

---

## 7. Autoscaling Results

- **Policy configured (`05_autoscale.sh setup`):** Target Tracking on `ECSServiceAverageCPUUtilization = 50.0%`, `min=2`, `max=4`, `ScaleOutCooldown=60s`, `ScaleInCooldown=120s`.
- **Observed CPU & Scaling Timeline (`09:21Z–09:38Z`):**
  - **Idle baseline (`09:21Z–09:28Z`):** `0.16% – 0.17%` average CPU (`desired=2, running=2`).
  - **Load onset (`09:29Z`):** `10.86%` avg (`64.37%` max).
  - **Sustained load (`09:30Z–09:34Z`):** `85.79%`, `93.98%`, `88.38%`, `81.75%`, `91.90%` average CPU (`100.0%` max).
  - **Alarm & scale-out:** `TargetTracking-service/recs-cluster/recs-svc-AlarmHigh-60c597f1-e4f6-4d11-ace7-87aef52dfb16` transitioned to `ALARM` (`3 datapoints [88.38, 93.98, 85.79] > 50.0`), triggering Application Auto Scaling (`Setting desired count to 4`).
  - **Post-scale steady state (`09:36Z–09:38Z`):** `desiredCount=4, runningCount=4`; all 4 targets (`172.31.6.128`, `172.31.0.68` in `ap-southeast-2a`; `172.31.38.188`, `172.31.40.122` in `ap-southeast-2b`) **`healthy`**; `HealthyHostCount Average=4.0`; `TargetResponseTime Average=4.42s–4.71s` during load.

---

## 8. Conclusion and Best Practices

This case study demonstrated end-to-end deployment, failure injection, systematic diagnosis, autoscaling, and cost-controlled teardown of a containerized Python microservice on ECS Fargate behind an ALB.

**Key Best Practices Learned:**
1. **Judge health by `describe-target-health`, never browser HTTP status alone:** ALB fail-open can mask target-group failures (`200 OK` on `/`) while ECS continuously kills and replaces tasks.
2. **Distinguish 4xx (`ResponseCodeMismatch`) from timeouts (`Target.Timeout`):** Check container logs first—if `ELB-HealthChecker/2.0` appears with `404`/`500`, fix the path/app; if zero probe logs appear, inspect `HealthCheckPort`, `0.0.0.0` binding, and security group ingress.
3. **Least-privilege task security groups:** Allow container port ingress **only** from the ALB security group (`--source-group`), never `0.0.0.0/0`.
4. **Always set `healthCheckGracePeriodSeconds`:** Give containers enough startup buffer before ECS acts on ALB health failures.
5. **Log to `awslogs` and tune autoscaling cooldowns:** Centralize Gunicorn stdout/stderr in CloudWatch Logs and pair target-tracking CPU policies with realistic scale-out/scale-in cooldowns (`60s`/`120s`).

---

## 9. Appendix

- **GitHub Repository:** https://github.com/ni18ki03ta06/ecs-case39-shopsense
- **Troubleshooting Summary Table:** [`docs/troubleshooting.md`](troubleshooting.md)
- **Full Command Log:** [`docs/command-log.md`](command-log.md)
- **Screenshot Checklist:** [`docs/EVIDENCE_CHECKLIST.md`](EVIDENCE_CHECKLIST.md)
- **Collected Evidence Files (`docs/evidence/`):**
  - [`20261201-133221-healthy.txt`](evidence/20261201-133221-healthy.txt) — Phase A baseline healthy deployment
  - [`20261201-133714-failureA.txt`](evidence/20261201-133714-failureA.txt) — Failure A (`Target.ResponseCodeMismatch`, `[404]`)
  - [`20261201-134616-fixedA.txt`](evidence/20261201-134616-fixedA.txt) — Recovery after Fix A
  - [`20261201-135204-failureB.txt`](evidence/20261201-135204-failureB.txt) — Failure B (`HealthCheckPort=8080`, `Target.Timeout`)
  - [`20261201-135745-fixedB.txt`](evidence/20261201-135745-fixedB.txt) — Recovery after Fix B
  - [`20261201-140339-failureC.txt`](evidence/20261201-140339-failureC.txt) — Failure C (SG blocks ALB, `Target.Timeout` + `GET / HTTP 000`)
  - [`20261201-141125-fixedC.txt`](evidence/20261201-141125-fixedC.txt) — Recovery after Fix C
  - [`20261201-150848-autoscaled.txt`](evidence/20261201-150848-autoscaled.txt) — Phase C autoscaled to 4 healthy tasks
