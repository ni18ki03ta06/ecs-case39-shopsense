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
