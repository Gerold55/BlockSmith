
// ---- Theme (remembered in this browser if it can be) ----
const root = document.documentElement;
function store(k, v) { try { if (v === undefined) return localStorage.getItem(k); localStorage.setItem(k, v); } catch (e) { return null; } }
const savedTheme = store("bs-theme");
if (savedTheme) root.dataset.theme = savedTheme;
document.getElementById("theme").onclick = () => {
  const dark = root.dataset.theme ? root.dataset.theme === "dark" : matchMedia("(prefers-color-scheme: dark)").matches;
  root.dataset.theme = dark ? "light" : "dark";
  store("bs-theme", root.dataset.theme);
};
const totop = document.getElementById("totop");
totop.onclick = () => { scrollTo({ top: 0 }); history.replaceState(null, "", location.pathname); };

// ---- Mobile menu ----
const side = document.getElementById("side");
document.getElementById("menu").onclick = () => side.classList.toggle("open");
side.addEventListener("click", e => { if (e.target.closest("a") && !e.target.closest("li.part > a") && innerWidth <= 900) side.classList.remove("open"); });

// ---- Contents: parts open and close ----
const parts = [...document.querySelectorAll("#toc li.part")];
parts.forEach((li, i) => {
  const a = li.querySelector(":scope > a");
  a.addEventListener("click", e => {
    // the arrow side folds, the rest jumps to the part
    const r = a.getBoundingClientRect();
    if (e.clientX > r.right - 30) { e.preventDefault(); li.classList.toggle("closed"); }
    else li.classList.remove("closed");
  });
});
document.getElementById("fold").onclick = () => {
  const anyOpen = parts.some(p => !p.classList.contains("closed"));
  parts.forEach(p => p.classList.toggle("closed", anyOpen));
};

