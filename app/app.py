"""ShopSense - Product Recommendation API (Case Study 39: ECS Fargate behind ALB)."""
import json
import os
import socket
import time
import urllib.request
from collections import Counter

from flask import Flask, jsonify, render_template, request

app = Flask(__name__)
START_TIME = time.time()
REQUEST_COUNT = Counter()

PRODUCTS = [
    {"id": 1, "name": "Aurora Wireless Headphones", "category": "Audio", "price": 4999, "rating": 4.6, "icon": "🎧", "tags": ["music", "travel", "wireless"]},
    {"id": 2, "name": "Pulse Bluetooth Speaker", "category": "Audio", "price": 2999, "rating": 4.4, "icon": "🔊", "tags": ["music", "party", "wireless"]},
    {"id": 3, "name": "Nova Smart Watch", "category": "Wearables", "price": 6999, "rating": 4.5, "icon": "⌚", "tags": ["fitness", "travel", "wireless"]},
    {"id": 4, "name": "FitBand Pro Tracker", "category": "Wearables", "price": 2499, "rating": 4.2, "icon": "💪", "tags": ["fitness", "health"]},
    {"id": 5, "name": "Zenith Ultrabook 14", "category": "Computers", "price": 64999, "rating": 4.7, "icon": "💻", "tags": ["work", "study", "travel"]},
    {"id": 6, "name": "Forge Mechanical Keyboard", "category": "Computers", "price": 3999, "rating": 4.5, "icon": "⌨️", "tags": ["work", "gaming", "study"]},
    {"id": 7, "name": "Glide Ergonomic Mouse", "category": "Computers", "price": 1499, "rating": 4.3, "icon": "🖱️", "tags": ["work", "gaming", "study"]},
    {"id": 8, "name": "Lumen 4K Webcam", "category": "Computers", "price": 3499, "rating": 4.1, "icon": "📷", "tags": ["work", "study", "streaming"]},
    {"id": 9, "name": "Vertex Gaming Controller", "category": "Gaming", "price": 2799, "rating": 4.6, "icon": "🎮", "tags": ["gaming", "wireless", "party"]},
    {"id": 10, "name": "Echo Studio Microphone", "category": "Audio", "price": 5499, "rating": 4.5, "icon": "🎙️", "tags": ["music", "streaming", "work"]},
    {"id": 11, "name": "Atlas Travel Backpack", "category": "Lifestyle", "price": 2199, "rating": 4.4, "icon": "🎒", "tags": ["travel", "study", "work"]},
    {"id": 12, "name": "Spark Power Bank 20000mAh", "category": "Lifestyle", "price": 1799, "rating": 4.3, "icon": "🔋", "tags": ["travel", "wireless", "work"]},
]


def task_info():
    """Return ECS Fargate task metadata if available, else local fallback."""
    info = {"task_id": socket.gethostname(), "availability_zone": "local", "running_on": "local"}
    uri = os.getenv("ECS_CONTAINER_METADATA_URI_V4")
    if uri:
        info["running_on"] = "AWS ECS Fargate"
        try:
            with urllib.request.urlopen(uri + "/task", timeout=1.5) as r:
                data = json.loads(r.read())
            info["task_id"] = data["TaskARN"].split("/")[-1][:12]
            info["availability_zone"] = data.get("AvailabilityZone", "unknown")
        except Exception:
            pass
    return info


TASK = task_info()


@app.before_request
def count_requests():
    if request.path.startswith("/api") or request.path == "/":
        REQUEST_COUNT["total"] += 1


@app.after_request
def add_headers(resp):
    resp.headers["X-Served-By"] = TASK["task_id"]
    return resp


@app.get("/")
def home():
    return render_template("index.html", env=os.getenv("APP_ENV", "dev"))


@app.get("/health")
def health():
    return jsonify(status="ok", uptime_seconds=int(time.time() - START_TIME)), 200


@app.get("/api/info")
def info():
    return jsonify(
        service="shopsense-recommendation-api",
        version=os.getenv("APP_VERSION", "v1"),
        environment=os.getenv("APP_ENV", "dev"),
        task_id=TASK["task_id"],
        availability_zone=TASK["availability_zone"],
        running_on=TASK["running_on"],
        uptime_seconds=int(time.time() - START_TIME),
        requests_served=REQUEST_COUNT["total"],
    )


@app.get("/api/products")
def products():
    cat = request.args.get("category", "").strip()
    q = request.args.get("q", "").strip().lower()
    items = [
        p for p in PRODUCTS
        if (not cat or p["category"].lower() == cat.lower())
        and (not q or q in p["name"].lower() or q in " ".join(p["tags"]))
    ]
    return jsonify(count=len(items), items=items)


@app.get("/api/recommend")
def recommend():
    """Content-based recommendation: shared tags weighted by rating."""
    pid = request.args.get("product_id", type=int)
    base = next((p for p in PRODUCTS if p["id"] == pid), None)
    if not base:
        return jsonify(error="product not found"), 404
    scored = []
    for p in PRODUCTS:
        if p["id"] == base["id"]:
            continue
        shared = sorted(set(p["tags"]) & set(base["tags"]))
        score = len(shared) * 2 + p["rating"] + (1 if p["category"] == base["category"] else 0)
        if shared or p["category"] == base["category"]:
            scored.append({**p, "score": round(score, 2), "because": shared})
    scored.sort(key=lambda x: x["score"], reverse=True)
    return jsonify(based_on=base["name"], items=scored[:4])


@app.get("/cpu")
def cpu():
    """Busy loop used only for the autoscaling demo."""
    seconds = min(request.args.get("seconds", default=2, type=float), 5)
    end = time.time() + seconds
    while time.time() < end:
        pass
    return jsonify(load="done", seconds=seconds, task_id=TASK["task_id"])


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=int(os.getenv("PORT", "5000")))
