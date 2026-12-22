#!/usr/bin/env python3
"""Splits docs/MODDING.html into a small website: docs/modding/ (one page per chapter).

Run from anywhere (after build_modding.py, which writes MODDING.html):

    python3 docs/tools/split_modding.py

What you get in docs/modding/:
    index.html            the title page and the contents
    part-N-....html       the intro of each part
    <chapter id>.html     ONE PAGE PER CHAPTER (L1.., C1.., 1.., N1.. and so on)
    style.css, site.js, search-data.js, logo.png     shared by all pages

Every page has the contents sidebar (it can be folded away with the button in its top corner, or the [ key;
the choice is remembered), the search box (searches ALL pages), "on this page" links, and previous / next links.
Links between chapters are rewritten, so the old #anchors keep working.

MODDING.html (everything in one file) is still written by build_modding.py - this does not change it.
To add a chapter, add it to MODDING.md as before; this tool picks up every <h1>/<h2> that has an id.
"""
import base64
import html
import json
import re
from pathlib import Path

DOCS = Path(__file__).resolve().parent.parent
SRC = DOCS / "MODDING.html"
OUT = DOCS / "modding"


def main():
    s = SRC.read_text(encoding="utf-8")
    OUT.mkdir(exist_ok=True)
    for old in OUT.glob("*.html"):
        old.unlink()

    # ---- shared files -----------------------------------------------------------------------------------
    css = re.search(r"<style>\n(.*?)</style>", s, re.S).group(1)
    logo = re.search(r'<link rel="icon" type="image/png" href="data:image/png;base64,([^"]+)"', s).group(1)
    (OUT / "logo.png").write_bytes(base64.b64decode(logo))
    css += EXTRA_CSS
    (OUT / "style.css").write_text(css, encoding="utf-8")
    script = re.search(r"<script>\n(.*?)</script>", s, re.S).group(1)
    search = json.loads(re.search(r"const SEARCH = (\[.*?\]);\n", script, re.S).group(1))
    # the shared script: everything but the search data and the old "where you are" part, plus the page code
    body_js = script[script.index("\n") + 1:]
    body_js = body_js[:body_js.index("// ---- Where you are")]
    body_js = body_js.replace('href="#${e.h}"', 'href="${e.h}"')
    body_js = body_js.replace('location.hash = links[sel].getAttribute("href"); flash(links[sel].getAttribute("href").slice(1));',
                              'location.href = links[sel].getAttribute("href");')
    body_js = body_js.replace('results.addEventListener("click", e => { const a = e.target.closest("a"); if (a) setTimeout(() => flash(a.getAttribute("href").slice(1)), 50); });', "")
    (OUT / "site.js").write_text(body_js + PAGE_JS, encoding="utf-8")

    # ---- cut the article into pages ---------------------------------------------------------------------
    art = re.search(r"<article>\n(.*?)\n</article>", s, re.S).group(1)
    pieces = re.split(r'(?m)^(?=<h[12] id=")', art)
    pages = []          # {file, id, level, title, html, part}
    head = pieces[0]
    part = None
    first = True
    for p in pieces[1:]:
        m = re.match(r'<h([12]) id="([^"]+)">(.*?)<a class="hash"', p, re.S)
        level, pid, title = int(m.group(1)), m.group(2), re.sub(r"<[^>]+>", "", m.group(3))
        title = html.unescape(title)
        if first:                               # the title page: the h1 and what follows up to the first part
            pages.append({"file": "index.html", "id": pid, "level": 1, "title": title, "html": head + p, "part": None})
            first = False
            continue
        if level == 1:
            part = pid
            pages.append({"file": pid + ".html", "id": pid, "level": 1, "title": title, "html": p, "part": pid})
        elif pages[-1]["file"] == "index.html":     # "Contents": belongs to the title page
            pages[-1]["html"] += p
        else:
            pages.append({"file": pid + ".html", "id": pid, "level": 2, "title": title, "html": p, "part": part})

    # which page holds which id
    where = {}
    for pg in pages:
        for i in re.findall(r'\bid="([^"]+)"', pg["html"]):
            where.setdefault(i, pg["file"])
    where["contents"] = "index.html"

    def link_fix(text, here):
        def sub(m):
            i = m.group(1)
            f = where.get(i)
            if f is None:
                return m.group(0)
            return 'href="#%s"' % i if f == here else 'href="%s#%s"' % (f, i)
        return re.sub(r'href="#([^"]+)"', sub, text)

    # search entries point at the page
    for e in search:
        f = where.get(e["h"])
        e["h"] = (f + "#" + e["h"]) if f else "index.html"
    (OUT / "search-data.js").write_text("const SEARCH = " + json.dumps(search, separators=(",", ":")) + ";\n", encoding="utf-8")

    # ---- the sidebar ------------------------------------------------------------------------------------
    nav = re.search(r'<nav id="side".*?</nav>', s, re.S).group(0)
    nav = re.sub(r'<a class="brand" href="#"><img class="logo" src="[^"]+"', '<a class="brand" href="index.html"><img class="logo" src="logo.png"', nav)

    def nav_for(cur):
        def sub(m):
            i = m.group(1)
            if i == "contents":
                return 'href="index.html"'
            f = where.get(i)
            if not f:
                return m.group(0)
            return 'href="%s"' % (f if f == i + ".html" else f + "#" + i)
        n = re.sub(r'href="#([^"]+)"', sub, nav)
        n = n.replace('<header>', '<header>\n    <button class="navfold" id="navfold" title="Hide the contents ([)" aria-label="Hide the contents">&#171;</button>', 1)
        # current page: mark it
        n = re.sub(r'(<li[^>]*>)<a href="%s">' % re.escape(cur), r'\1<a href="%s" class="active" aria-current="page">' % cur, n, count=1)
        return n

    # ---- write the pages --------------------------------------------------------------------------------
    for k, pg in enumerate(pages):
        prev = pages[k - 1] if k else None
        nxt = pages[k + 1] if k + 1 < len(pages) else None
        crumb = ""
        if pg["level"] == 2 and pg["part"]:
            ptitle = next(x["title"] for x in pages if x["id"] == pg["part"])
            crumb = '<p class="crumb"><a href="%s.html">%s</a></p>\n' % (pg["part"], html.escape(ptitle))
        pn = ""
        if prev or nxt:
            pn = '<nav class="prevnext">%s%s</nav>\n' % (
                '<a class="prev" href="%s"><small>Previous</small>%s</a>' % (prev["file"], html.escape(prev["title"])) if prev else "<span></span>",
                '<a class="next" href="%s"><small>Next</small>%s</a>' % (nxt["file"], html.escape(nxt["title"])) if nxt else "<span></span>")
        # the part pages list their chapters
        extra = ""
        if pg["level"] == 1 and pg["part"]:
            items = [x for x in pages if x["level"] == 2 and x["part"] == pg["part"]]
            extra = '<ul class="chapters">%s</ul>\n' % "".join(
                '<li><a href="%s">%s</a></li>' % (x["file"], html.escape(x["title"])) for x in items)
        content = link_fix(pg["html"], pg["file"])
        page = PAGE.format(title=html.escape(pg["title"]), nav=nav_for(pg["file"]), crumb=crumb, content=content,
                           extra=extra, prevnext=pn)
        (OUT / pg["file"]).write_text(page, encoding="utf-8")

    # every link between pages must land on a real page and id
    ids = {pg["file"]: set(re.findall(r'\bid="([^"]+)"', pg["html"])) for pg in pages}
    bad = 0
    for pg in pages:
        for t, a in re.findall(r'href="([^"#:]*)(?:#([^"]*))?"', (OUT / pg["file"]).read_text(encoding="utf-8")):
            tf = t or pg["file"]
            if not tf.endswith(".html") or (not t and not a):
                continue
            if tf not in ids or (a and a not in ids[tf] and tf != "index.html"):
                bad += 1
                if bad <= 10:
                    print("broken link in %s: %s#%s" % (pg["file"], t, a))
    print("modding/: %d pages, %d search entries, %d broken links" % (len(pages), len(search), bad))


