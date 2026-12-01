const $ = (id) => document.getElementById(id);
const CATS = ["All", "Audio", "Wearables", "Computers", "Gaming", "Lifestyle"];
let category = "", query = "", timer;

const inr = (n) => "₹" + n.toLocaleString("en-IN");
const esc = (s) => String(s).replace(/[&<>"']/g, (c) => ({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));

function card(p, withBtn = true) {
  const because = p.because || [];
  const tags = p.tags
    .map((t) => `<span class="tag ${because.includes(t) ? "hit" : ""}">${esc(t)}</span>`)
    .join("");
  return `<div class="card">
    <div class="icon">${p.icon}</div>
    <div class="name">${esc(p.name)}</div><div class="cat">${esc(p.category)}</div>
    <div class="meta"><span class="price">${inr(p.price)}</span><span class="rate">★ ${p.rating}</span></div>
    <div class="tags">${tags}</div>
    ${withBtn ? `<button onclick="recommend(${p.id})">Show similar</button>` : ""}
  </div>`;
}

async function loadProducts() {
  const url = `/api/products?category=${encodeURIComponent(category)}&q=${encodeURIComponent(query)}`;
  const data = await (await fetch(url)).json();
  $("grid").innerHTML = data.items.length ? data.items.map((p) => card(p)).join("") : '<div class="empty">No products match your search.</div>';
  $("count").textContent = `${data.count} item${data.count === 1 ? "" : "s"}`;
  $("grid-title").textContent = category || "All products";
}

async function recommend(id) {
  const data = await (await fetch(`/api/recommend?product_id=${id}`)).json();
  $("rec-base").textContent = data.based_on;
  $("rec-grid").innerHTML = data.items.map((p) => card(p, false)).join("");
  $("rec-section").classList.remove("hidden");
  $("rec-section").scrollIntoView({ behavior: "smooth", block: "start" });
}

function fmtUp(s) { const m = Math.floor(s / 60); return m < 60 ? `${m}m ${s % 60}s` : `${Math.floor(m / 60)}h ${m % 60}m`; }

async function loadInfo() {
  try {
    const d = await (await fetch("/api/info")).json();
    $("s-task").textContent = d.task_id; $("s-az").textContent = d.availability_zone;
    $("s-run").textContent = d.running_on; $("s-up").textContent = fmtUp(d.uptime_seconds);
  } catch (e) { $("s-task").textContent = "unreachable"; }
}

async function lbTest() {
  const btn = $("lb-btn"); btn.disabled = true; btn.textContent = "Testing…";
  const counts = {};
  for (let i = 0; i < 20; i++) {
    try { const d = await (await fetch("/api/info", { cache: "no-store" })).json(); counts[d.task_id] = (counts[d.task_id] || 0) + 1; } catch (e) {}
  }
  $("lb-result").innerHTML = Object.entries(counts).map(([t, c]) =>
    `<div class="bar"><span class="mono">${esc(t)}</span> · ${c}/20 requests<div class="track"><div class="fill" style="width:${c * 5}%"></div></div></div>`).join("")
    || '<div class="bar">No response</div>';
  btn.disabled = false; btn.textContent = "Run test again";
}

$("chips").innerHTML = CATS.map((c, i) => `<button class="chip ${i === 0 ? "active" : ""}" data-c="${c}">${c}</button>`).join("");
$("chips").addEventListener("click", (e) => {
  if (!e.target.dataset.c) return;
  category = e.target.dataset.c === "All" ? "" : e.target.dataset.c;
  document.querySelectorAll(".chip").forEach((c) => c.classList.toggle("active", c === e.target));
  loadProducts();
});
$("q").addEventListener("input", (e) => { clearTimeout(timer); timer = setTimeout(() => { query = e.target.value; loadProducts(); }, 250); });
$("lb-btn").addEventListener("click", lbTest);

loadProducts(); loadInfo(); setInterval(loadInfo, 15000);
