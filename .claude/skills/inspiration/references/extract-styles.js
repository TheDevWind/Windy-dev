// Dumps the computed styles of a page's key elements (body, headings, text, links,
// nav, buttons, inputs, cards) plus color, font, radius and shadow tallies.
// It is one arrow function: pass it to page.evaluate(...) (dev-browser, Playwright),
// or run `(<this function>)()` in a JavaScript tool (Claude in Chrome). Read-only.
// Run it at a 1440px wide viewport after the cookie banner is gone.
() => {
  const vis = (el) => {
    const r = el.getBoundingClientRect();
    const s = getComputedStyle(el);
    return r.width > 4 && r.height > 4 && s.visibility !== "hidden" && s.display !== "none" && +s.opacity > 0.05;
  };
  const toHex = (c) => {
    const m = c && c.match(/rgba?\(([\d.]+)[ ,]+([\d.]+)[ ,]+([\d.]+)(?:[ ,/]+([\d.]+))?/);
    if (!m) return c;
    const a = m[4] === undefined ? 1 : +m[4];
    if (a === 0) return "transparent";
    const h = "#" + [m[1], m[2], m[3]].map((n) => (+n).toString(16).padStart(2, "0").slice(0, 2)).join("");
    return a < 1 ? h + " @" + a : h;
  };
  const pseudo = (el) => {
    for (const ps of ["::before", "::after"]) {
      const s = getComputedStyle(el, ps);
      if (s.content === "none" || s.content === "normal") continue;
      const bg = toHex(s.backgroundColor);
      if (bg !== "transparent" || s.boxShadow !== "none" || s.backgroundImage !== "none")
        return `${ps} bg ${bg}${s.boxShadow !== "none" ? " shadow " + s.boxShadow.slice(0, 100) : ""}${s.borderRadius !== "0px" ? " radius " + s.borderRadius : ""}`;
    }
  };
  const font = (f) => f.split(",").slice(0, 3).join(",").replace(/"/g, "'");
  const pick = (el) => {
    const s = getComputedStyle(el);
    const r = el.getBoundingClientRect();
    return {
      tag: el.tagName.toLowerCase(),
      text: (el.innerText || el.value || "").trim().replace(/\s+/g, " ").slice(0, 40),
      font: font(s.fontFamily), size: s.fontSize, weight: s.fontWeight, lh: s.lineHeight,
      ls: s.letterSpacing !== "normal" ? s.letterSpacing : undefined, transform: s.textTransform !== "none" ? s.textTransform : undefined,
      color: toHex(s.color), bg: toHex(s.backgroundColor) !== "transparent" ? toHex(s.backgroundColor) : undefined,
      bgImage: s.backgroundImage !== "none" ? s.backgroundImage.slice(0, 120) : undefined,
      radius: s.borderRadius !== "0px" ? s.borderRadius : undefined,
      border: s.borderTopWidth !== "0px" && s.borderTopStyle !== "none" ? `${s.borderTopWidth} ${s.borderTopStyle} ${toHex(s.borderTopColor)}` : undefined,
      borderBottom: s.borderBottomWidth !== s.borderTopWidth && s.borderBottomStyle !== "none" ? `${s.borderBottomWidth} ${toHex(s.borderBottomColor)}` : undefined,
      pseudo: pseudo(el),
      shadow: s.boxShadow !== "none" ? s.boxShadow.slice(0, 160) : undefined,
      padding: s.padding !== "0px" ? s.padding : undefined, w: Math.round(r.width), h: Math.round(r.height),
    };
  };
  const all = [...document.querySelectorAll("body *")].filter((el) => !["SCRIPT", "STYLE", "SVG", "PATH", "NOSCRIPT"].includes(el.tagName.toUpperCase()));
  const shown = all.filter(vis).slice(0, 4000);
  const first = (sel, n = 1) => [...document.querySelectorAll(sel)].filter(vis).slice(0, n).map(pick);
  const tally = (fn, n = 10) => {
    const m = {};
    for (const el of shown) { const k = fn(el); if (k) m[k[0]] = (m[k[0]] || 0) + k[1]; }
    return Object.entries(m).sort((a, b) => b[1] - a[1]).slice(0, n).map(([k, v]) => `${k} (${Math.round(v)})`);
  };
  const area = (el) => { const r = el.getBoundingClientRect(); return Math.min(r.width * r.height, innerWidth * innerHeight) / 1000; };
  const textLen = (el) => [...el.childNodes].filter((n) => n.nodeType === 3).map((n) => n.textContent.trim()).join("").length;

  const buttons = [...document.querySelectorAll("button, [role=button], a, input[type=submit]")]
    .filter(vis)
    .filter((el) => { const s = getComputedStyle(el); const r = el.getBoundingClientRect();
      return r.height >= 28 && r.height <= 80 && r.width < 420 && (toHex(s.backgroundColor) !== "transparent" || s.borderTopStyle !== "none" && s.borderTopWidth !== "0px" || pseudo(el)); })
    .slice(0, 8).map(pick);
  const cards = shown.filter((el) => { const s = getComputedStyle(el); const r = el.getBoundingClientRect();
      return r.width > 200 && r.height > 120 && r.width < innerWidth * 0.9 && s.borderRadius !== "0px" &&
        (s.boxShadow !== "none" || (s.borderTopStyle !== "none" && s.borderTopWidth !== "0px") || toHex(s.backgroundColor) !== "transparent"); })
    .slice(0, 6).map(pick);
  const header = document.querySelector("header, nav, [role=banner]");
  const rootVars = {};
  for (const sheet of [...document.styleSheets]) {
    let rules; try { rules = sheet.cssRules; } catch { continue; }
    for (const r of [...rules]) {
      if (r.selectorText && /^(:root|html|body)$/.test(r.selectorText.trim()) && r.style) {
        for (const p of [...r.style]) if (p.startsWith("--") && Object.keys(rootVars).length < 40) {
          const v = r.style.getPropertyValue(p).trim();
          if (/#|rgb|hsl|oklch|lab\(|font|px|rem/.test(v) && v.length < 80) rootVars[p] = v;
        }
      }
    }
  }
  const widths = {};
  for (const el of shown) { const r = el.getBoundingClientRect(); const s = getComputedStyle(el);
    if (r.width > 600 && r.width < innerWidth - 40 && Math.abs(r.left + r.width / 2 - innerWidth / 2) < 4 && s.marginLeft === s.marginRight) widths[Math.round(r.width)] = (widths[Math.round(r.width)] || 0) + 1; }
  const sections = [...document.querySelectorAll("main > *, section, body > div > section")].filter(vis).slice(0, 8)
    .map((el) => { const s = getComputedStyle(el); return `${el.tagName.toLowerCase()} pad ${s.paddingTop}/${s.paddingBottom} bg ${toHex(s.backgroundColor)}`; });

  const blocked = /just a moment|verify you are human|security (verification|check)|access denied|attention required|are you a robot/i.test(document.title + " " + document.body.innerText.slice(0, 600));
  return {
    blocked, url: location.href, title: document.title, viewport: `${innerWidth}x${innerHeight}`, pageHeight: document.documentElement.scrollHeight,
    body: pick(document.body), htmlBg: toHex(getComputedStyle(document.documentElement).backgroundColor),
    h1: first("h1"), h2: first("h2", 2), h3: first("h3", 2), p: first("main p, p", 3), link: first("main a, p a, a", 2),
    nav: header ? { ...pick(header), position: getComputedStyle(header).position, blur: getComputedStyle(header).backdropFilter } : null,
    navLinks: first("header a, nav a", 3), buttons, inputs: first("input:not([type=hidden]), textarea, select", 2), cards,
    textColors: tally((el) => textLen(el) > 0 ? [toHex(getComputedStyle(el).color), textLen(el)] : null),
    bgColors: tally((el) => { const c = toHex(getComputedStyle(el).backgroundColor); return c !== "transparent" ? [c, area(el)] : null; }),
    borderColors: tally((el) => { const s = getComputedStyle(el); return s.borderTopStyle !== "none" && s.borderTopWidth !== "0px" ? [toHex(s.borderTopColor), 1] : null; }, 6),
    fonts: tally((el) => textLen(el) > 0 ? [font(getComputedStyle(el).fontFamily), textLen(el)] : null, 6),
    fontSizes: tally((el) => textLen(el) > 0 ? [getComputedStyle(el).fontSize + "/" + getComputedStyle(el).fontWeight, textLen(el)] : null, 12),
    radii: tally((el) => { const r = getComputedStyle(el).borderRadius; return r !== "0px" ? [r, 1] : null; }, 8),
    shadows: tally((el) => { const s = getComputedStyle(el).boxShadow; return s !== "none" ? [s.slice(0, 140), 1] : null; }, 5),
    gradients: tally((el) => { const b = getComputedStyle(el).backgroundImage; return /gradient/.test(b) ? [b.slice(0, 140), 1] : null; }, 4),
    containerWidths: Object.entries(widths).sort((a, b) => b[1] - a[1]).slice(0, 4).map(([w, n]) => `${w}px (${n})`),
    sections, rootVars,
    loadedFonts: [...new Set([...document.fonts].filter((f) => f.status === "loaded").map((f) => `${f.family.replace(/"/g, "")} ${f.weight}`))].slice(0, 12),
    transitions: tally((el) => { const t = getComputedStyle(el).transition; return t && !/^all( 0s|$)/.test(t) && t !== "none" ? [t.slice(0, 90), 1] : null; }, 4),
  };
}