PAGE = """<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="color-scheme" content="light dark">
<title>{title} - BlockSmith Modding Guide</title>
<link rel="icon" type="image/png" href="logo.png">
<link rel="stylesheet" href="style.css">
<script>try {{ var t = localStorage.getItem("bs-theme"); if (t) document.documentElement.dataset.theme = t; if (localStorage.getItem("bs-nav") === "0") document.documentElement.classList.add("nav-off"); }} catch (e) {{}}</script>
</head>
<body>
<div id="progress"></div>
<button id="menu" aria-label="Show contents" title="Show the contents ([)">&#9776; Contents</button>
{nav}
<main><div class="layout">
<article>
{crumb}{content}
{extra}{prevnext}</article>
<aside id="page" aria-label="On this page"><h4>On this page</h4><div id="pagelinks"></div></aside>
</div></main>
<button id="totop" aria-label="Back to the top" title="Back to the top">&#8593;</button>
<script src="search-data.js"></script>
<script src="site.js"></script>
</body>
</html>
"""

EXTRA_CSS = """
/* ---- the multi-page version ---- */
#side { transition: transform .2s; }
#side header { position: relative; }
.navfold { position: absolute; top: 14px; right: 12px; width: 30px; height: 30px; padding: 0; line-height: 1; font-size: 20px;
  border-radius: 6px; border: 1px solid var(--line); background: var(--surface); color: var(--muted); cursor: pointer; }
.navfold:hover { color: var(--text); }
@media (min-width: 901px) {
  .nav-off #side { transform: translateX(-100%); box-shadow: none; }
  .nav-off main { margin-left: 0; }
  .nav-off #menu { display: block; position: fixed; top: 12px; left: 12px; z-index: 21; box-shadow: var(--shadow); }
}
main { transition: margin-left .2s; }
.crumb { margin: 0 0 6px; font-size: 13px; }
.crumb a { color: var(--muted); text-decoration: none; }
.crumb a:hover { color: var(--accent); }
ul.chapters { columns: 2; column-gap: 32px; padding-left: 1.1em; }
ul.chapters li { break-inside: avoid; margin: 3px 0; }
nav.prevnext { display: flex; justify-content: space-between; gap: 16px; margin: 56px 0 0; padding-top: 22px; border-top: 1px solid var(--line); }
nav.prevnext a { display: block; max-width: 48%; padding: 12px 16px; border: 1px solid var(--line); border-radius: 10px; text-decoration: none;
  color: var(--text); background: var(--surface); line-height: 1.35; }
nav.prevnext a:hover { border-color: var(--accent); }
nav.prevnext a.next { text-align: right; margin-left: auto; }
nav.prevnext small { display: block; font-size: 11px; letter-spacing: .08em; text-transform: uppercase; color: var(--faint); }
#toc a.active { font-weight: 650; }
@media print { .navfold, nav.prevnext { display: none !important; } }
"""

PAGE_JS = """// ---- The multi-page version: fold the contents away, where you are, "on this page" ----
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
"""

if __name__ == "__main__":
    main()
