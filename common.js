// Gemeinsame Helfer fuer alle Slot-Seiten (Datenbank, Formatierung, Kauf-Dialog, Partikel-Effekte)
(function (g) {
  "use strict";
  const SUPABASE_URL = "https://cqcvtmzhzjgisucfvvqh.supabase.co";
  const SUPABASE_KEY = "sb_publishable_K9YN75GHZ-Sh3093ajoeFg_EWyDTMzd";
  const db = supabase.createClient(SUPABASE_URL, SUPABASE_KEY, { auth: { lock: async (name, timeout, fn) => await fn() } });

  const $ = id => document.getElementById(id);
  const sleep = ms => new Promise(r => setTimeout(r, ms));
  const num = n => Number(n).toLocaleString("de-DE");
  const fmt = n => num(n) + " 💰";
  const signed = n => (n > 0 ? "+" : n < 0 ? "−" : "") + Math.abs(n).toLocaleString("de-DE");
  const cls = n => n > 0 ? "plus" : n < 0 ? "minus" : "";
  const START = 10000;

  // Anmeldung und Guthaben laden
  async function auth() {
    const { data: { session } } = await db.auth.getSession();
    if (!session) return { state: "none", message: 'Bitte zuerst im <a href="index.html">Menü</a> anmelden.' };
    const check = await db.auth.getUser();
    if (check.error || !check.data.user) {
      await db.auth.signOut();
      return { state: "invalid", message: 'Anmeldung ungültig. Bitte im <a href="index.html">Menü</a> neu anmelden.' };
    }
    const { data, error } = await db.from("profiles").select("money").eq("id", session.user.id).maybeSingle();
    if (error || !data) return { state: "error", message: error ? error.message : "Kein Profil gefunden." };
    return { state: "ok", balance: Number(data.money) };
  }

  // Grosse Gewinnanzeige: im Seitenpanel (am PC) und als Schild auf dem Feld (Handy)
  function WinFlag(host, panel) {
    if (!document.getElementById("cb-winflag-css")) {
      const st = document.createElement("style"); st.id = "cb-winflag-css";
      st.textContent = ".winflag{position:absolute;left:50%;top:6px;transform:translateX(-50%) scale(.6);z-index:20;pointer-events:none;opacity:0;transition:opacity .2s;padding:3px 16px;border-radius:999px;font:900 clamp(1.05rem,4vw,1.5rem) system-ui,sans-serif;color:#fff;letter-spacing:.5px;white-space:nowrap;background:rgba(10,120,65,.5);border:2px solid rgba(255,255,255,.55);box-shadow:0 2px 10px rgba(0,0,0,.25);text-shadow:0 2px 3px rgba(0,0,0,.8),0 0 8px rgba(0,0,0,.6)}" +
        ".winflag.show{opacity:.85;transform:translateX(-50%) scale(1)}" +
        ".winflag.pop{animation:wfpop .35s ease}" +
        "@keyframes wfpop{0%{transform:translateX(-50%) scale(1)}45%{transform:translateX(-50%) scale(1.28)}100%{transform:translateX(-50%) scale(1)}}" +
        ".winbox{border-radius:14px;padding:8px 10px 10px;margin-bottom:10px;text-align:center;background:linear-gradient(#17301f,#0b1a11);border:3px solid #35d07f;color:#6dffa8;box-shadow:inset 0 0 18px rgba(0,0,0,.5);font-family:system-ui,sans-serif}" +
        ".winbox small{display:block;font-weight:800;font-size:.72rem;letter-spacing:2px;color:#9fe9bd}" +
        ".winbox b{display:block;font-weight:900;font-size:2.1rem;line-height:1.15;font-variant-numeric:tabular-nums;text-shadow:0 0 14px rgba(80,255,150,.6)}" +
        ".winbox.on b{animation:wbpop .35s ease}.winbox.off b{opacity:.35}" +
        "@keyframes wbpop{45%{transform:scale(1.18)}}" +
        "";
      document.head.appendChild(st);
    }
    const el = document.createElement("div"); el.className = "winflag"; host.appendChild(el);
    let box = null, val = null;
    if (panel) { box = panel; box.className = "winbox off"; box.innerHTML = "<small>GEWINN</small><b>0 💰</b>"; val = box.querySelector("b"); }
    const fmtn = n => Number(n).toLocaleString("de-DE") + " 💰";
    return {
      set(amount) {
        el.textContent = "+" + fmtn(amount);
        el.classList.add("show"); el.classList.remove("pop"); void el.offsetWidth; el.classList.add("pop");
        if (box) { val.textContent = fmtn(amount); box.classList.remove("off", "on"); void box.offsetWidth; box.classList.add("on"); }
      },
      hide() { el.classList.remove("show", "pop"); if (box) { val.textContent = "0 💰"; box.classList.remove("on"); box.classList.add("off"); } }
    };
  }

  // Bestaetigungs-Dialog (z. B. fuer Kaeufe)
  let styled = false;
  function confirmBox(title, html, okText) {
    if (!styled) {
      const st = document.createElement("style");
      st.textContent =
        ".cb-bg{position:fixed;inset:0;background:rgba(0,0,0,.72);z-index:1000;display:flex;align-items:center;justify-content:center;padding:18px;animation:cbfade .2s}" +
        "@keyframes cbfade{from{opacity:0}}" +
        ".cb{background:#fff;color:#222;border-radius:18px;max-width:360px;width:100%;padding:22px;font:15px/1.5 system-ui,sans-serif;text-align:left;box-shadow:0 20px 60px rgba(0,0,0,.5)}" +
        ".cb h3{margin:0 0 8px;font-size:1.2rem}.cb .row{display:flex;gap:10px;margin-top:16px;justify-content:flex-end}" +
        ".cb button{font:700 1rem system-ui,sans-serif;border:0;border-radius:10px;padding:10px 18px;cursor:pointer}" +
        ".cb .ok{background:#16a34a;color:#fff}.cb .no{background:#e5e7eb;color:#222}" +
        ".cb button:focus-visible{outline:3px solid #2563eb;outline-offset:2px}" +
        ".snd-btn{font:600 1rem system-ui,sans-serif;background:rgba(255,255,255,.14);color:inherit;border:1px solid currentColor;border-radius:999px;padding:6px 12px;cursor:pointer;margin-left:6px}";
      document.head.appendChild(st); styled = true;
    }
    return new Promise(res => {
      const bg = document.createElement("div"); bg.className = "cb-bg";
      bg.innerHTML = '<div class="cb" role="dialog" aria-modal="true"><h3></h3><div class="body"></div><div class="row"><button class="no">Abbrechen</button><button class="ok"></button></div></div>';
      bg.querySelector("h3").textContent = title;
      bg.querySelector(".body").innerHTML = html;
      bg.querySelector(".ok").textContent = okText || "Kaufen";
      const done = v => { bg.remove(); document.removeEventListener("keydown", key); res(v); };
      const key = e => { if (e.key === "Escape") done(false); };
      bg.querySelector(".ok").onclick = () => done(true);
      bg.querySelector(".no").onclick = () => done(false);
      bg.addEventListener("click", e => { if (e.target === bg) done(false); });
      document.addEventListener("keydown", key);
      document.body.appendChild(bg);
      bg.querySelector(".no").focus();
    });
  }

  // Partikel-Effekte auf einem Canvas
  class Particles {
    constructor(canvas) {
      this.c = canvas; this.x = canvas.getContext("2d"); this.list = []; this.run = false; this.rings = [];
      this.fit(); new ResizeObserver(() => this.fit()).observe(canvas.parentElement);
    }
    fit() { const r = this.c.parentElement.getBoundingClientRect(); const d = Math.min(2, g.devicePixelRatio || 1); this.c.width = r.width * d; this.c.height = r.height * d; this.d = d; }
    add(p) { this.list.push(p); if (!this.run) { this.run = true; this.last = performance.now(); requestAnimationFrame(t => this.tick(t)); } }
    burst(x, y, color, n, speed, o) {
      o = o || {};
      for (let i = 0; i < n; i++) {
        const a = Math.random() * Math.PI * 2, v = (0.3 + Math.random()) * (speed || 200);
        this.add({ x, y, vx: Math.cos(a) * v, vy: Math.sin(a) * v - (o.up || 0), g: o.g === undefined ? 380 : o.g, life: 0, max: (o.life || 0.8) * (0.6 + Math.random() * 0.8),
          size: (o.size || 5) * (0.6 + Math.random() * 0.8), color: Array.isArray(color) ? color[Math.floor(Math.random() * color.length)] : color, shape: o.shape || "dot", rot: Math.random() * 6 });
      }
    }
    ring(x, y, color, r1, dur) { this.rings.push({ x, y, color, r: 0, r1: r1 || 90, t: 0, dur: dur || 0.5 }); if (!this.run) { this.run = true; this.last = performance.now(); requestAnimationFrame(t => this.tick(t)); } }
    confetti(w, n, colors) {
      for (let i = 0; i < n; i++) this.add({ x: Math.random() * w, y: -20 - Math.random() * 200, vx: (Math.random() - 0.5) * 120, vy: 120 + Math.random() * 200, g: 120, life: 0, max: 3 + Math.random() * 2, size: 6 + Math.random() * 6, color: colors[i % colors.length], shape: "rect", rot: Math.random() * 6 });
    }
    tick(t) {
      const dt = Math.min(0.05, (t - this.last) / 1000); this.last = t;
      const x = this.x, d = this.d;
      x.clearRect(0, 0, this.c.width, this.c.height);
      this.list = this.list.filter(p => (p.life += dt) < p.max);
      for (const p of this.list) {
        p.vy += p.g * dt; p.x += p.vx * dt; p.y += p.vy * dt; p.rot += dt * 6;
        const k = 1 - p.life / p.max;
        x.globalAlpha = Math.max(0, Math.min(1, k * 1.4)); x.fillStyle = p.color;
        x.save(); x.translate(p.x * d, p.y * d); x.rotate(p.rot);
        const s = p.size * d * (p.shape === "dot" ? (0.4 + k * 0.6) : 1);
        if (p.shape === "rect") x.fillRect(-s / 2, -s / 3, s, s * 0.66);
        else if (p.shape === "star") { x.beginPath(); for (let i = 0; i < 8; i++) { const r = i % 2 ? s * 0.4 : s; const a = i * Math.PI / 4; x.lineTo(Math.cos(a) * r, Math.sin(a) * r); } x.closePath(); x.fill(); }
        else { x.beginPath(); x.arc(0, 0, Math.max(0.1, s), 0, 7); x.fill(); }
        x.restore();
      }
      this.rings = this.rings.filter(r => (r.t += dt) < r.dur);
      for (const r of this.rings) {
        const k = r.t / r.dur; x.globalAlpha = 1 - k; x.strokeStyle = r.color; x.lineWidth = (6 - 5 * k) * d;
        x.beginPath(); x.arc(r.x * d, r.y * d, Math.max(0.1, r.r1 * k * d), 0, 7); x.stroke();
      }
      x.globalAlpha = 1;
      if (this.list.length || this.rings.length) requestAnimationFrame(t2 => this.tick(t2)); else this.run = false;
    }
  }

  g.Casino = { db, $, sleep, num, fmt, signed, cls, START, auth, WinFlag, confirmBox, Particles };
})(window);
