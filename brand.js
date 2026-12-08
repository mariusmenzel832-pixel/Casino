// AUREX: gemeinsame Marke fuer das ganze Casino (Logo, Kopfleiste, Fusszeile).
// Wird in jeder Slot-Seite eingebunden und baut dort die einheitliche Kopfleiste.
(function (g) {
  "use strict";
  let n = 0;
  const VERSION = "v11";
  function logo(h) {
    const id = "axg" + (n++);
    return '<svg class="ax-logo" viewBox="0 0 64 64" width="' + h + '" height="' + h + '" aria-hidden="true"><defs>' +
      '<linearGradient id="' + id + '" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#fff3b8"/><stop offset=".5" stop-color="#f5c451"/><stop offset="1" stop-color="#b9791a"/></linearGradient>' +
      '<linearGradient id="' + id + 'v" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#2a1f66"/><stop offset="1" stop-color="#120d2e"/></linearGradient></defs>' +
      '<path d="M32 3 L57 17 V47 L32 61 L7 47 V17 Z" fill="url(#' + id + 'v)" stroke="url(#' + id + ')" stroke-width="3" stroke-linejoin="round"/>' +
      '<path d="M32 9.5 L51.5 20.7 V43.3 L32 54.5 L12.5 43.3 V20.7Z" fill="none" stroke="#8b63ff" stroke-opacity=".55" stroke-width="1.2"/>' +
      '<path d="M20.5 46 L32 17 L43.5 46" fill="none" stroke="url(#' + id + ')" stroke-width="6.2" stroke-linecap="round" stroke-linejoin="round"/>' +
      '<path d="M25.5 36.5 H38.5" stroke="url(#' + id + ')" stroke-width="4" stroke-linecap="round"/>' +
      '<polygon points="32,5 34.2,10.6 40,10.6 35.4,14 37.2,19.6 32,16.2 26.8,19.6 28.6,14 24,10.6 29.8,10.6" fill="#fff3b8" stroke="#b9791a" stroke-width=".8"/></svg>';
  }
  const word = '<span class="ax-word"><b>AUREX</b><i>CASINO</i></span>';

  const CSS = [
    "header.aurex{position:relative;z-index:30;display:flex!important;justify-content:space-between!important;align-items:center!important;flex-wrap:nowrap!important;gap:10px;padding:8px 18px!important;",
    "background:linear-gradient(180deg,rgba(18,13,46,.96),rgba(9,7,22,.94))!important;backdrop-filter:blur(8px);border-bottom:0!important;box-shadow:0 6px 24px rgba(0,0,0,.45)}",
    "header.aurex::after{content:'';position:absolute;left:0;right:0;bottom:0;height:2px;background:linear-gradient(90deg,transparent,#8b63ff 18%,#f5c451 50%,#8b63ff 82%,transparent)}",
    ".ax-left{display:flex;align-items:center;gap:10px;min-width:0}",
    ".ax-back{display:inline-flex;align-items:center;justify-content:center;width:34px;height:34px;border-radius:10px;font:900 1.5rem/1 system-ui,sans-serif;color:#f5c451!important;text-decoration:none;background:rgba(255,255,255,.07);border:1px solid rgba(245,196,81,.35)}",
    ".ax-back:hover{background:rgba(245,196,81,.18)}",
    ".ax-brand{display:flex;align-items:center;gap:9px;text-decoration:none;color:inherit}",
    ".ax-logo{filter:drop-shadow(0 0 8px rgba(245,196,81,.5));transition:transform .4s}",
    ".ax-brand:hover .ax-logo{transform:rotate(-6deg) scale(1.08)}",
    ".ax-word{display:flex;flex-direction:column;line-height:1;text-align:left}",
    ".ax-word b{font:900 1.35rem Georgia,'Times New Roman',serif;letter-spacing:.2em;background:linear-gradient(#fff3b8,#f5c451 55%,#c98a22);-webkit-background-clip:text;background-clip:text;color:transparent;text-shadow:none}",
    ".ax-word i{font:700 .55rem system-ui,sans-serif;letter-spacing:.62em;color:#a99be0;font-style:normal;margin-top:3px;padding-left:2px}",
    ".ax-right{display:flex;align-items:center;gap:8px;flex-wrap:wrap;justify-content:flex-end}",
    ".ax-right .balance{border:1px solid rgba(245,196,81,.6)!important;border-radius:999px!important;padding:7px 16px!important;color:#ffe08a!important;font:800 .95rem system-ui,sans-serif!important;background:rgba(0,0,0,.45)!important;box-shadow:inset 0 0 12px rgba(245,196,81,.15)}",
    ".ax-foot{position:relative;z-index:2;margin:34px auto 0;padding:18px 16px 26px;max-width:760px;text-align:center;font:.78rem/1.6 system-ui,sans-serif;color:#b9ade8;text-shadow:0 1px 3px #000}",
    ".ax-foot .ax-mini{display:inline-flex;align-items:center;gap:8px;margin-bottom:6px}",
    ".ax-foot .ax-mini b{font:900 1rem Georgia,serif;letter-spacing:.2em;color:#f5c451}",
    ".ax-foot a{color:#f5c451}",
    "@media(max-width:560px){.ax-word i{display:none}.ax-word b{font-size:1.1rem}}"
  ].join("");

  function mount() {
    if (!document.getElementById("ax-css")) { const st = document.createElement("style"); st.id = "ax-css"; st.textContent = CSS; document.head.appendChild(st); }
    const hd = document.querySelector("header");
    if (hd && !hd.classList.contains("aurex") && !document.body.hasAttribute("data-nobrand")) {
      const bal = hd.querySelector("#balance"), snd = hd.querySelector("#snd");
      hd.classList.add("aurex");
      const left = document.createElement("div"); left.className = "ax-left";
      left.innerHTML = '<a class="ax-back" href="index.html?v=11" title="Zur Lobby">‹</a><a class="ax-brand" href="index.html?v=11" title="AUREX Lobby">' + logo(36) + word + "</a>";
      const right = document.createElement("div"); right.className = "ax-right";
      if (bal) right.appendChild(bal);
      if (snd) right.appendChild(snd);
      hd.innerHTML = ""; hd.append(left, right);
    }
    if (!document.querySelector(".ax-foot") && !document.body.hasAttribute("data-nofoot")) {
      const f = document.createElement("footer"); f.className = "ax-foot";
      f.innerHTML = '<div class="ax-mini">' + logo(22) + "<b>AUREX</b></div><br>Spielgeld-Casino unter Freunden. Hier wird nur mit Spielgeld gespielt, es gibt kein echtes Geld zu gewinnen oder zu verlieren. · <a href=\"index.html?v=11\">Lobby</a> · " + VERSION;
      document.body.appendChild(f);
    }
  }
  g.Brand = { logo, word, mount, VERSION };
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", mount); else mount();
})(window);