// ---- Lua colouring ----
const KW = new Set("and break do else elseif end false for function goto if in local nil not or repeat return then true until while".split(" "));
function esc(s) { return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;"); }
function highlightLua(src) {
  const re = /(--\[\[[\s\S]*?\]\]|--[^\n]*)|("(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'|\[\[[\s\S]*?\]\])|(\b0x[0-9a-fA-F]+\b|\b\d+(?:\.\d+)?(?:[eE][+-]?\d+)?\b)|([A-Za-z_][A-Za-z0-9_]*)(\s*\()?/g;
  let out = "", last = 0, m;
  while ((m = re.exec(src))) {
    out += esc(src.slice(last, m.index));
    if (m[1]) out += '<span class="tk-com">' + esc(m[1]) + "</span>";
    else if (m[2]) out += '<span class="tk-str">' + esc(m[2]) + "</span>";
    else if (m[3]) out += '<span class="tk-num">' + m[3] + "</span>";
    else if (KW.has(m[4])) out += '<span class="tk-kw">' + m[4] + "</span>" + esc(m[5] || "");
    else if (m[5]) out += '<span class="tk-fn">' + m[4] + "</span>" + esc(m[5]);
    else out += m[4];
    last = re.lastIndex;
  }
  return out + esc(src.slice(last));
}
const LANG = { lua: "Lua", json: "JSON", text: "Text", bash: "Shell", "": "Text" };
document.querySelectorAll("pre > code").forEach(code => {
  const pre = code.parentElement;
  const lang = ([...code.classList].find(c => c.startsWith("language-")) || "language-").slice(9);
  if (lang === "lua") code.innerHTML = highlightLua(code.textContent);
  const wrap = document.createElement("div"); wrap.className = "code";
  const bar = document.createElement("div"); bar.className = "code-bar";
  const label = document.createElement("span"); label.className = "lang"; label.textContent = LANG[lang] || lang;
  const b = document.createElement("button"); b.className = "copy"; b.textContent = "Copy";
  b.onclick = async () => {
    try { await navigator.clipboard.writeText(code.textContent); b.textContent = "Copied"; b.classList.add("done"); }
    catch (e) { b.textContent = "Select & Ctrl+C"; }
    setTimeout(() => { b.textContent = "Copy"; b.classList.remove("done"); }, 1400);
  };
  bar.append(label, b);
  pre.replaceWith(wrap); wrap.append(bar, pre);
});

// ---- Jumping to a function: flash where it's explained ----
function flash(id) {
  const el = document.getElementById(id);
  if (!el) return;
  const box = el.closest("li, tr, p, .code, h1, h2, h3, h4") || el;
  let target = box;
  if (box.tagName === "P" && box.textContent.trim() === "" && box.nextElementSibling) target = box.nextElementSibling;
  target.classList.remove("flash"); void target.offsetWidth; target.classList.add("flash");
}
addEventListener("hashchange", () => flash(decodeURIComponent(location.hash.slice(1))));
if (location.hash) setTimeout(() => flash(decodeURIComponent(location.hash.slice(1))), 300);

// ---- Search ----
const input = document.getElementById("search"), results = document.getElementById("results");
let sel = 0, shown = [];
function score(e, q) {
  const t = e.t.toLowerCase();
  const bias = t.startsWith("engine.") ? 0 : 0.1;   // engine.* first when names tie
  if (t === q) return 0;
  const short = t.replace(/^[a-z_.]*[.:]/, "");
  if (short === q) return 1 + bias;
  if (t.startsWith(q) || short.startsWith(q)) return 2 + bias;
  const i = t.indexOf(q);
  if (i >= 0) return 3 + i / 100;
  const ps = q.split(/\s+/).filter(Boolean);
  if (ps.length > 1 && ps.every(p => t.includes(p))) return 5;
  return -1;
}
function render() {
  const q = input.value.trim().toLowerCase();
  if (!q) { results.classList.remove("show"); results.innerHTML = ""; return; }
  shown = SEARCH.map(e => [score(e, q), e]).filter(x => x[0] >= 0)
    .sort((a, b) => a[0] - b[0] || (a[1].k === "function" ? -1 : 1) - (b[1].k === "function" ? -1 : 1) || a[1].t.length - b[1].t.length)
    .slice(0, 40).map(x => x[1]);
  sel = 0;
  results.innerHTML = shown.length ? shown.map((e, i) =>
    `<li><a href="${e.h}" class="${i === sel ? "sel" : ""}">${e.k === "function" ? "<code>" + esc(e.t) + "</code>" : esc(e.t)}${e.k === "function" ? "" : '<span class="kind">' + e.k + "</span>"}</a></li>`
  ).join("") : '<li class="none">Nothing found. Try a shorter word.</li>';
  results.classList.add("show");
}
input.addEventListener("input", render);
input.addEventListener("keydown", e => {
  const links = results.querySelectorAll("a");
  if (e.key === "ArrowDown" || e.key === "ArrowUp") {
    e.preventDefault();
    if (!links.length) return;
    links[sel].classList.remove("sel");
    sel = (sel + (e.key === "ArrowDown" ? 1 : links.length - 1)) % links.length;
    links[sel].classList.add("sel"); links[sel].scrollIntoView({ block: "nearest" });
  } else if (e.key === "Enter" && links[sel]) {
    location.href = links[sel].getAttribute("href");
    if (innerWidth <= 900) side.classList.remove("open");
  } else if (e.key === "Escape") { input.value = ""; render(); input.blur(); }
});

addEventListener("keydown", e => {
  if (e.key === "/" && !/^(INPUT|TEXTAREA)$/.test(document.activeElement.tagName)) { e.preventDefault(); if (innerWidth <= 900) side.classList.add("open"); input.focus(); }
});

// ---- The multi-page version: fold the contents away, where you are, "on this page" ----
const docEl = document.documentElement;
function setNav(open) {
  docEl.classList.toggle("nav-off", !open);
  store("bs-nav", open ? "1" : "0");
}
document.getElementById("navfold").onclick = () => { if (innerWidth <= 900) side.classList.remove("open"); else setNav(false); };
document.getElementById("menu").onclick = () => { if (innerWidth <= 900) side.classList.toggle("open"); else setNav(true); };
addEventListener("keydown", e => {
  if (e.key === "[" && !/^(INPUT|TEXTAREA)$/.test(document.activeElement.tagName)) {
    if (innerWidth <= 900) side.classList.toggle("open"); else setNav(docEl.classList.contains("nav-off"));
  }
});
// (the "/" shortcut must open the contents again when they are folded away)
addEventListener("keydown", e => { if (e.key === "/" && docEl.classList.contains("nav-off") && innerWidth > 900) setNav(true); }, true);

const totop2 = document.getElementById("totop");
const active = document.querySelector("#toc a.active");
if (active) {
  const part = active.closest("li.part"); if (part) part.classList.remove("closed");
  parts.forEach(p => { if (p !== part && !p.contains(active)) p.classList.add("closed"); });
  setTimeout(() => active.scrollIntoView({ block: "center" }), 0);
}
// the part pages are links of their own (href to the part page), so the arrow side only folds
parts.forEach(li => { const a = li.querySelector(":scope > a"); if (a.getAttribute("href") === (active && active.getAttribute("href"))) li.classList.remove("closed"); });

const pageBox = document.getElementById("page"), pageLinks = document.getElementById("pagelinks");
const subs = [...document.querySelectorAll("article h3[id]")];
subs.forEach(h => {
  const a = document.createElement("a");
  a.href = "#" + h.id; a.textContent = h.textContent.replace(/#$/, "");
  pageLinks.append(a);
});
pageBox.classList.toggle("has", subs.length > 1);
function onScroll2() {
  const y = scrollY, max = docEl.scrollHeight - innerHeight;
  document.getElementById("progress").style.width = (max > 0 ? Math.min(100, y / max * 100) : 0) + "%";
  totop2.classList.toggle("show", y > 900);
  let on = null;
  for (const x of subs) { if (x.getBoundingClientRect().top < 160) on = x; }
  pageLinks.querySelectorAll("a").forEach(a => a.classList.toggle("on", !!on && a.getAttribute("href") === "#" + on.id));
}
addEventListener("scroll", onScroll2, { passive: true });
onScroll2();
