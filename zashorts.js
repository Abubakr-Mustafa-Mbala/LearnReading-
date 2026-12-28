/* The ZaMarket look for Shorts: the frame, captions, photo and drawing cards, and the ending.
   Loaded only when the studio needs it. Everything is drawn in a 1080 x 1920 space. */
(function () {
  const BG = "#0E1013", CARD = "#15181C", LINE = "#272C33", INK = "#FAF9F6", INK2 = "#C2C8D0", INK3 = "#8C949E", VIO = "#7C5CFF";
  const W = 1080, H = 1920, X = 64, CW = W - X * 2;
  const FONT = "'Plus Jakarta Sans', Inter, -apple-system, 'Segoe UI', sans-serif";
  const M1 = new Path2D("M68,376 73,376 101,366 157,351 197,344 221,335 255,325 318,311 369,303 418,298 469,295 515,295 555,245 564,238 571,239 579,247 653,335 660,340 668,342 684,342 741,347 793,354 853,366 888,376 896,376 856,357 806,337 748,318 722,312 611,181 599,169 581,161 551,161 541,164 528,172 453,266 445,273 435,277 420,279 384,281 369,280 578,25 582,18 328,18 318,21 310,26 268,79 251,103 277,94 327,84 435,83 439,85 258,300 218,310 166,328 126,345Z"), M2 = new Path2D("M637,341 615,315 555,311 461,311 426,313 340,323 274,337 227,352 207,360 175,376 185,376 223,364 268,354 319,346 378,340 457,336 530,336Z M714,18 619,18 612,21 527,125 613,126 621,125 632,120 639,114Z");
  const END = 3;   // seconds of ending
  const HOOK = 3.4;   // seconds the hook stays

  // ---- the drawings: [path, accent?]. A 300 x 190 box, one line weight. No people. ----
  const R = (x, y, w, h, r) => `M${x + r} ${y}h${w - 2 * r}a${r} ${r} 0 0 1 ${r} ${r}v${h - 2 * r}a${r} ${r} 0 0 1 ${-r} ${r}h${-(w - 2 * r)}a${r} ${r} 0 0 1 ${-r} ${-r}v${-(h - 2 * r)}a${r} ${r} 0 0 1 ${r} ${-r}z`;
  const C = (x, y, r) => `M${x - r} ${y}a${r} ${r} 0 1 0 ${2 * r} 0a${r} ${r} 0 1 0 ${-2 * r} 0z`;
  const DRAW = {
    post_reply: ["Post, then reply in chat", [[R(28, 14, 86, 162, 14)], ["M60 30h22"], [R(42, 48, 58, 30, 6)], [R(42, 88, 58, 30, 6)], [R(42, 128, 58, 30, 6), 1], ["M130 143h38m-13-13 13 13-13 13", 1], ["M192 62h74a12 12 0 0 1 12 12v46a12 12 0 0 1-12 12h-40l-22 20v-20h-12a12 12 0 0 1-12-12V74a12 12 0 0 1 12-12z"], ["M200 88h56M200 108h34"]]],
    group: ["A group online", [[R(40, 20, 220, 150, 16)], ["M40 62h220"], [C(66, 41, 8), 1], ["M86 41h70"], [R(60, 80, 82, 72, 8)], [R(158, 80, 82, 72, 8)], ["M74 138l18-22 14 14 10-10 14 18", 1], ["M174 104h50M174 122h34"]]],
    search: ["Search", [[R(34, 66, 232, 58, 29)], [C(74, 92, 13), 1], ["M84 102l12 12", 1], ["M116 95h92"], ["M60 148h180M60 168h110"], ["M60 26h64M60 44h34"]]],
    chat: ["A chat", [["M56 26h118a14 14 0 0 1 14 14v46a14 14 0 0 1-14 14H98l-26 22v-22H56a14 14 0 0 1-14-14V40a14 14 0 0 1 14-14z"], ["M66 52h94M66 74h56"], ["M208 82h36a14 14 0 0 1 14 14v40a14 14 0 0 1-14 14h-10v20l-24-20h-68a14 14 0 0 1-14-14v-14", 1], ["M176 118h54", 1]]],
    link: ["Your link", [["M132 118l-20 20a34 34 0 0 1-48-48l34-34a34 34 0 0 1 48 0"], ["M168 72l20-20a34 34 0 0 1 48 48l-34 34a34 34 0 0 1-48 0", 1], ["M126 118l48-46"]]],
    money: ["Money", [[R(38, 44, 200, 108, 14)], [C(138, 98, 26), 1], ["M60 66v0M216 130v0"], ["M58 98h22M196 98h22"], ["M262 66v92a14 14 0 0 1-14 14H64"]]],
    delivery: ["Delivery", [["M28 48h138v92H28z"], ["M166 78h46l34 34v28h-80z"], ["M204 78v34h42"], [C(74, 146, 17), 1], [C(206, 146, 17), 1], ["M52 74h54M52 94h34"]]],
    location: ["A place", [["M150 24a48 48 0 0 1 48 48c0 34-48 84-48 84s-48-50-48-84a48 48 0 0 1 48-48z"], [C(150, 72, 18), 1], ["M84 132l-42 14v28l74-14 68 14 74-14v-28l-42-14"]]],
    calendar: ["A day or a plan", [[R(62, 34, 176, 138, 14)], ["M62 74h176M104 20v28M196 20v28"], ["M92 100h20M140 100h20M188 100h20M92 126h20M188 126h20M92 150h20"], ["M136 136l12 12 22-26", 1]]],
    checklist: ["A list of steps", [["M62 46l10 10 18-22", 1], ["M62 96l10 10 18-22", 1], ["M62 146l10 10 18-22", 1], ["M118 48h120M118 98h120M118 148h84"]]],
    camera: ["Take a photo", [["M52 58h42l14-22h84l14 22h42a14 14 0 0 1 14 14v84a14 14 0 0 1-14 14H52a14 14 0 0 1-14-14V72a14 14 0 0 1 14-14z"], [C(150, 112, 34), 1], [C(150, 112, 14)], ["M226 82h8"]]],
    star: ["Good reviews", [["M150 20l24 50 55 7-40 38 10 55-49-27-49 27 10-55-40-38 55-7z", 1], ["M34 40h34M34 62h20M232 40h34M246 62h20"]]],
    warning: ["Be careful", [["M150 24l92 150H58z"], ["M150 76v44M150 144v2", 1]]],
    clock: ["Time", [[C(150, 95, 72)], ["M150 50v46l32 20", 1], ["M150 30v6M150 154v6M85 95h6M209 95h6"]]],
    target: ["The right buyer", [[C(142, 100, 70)], [C(142, 100, 42)], [C(142, 100, 13), 1], ["M142 100l84-76m-26 2h26v26", 1]]],
    shop: ["A shop", [["M60 78v90h180V78"], ["M48 30h204l14 48H34z"], ["M34 78a19 19 0 0 0 39 0a19 19 0 0 0 39 0a19 19 0 0 0 38 0a19 19 0 0 0 38 0a19 19 0 0 0 39 0a19 19 0 0 0 39 0", 1], [R(84, 118, 48, 50, 4)], [R(160, 118, 56, 30, 4)]]],
    share: ["Share it", [[C(86, 95, 22), 1], [C(212, 42, 22)], [C(212, 148, 22)], ["M106 86l86-36M106 104l86 36"]]],
    growth: ["It grows", [["M42 20v148h222"], [R(70, 118, 30, 50, 5)], [R(120, 92, 30, 76, 5)], [R(170, 62, 30, 106, 5)], [R(220, 32, 30, 136, 5), 1]]],
    question: ["A question", [["M66 24h168a16 16 0 0 1 16 16v88a16 16 0 0 1-16 16h-76l-36 28v-28H66a16 16 0 0 1-16-16V40a16 16 0 0 1 16-16z"], ["M132 68a18 18 0 1 1 26 16c-6 4-8 7-8 14M150 116v2", 1]]],
    order: ["An order", [["M76 62h148l12 110H64z"], ["M114 84V52a36 36 0 0 1 72 0v32"], ["M124 126l18 18 34-36", 1]]],
  };
  const P2 = {}; const pathOf = d => P2[d] || (P2[d] = new Path2D(d));
  const svg = k => { const D = DRAW[k]; return D ? '<svg viewBox="0 0 300 190" fill="none" stroke-width="7" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">' + D[1].map(p => '<path d="' + p[0] + '" stroke="' + (p[1] ? VIO : "currentColor") + '"/>').join("") + "</svg>" : ""; };

  let fontP = null;
  function fonts() {
    if (!fontP) fontP = (async () => {
      if (!document.getElementById("zsfont")) { const l = document.createElement("link"); l.id = "zsfont"; l.rel = "stylesheet"; l.href = "https://fonts.googleapis.com/css2?family=Plus+Jakarta+Sans:wght@500;700;800&display=swap"; const p = new Promise(r => { l.onload = l.onerror = r; setTimeout(r, 5000); }); document.head.appendChild(l); await p; }
      await Promise.all(["500", "700", "800"].map(w => document.fonts.load(w + " 60px 'Plus Jakarta Sans'").catch(() => {})).concat([document.fonts.load("800 60px Cairo", "سلام").catch(() => {}), document.fonts.load("700 60px Amiri", "سلام").catch(() => {})]));
    })();
    return fontP;
  }
  // an ayah in the Mushaf's script needs a font that has every one of its marks
  const arF = t => (/[\u0670\u0671\u06D6-\u06ED]/.test(t || "") ? "Amiri, 'Amiri Quran', serif" : "Cairo, Amiri");
  // one Arabic font for the whole video: if any of it is an ayah, all of it is Amiri
  const oneF = G => (G.arf || (G.arf = arF(G.map(g => (Array.isArray(g) ? g.map(w => w[2]).join(" ") : g.t)).join(" "))));
  const clamp = (v, a, b) => Math.max(a, Math.min(b, v)), ease = x => { x = clamp(x, 0, 1); return x * x * (3 - 2 * x); }, mix = (a, b, k) => a + (b - a) * k;
  const rr = (c, x, y, w, h, r) => { c.beginPath(); c.roundRect ? c.roundRect(x, y, w, h, r) : c.rect(x, y, w, h); };
  const rtlOf = t => { const m = /[A-Za-z\u0600-\u06FF]/.exec(t || ""); return !!m && /[\u0600-\u06FF]/.test(m[0]); };
  function mark(c, x, y, s, a) {   // the ZA mark, s wide
    const k = s / 597.4; c.save(); if (a != null) c.globalAlpha = a; c.translate(x, y); c.scale(k, k); c.translate(-235.7, -175.7); c.translate(80, 314.286); c.scale(0.879121, 0.879121);
    c.fillStyle = INK; c.fill(M1, "evenodd"); c.fillStyle = VIO; c.fill(M2, "evenodd"); c.restore();
  }
  function wrap(c, text, w) { const out = []; let ln = ""; for (const x of String(text || "").trim().split(/\s+/)) { const t = ln ? ln + " " + x : x; if (ln && c.measureText(t).width > w) { out.push(ln); ln = x; } else ln = t; } if (ln) out.push(ln); return out; }
  function fit(c, text, weight, size, min, w, lines) { let L; const fam = rtlOf(text) ? arF(text) : FONT; for (; ; size -= 4) { c.font = weight + " " + size + "px " + fam; L = wrap(c, text, w); if (size <= min || (L.length <= lines && L.every(l => c.measureText(l).width <= w))) return { size, L: L.slice(0, lines) }; } }

  // ---- photos ----
  const pics = {}, waiting = {};
  function pic(url) {
    if (pics[url]) return Promise.resolve(pics[url]);
    return waiting[url] || (waiting[url] = new Promise(res => { const i = new Image(); if (!/^blob:/.test(url)) i.crossOrigin = "anonymous"; i.onload = () => { pics[url] = i; res(i); }; i.onerror = () => { delete waiting[url]; res(null); }; i.src = url; }));
  }
  function cover(c, im, x, y, w, h, fx, fy) { const iw = im.videoWidth || im.naturalWidth || im.width, ih = im.videoHeight || im.naturalHeight || im.height, s = Math.max(w / iw, h / ih), dw = iw * s, dh = ih * s; c.drawImage(im, x + (w - dw) * (fx == null ? 0.5 : fx), y + (h - dh) * (fy == null ? 0.5 : fy), dw, dh); }
  let tiny = null;
  function soft(c, im, x, y, w, h) {   // a soft copy behind, so no space is left empty
    if (!tiny) tiny = document.createElement("canvas"); tiny.width = 24; tiny.height = Math.max(4, Math.round(24 * h / w)); const g = tiny.getContext("2d"); cover(g, im, 0, 0, tiny.width, tiny.height);
    c.imageSmoothingEnabled = true; c.imageSmoothingQuality = "high"; c.drawImage(tiny, x - w * 0.05, y - h * 0.05, w * 1.1, h * 1.1); c.fillStyle = "rgba(14,16,19,.45)"; c.fillRect(x, y, w, h);
  }
  function contain(c, im, x, y, w, h) { const iw = im.videoWidth || im.naturalWidth || im.width, ih = im.videoHeight || im.naturalHeight || im.height, s = Math.min(w / iw, h / ih); c.drawImage(im, x + (w - iw * s) / 2, y + (h - ih * s) / 2, iw * s, ih * s); }

  // ---- when each photo or drawing shows: never over the hook, never over each other ----
  function plan(vis, total, hook) {
    const out = []; let free = hook ? HOOK + 0.4 : 0.4;
    for (const v of (vis || []).slice().sort((a, b) => a.t - b.t)) { const s = Math.max(v.t, free), e = Math.min(s + (v.secs || 4), total - 0.2); if (e - s < 1.4) continue; out.push(Object.assign({}, v, { s, e })); free = e + 0.5; }
    return out;
  }
  function captions(c, groups, t, y0, o) {   // o: another picture size (a wide video): { W, size, max }, drawn straight over the picture
    o = o || {}; const W1 = o.W || W, MX = o.max || 740;
    let g = null; for (let i = 0; i < groups.length; i++) { const G = groups[i], nx = groups[i + 1], end = Math.min(G[G.length - 1][1] + 0.5, nx ? nx[0][0] - 0.02 : 1e9); if (t >= G[0][0] - 0.06 && t <= end) { g = G; break; } }
    if (!g) return;
    const rtl = rtlOf(g.map(w => w[2]).join(" ")); let size = o.size || 92, L; const least = o.size ? 40 : 56, sp = () => size * (o.W ? 0.44 : 0.4);
    for (; ; size -= 6) { c.font = "800 " + size + "px " + (rtl ? oneF(groups) : FONT); L = [[]]; let w0 = 0; for (const w of g) { const ww = c.measureText(w[2]).width; if (L[L.length - 1].length && w0 + ww > MX) { L.push([]); w0 = 0; } L[L.length - 1].push({ t: w[2], a: w[0], w: ww }); w0 += ww + sp(); } if (size <= least || (L.length <= 2 && L.every(l => l.every(w => w.w <= MX)))) break; }
    L = L.slice(0, 3); let now = null; for (const l of L) for (const w of l) if (t >= w.a - 0.03) now = w;
    const lh = size * 1.32, top = y0 - (L.length - 1) * lh / 2, k = 0.94 + 0.06 * ease((t - g[0][0] + 0.06) / 0.12);
    c.save(); c.direction = rtl ? "rtl" : "ltr"; c.translate(W1 / 2, y0); c.scale(k, k); c.translate(-W1 / 2, -y0); c.textBaseline = "middle"; c.textAlign = "center";
    L.forEach((l, i) => { const lw = l.reduce((n, w) => n + w.w, 0) + sp() * (l.length - 1), y = top + i * lh; let x = rtl ? W1 / 2 + lw / 2 : W1 / 2 - lw / 2;
      for (const w of l) { const cx = rtl ? x - w.w / 2 : x + w.w / 2; if (w === now && !o.plain) { c.fillStyle = VIO; { const p = o.W ? size * 0.17 : 20; rr(c, cx - w.w / 2 - p, y - size * 0.6, w.w + p * 2, size * 1.2, 24 * Math.min(1, size / 80)); }; c.fill(); } if (o.W) { c.shadowColor = w === now ? "transparent" : "rgba(0,0,0,.75)"; c.shadowBlur = size * 0.3; c.shadowOffsetY = 3; } c.fillStyle = o.plain && w === now ? VIO : INK; c.fillText(w.t, cx, y + size * 0.03); c.shadowColor = "transparent"; x += (w.w + sp()) * (rtl ? -1 : 1); } });
    c.restore();
  }
  function card(c, v, t) {
    const k = Math.min(ease((t - v.s) / 0.3), ease((v.e - t) / 0.3)); if (k <= 0) return;
    const x = X, y = 250, w = CW, h = 720; c.save(); c.globalAlpha = k; c.translate(W / 2, y + h / 2); c.scale(0.95 + 0.05 * k, 0.95 + 0.05 * k); c.translate(-W / 2, -(y + h / 2));
    rr(c, x, y, w, h, 60); c.fillStyle = CARD; c.fill(); c.save(); c.clip();
    const im = v.kind === "photo" ? pics[v.url] : null, txt = String(v.text || "").trim(), rtl = rtlOf(txt), fam = rtl ? "Cairo, Amiri" : FONT; c.direction = rtl ? "rtl" : "ltr";
    if (im) {
      const slow = 1 + 0.05 * clamp((t - v.s) / Math.max(1, v.e - v.s), 0, 1); soft(c, im, x, y, w, h);
      c.save(); c.translate(W / 2, y + h / 2); c.scale(slow, slow); c.translate(-W / 2, -(y + h / 2)); contain(c, im, x, y, w, h); c.restore();
      if (txt) { const F = fit(c, txt, 800, 62, 40, w - 110, 2), hh = F.L.length * F.size * 1.22 + 90, g = c.createLinearGradient(0, y + h - hh - 90, 0, y + h); g.addColorStop(0, "rgba(14,16,19,0)"); g.addColorStop(0.45, "rgba(14,16,19,.82)"); g.addColorStop(1, "rgba(14,16,19,.94)"); c.fillStyle = g; c.fillRect(x, y + h - hh - 90, w, hh + 90); c.font = "800 " + F.size + "px " + fam; c.fillStyle = INK; c.textAlign = "center"; c.textBaseline = "top"; F.L.forEach((l, i) => c.fillText(l, W / 2, y + h - hh + 36 + i * F.size * 1.22)); }
    } else {
      const D = DRAW[v.name] || DRAW.checklist, F = txt ? fit(c, txt, 800, 66, 44, w - 130, 2) : { L: [], size: 0 }, th = F.L.length * F.size * 1.25, s = txt ? 2.35 : 2.9, ah = 190 * s, gap = txt ? 34 : 0, y1 = y + (h - ah - gap - th) / 2, x1 = W / 2 - 150 * s;
      c.save(); c.translate(x1, y1); c.scale(s, s); c.lineWidth = 5; c.lineCap = "round"; c.lineJoin = "round";
      const p = clamp((t - v.s) / 0.8, 0, 1) * D[1].length;   // drawn stroke by stroke
      D[1].forEach((d, i) => { const q = ease(p - i); if (q <= 0) return; c.strokeStyle = d[1] ? VIO : INK; c.setLineDash(q < 1 ? [900 * q, 900] : []); c.stroke(pathOf(d[0])); }); c.restore();
      c.font = "800 " + F.size + "px " + fam; c.fillStyle = INK; c.textAlign = "center"; c.textBaseline = "top"; F.L.forEach((l, i) => c.fillText(l, W / 2, y1 + ah + gap + i * F.size * 1.25));
    }
    c.restore(); c.lineWidth = 2; c.strokeStyle = LINE; rr(c, x, y, w, h, 60); c.stroke(); c.restore();
  }
  // Al-Halaqa's own sign (a circle round a book) in the same colours. Lectures carry this name only.
  function ring(c, x, y, r, a) {
    c.save(); c.globalAlpha *= a == null ? 1 : a; c.fillStyle = INK; for (let i = 0; i < 8; i++) { const q = i / 8 * Math.PI * 2; c.beginPath(); c.arc(x + Math.cos(q) * r * 0.82, y + Math.sin(q) * r * 0.82, r * 0.14, 0, Math.PI * 2); c.fill(); }
    c.fillStyle = VIO; c.fillRect(x - r * 0.35, y - r * 0.22, r * 0.32, r * 0.46); c.fillRect(x + r * 0.03, y - r * 0.22, r * 0.32, r * 0.46); c.restore();
  }
  // who is speaking: one name, or [[from, name], ...] when more than one scholar speaks
  const whoL = w => (Array.isArray(w) ? w : w ? [[0, w]] : []).map(q => [q[0], String(q[1] || "").trim()]);
  function whoAt(w, t) { const L = whoL(w); let x = L[0] || [0, ""]; for (const q of L) if (t >= q[0] - 0.02) x = q; return { name: x[1], k: x[0] > 0.05 ? ease((t - x[0]) / 0.35) : 1 }; }
  const whoAll = w => { const N = [...new Set(whoL(w).map(q => q[1]).filter(Boolean))]; return N.length < 2 ? N[0] || "" : N.every(rtlOf) ? N.join(" و") : N.slice(0, -1).join(", ") + " and " + N[N.length - 1]; };
  // the translation under the picture: [start, end, English, Arabic]. Plain words, never in a box: a thin violet line over them.
  function talk(c, L, t, both) {
    let x = null; for (let i = 0; i < (L || []).length; i++) { const q = L[i], nx = L[i + 1], end = Math.min(q[1] + 0.7, nx ? nx[0] - 0.01 : 1e9); if (t >= q[0] - 0.05 && t <= end) { x = q; break; } } if (!x) return;
    const F = fit(c, x[2], 700, 72, 50, CW - 40, 3); let A = []; if (both && x[3]) { c.font = "700 56px Amiri, serif"; A = wrap(c, x[3], CW - 40).slice(0, 2); }
    const lh = F.size * 1.26, al = 84, pad = 0, eh = F.L.length * lh, h = eh + (A.length ? A.length * al + 26 : 0); let y = Math.max(1252, 1392 - h / 2); c.save(); c.fillStyle = VIO; rr(c, W / 2 - 50, y - 38, 100, 8, 4); c.fill(); c.restore();
    const k = 0.95 + 0.05 * ease((t - x[0]) / 0.14); c.save(); c.translate(W / 2, y + h / 2); c.scale(k, k); c.translate(-W / 2, -(y + h / 2));
    c.textAlign = "center"; c.textBaseline = "top"; if (A.length) { c.font = "700 56px Amiri, serif"; c.fillStyle = INK; c.direction = "rtl"; A.forEach((l, i) => c.fillText(l, W / 2, y + 4 + i * al)); y += A.length * al + 26; }
    c.direction = "ltr"; c.font = "700 " + F.size + "px " + FONT; c.fillStyle = INK; F.L.forEach((l, i) => c.fillText(l, W / 2, y + pad + (lh - F.size) / 2 + i * lh)); c.restore();
  }
  // Faceless: the words are the picture. The line being said is bright, the one before and the next are faint, and they move up as he speaks.
  const PG = new WeakMap();
  function page(o) {
    const src = o.subs || o.groups; if (!src) return []; let P = PG.get(src); if (P) return P; P = [];
    if (o.subs) for (const q of src) P.push({ s: q[0], e: q[1], t: q[2], ar: o.both ? q[3] || "" : "" });
    else { let cur = []; const W0 = src.flat(), out = () => { if (cur.length) P.push({ s: cur[0][0], e: cur[cur.length - 1][1], w: cur, t: cur.map(x => x[2]).join(" ") }); cur = []; }; W0.forEach((x, i) => { const n = W0[i + 1]; cur.push(x); if (!n || cur.length >= 9 || /[.!?؟]$/.test(x[2]) || n[0] - x[1] > 0.7 || (cur.length >= 5 && /[,،؛;]$/.test(x[2]))) out(); }); }
    PG.set(src, P); return P;
  }
  function words(c, o, t, y0, y1) {
    const P = page(o), LD = o.subs ? 0.1 : 0.2; if (!P.length) return; let k = 0; while (k + 1 < P.length && t >= P[k + 1].s - LD) k++;
    const size = g => { if (g.h) return; g.rtl = rtlOf(g.t); let z = 92; do { z -= 4; c.font = "800 " + z + "px " + (g.rtl ? oneF(P) : FONT); g.z = z; g.L = [[]]; let x = 0; const sp = c.measureText(" ").width; for (const q of g.w || g.t.split(/\s+/).map(v => [0, 0, v])) { const w = c.measureText(q[2]).width; if (g.L[g.L.length - 1].length && x + w > CW) { g.L.push([]); x = 0; } g.L[g.L.length - 1].push({ t: q[2], a: q[0], x, w }); x += w + sp; } } while (z > 56 && g.L.length > 5); g.lh = z * (g.rtl ? 1.5 : 1.2); g.A = []; if (g.ar) { c.font = "700 66px Amiri, serif"; g.A = wrap(c, g.ar, CW); } g.h = g.L.length * g.lh + (g.A.length ? g.A.length * 100 + 24 : 0); };
    for (let i = Math.max(0, k - 3); i < Math.min(P.length, k + 4); i++) size(P[i]);
    const GAP = 96, mid = (y0 + 1500) / 2, m = k ? ease((t - P[k].s + LD) / 0.3) : 1, shift = k ? (1 - m) * ((P[k - 1].h + P[k].h) / 2 + GAP) : 0;
    const one = (g, y, a) => {
      if (y > y1 || y + g.h < y0 || a <= 0) return; c.save(); const lit = clamp((a - 0.24) / 0.76, 0, 1), tone = (r, g2, b) => "rgb(" + [[14, r], [16, g2], [19, b]].map(q => Math.round(q[0] + (q[1] - q[0]) * a)).join(",") + ")";
      if (lit > 0.01) { c.save(); c.globalAlpha = lit; c.fillStyle = VIO; rr(c, g.rtl ? W - 34 : 22, y + 8, 12, g.h - 16, 6); c.fill(); c.restore(); }   // one thin line beside what is being said
      c.textBaseline = "top"; const R0 = g.rtl ? W - X : X; c.textAlign = g.rtl ? "right" : "left";
      if (g.A.length) { c.font = "700 66px Amiri, serif"; c.fillStyle = tone(250, 249, 246); c.direction = "rtl"; c.textAlign = "right"; c.textBaseline = "middle"; g.A.forEach((l, i) => c.fillText(l, W - X, y + 52 + i * 100)); y += g.A.length * 100 + 24; c.textAlign = g.rtl ? "right" : "left"; }
      c.direction = g.rtl ? "rtl" : "ltr"; c.textBaseline = "middle"; c.font = "800 " + g.z + "px " + (g.rtl ? oneF(P) : FONT);
      let nowW = null; if (g.w && g === P[k]) for (const l of g.L) for (const q of l) if (t >= q.a - 0.03) nowW = q;
      g.L.forEach((l, i) => l.forEach(q => { c.fillStyle = q === nowW ? VIO : g.w && g === P[k] && t < q.a - 0.03 ? tone(112, 119, 129) : tone(250, 249, 246); c.fillText(q.t, R0 + (g.rtl ? -q.x : q.x), y + (i + 0.5) * g.lh); })); c.restore();
    };
    c.save(); c.beginPath(); c.rect(0, y0, W, y1 - y0); c.clip(); const top = mid - P[k].h / 2 + shift; one(P[k], top, 0.28 + 0.72 * m);
    let y = top; for (let i = k - 1; i >= Math.max(0, k - 3); i--) { y -= P[i].h + GAP; one(P[i], y, i === k - 1 ? 0.24 + 0.76 * (1 - m) : 0.24); } y = top + P[k].h + GAP; for (let i = k + 1; i < Math.min(P.length, k + 4); i++) { one(P[i], y, 0.24); y += P[i].h + GAP; }
    for (const [a, b] of [[y0, y0 + 130], [y1, y1 - 130]]) { const g = c.createLinearGradient(0, a, 0, b); g.addColorStop(0, BG); g.addColorStop(1, "rgba(14,16,19,0)"); c.fillStyle = g; c.fillRect(0, Math.min(a, b), W, 130); } c.restore();
  }
  // one frame. o: { hook, vis (from plan), groups, total, all, zoom, focus, fit, end }
  function frame(c, src, o, t) {
    c.save(); c.fillStyle = BG; c.fillRect(0, 0, W, H); const lec = o.brand === "halaqa";
    if (lec) {
      if (!o.faceless) ring(c, 850, 1690, 330, 0.05); ring(c, X + 44, 152, 44); c.fillStyle = INK; c.font = "700 44px " + FONT; c.textAlign = "left"; c.textBaseline = "middle"; c.fillText("Al-Halaqa", X + 110, 152);
      const wn = whoAt(o.who, t), who = wn.name; if (who) { const ar = rtlOf(who); let z = 42; do { c.font = "700 " + z + "px " + (ar ? "Cairo, Amiri" : FONT); z -= 2; } while (z > 22 && c.measureText(who).width > 580); c.save(); c.globalAlpha *= wn.k; c.fillStyle = INK; c.textAlign = "right"; c.direction = ar ? "rtl" : "ltr"; c.fillText(who, W - X, 152); c.restore(); }
    } else { mark(c, 470, 1330, 760, 0.05); mark(c, X, 92, 118); c.fillStyle = INK; c.font = "700 44px " + FONT; c.textAlign = "left"; c.textBaseline = "middle"; c.fillText(o.academy || "ZaMarket Academy", X + 136, 152); }
    const caps = (o.groups && o.groups.length) || (o.subs && o.subs.length), bottom = lec ? (caps ? 1190 : 1480) : caps ? 1330 : 1560, hk = o.hook ? (o.all ? 1 : ease((HOOK - t) / 0.35)) : 0;
    let hb = 250;
    if (o.hook) { const F = lec ? fit(c, o.hook, 800, 84, 56, CW, 2) : fit(c, o.hook, 800, 108, 64, CW, 3); hb = 240 + F.L.length * F.size * 1.13 + 46; if (hk > 0) { const rtl = rtlOf(o.hook); c.save(); c.direction = rtl ? "rtl" : "ltr"; c.globalAlpha = hk; c.font = "800 " + F.size + "px " + (rtl ? arF(o.hook) : FONT); c.fillStyle = INK; c.textBaseline = "top"; c.textAlign = rtl ? "right" : "left"; F.L.forEach((l, i) => c.fillText(l, rtl ? W - X : X, 240 + i * F.size * 1.13)); c.restore(); } }
    if (lec && o.faceless) { words(c, o, t, hb + 20, 1880); c.fillStyle = LINE; c.fillRect(0, H - 18, W, 18); c.fillStyle = VIO; c.fillRect(0, H - 18, W * clamp(t / Math.max(0.1, o.total + (o.end ? END : 0)), 0, 1), 18); c.restore(); return; }
    const v = (o.vis || []).find(z => t >= z.s && t <= z.e), ck = v ? Math.min(ease((t - v.s) / 0.3), ease((v.e - t) / 0.3)) : 0;
    const top = mix(mix(250, hb, hk), 1010, ck), h = bottom - top;
    c.save(); rr(c, X, top, CW, h, 60); c.fillStyle = CARD; c.fill(); c.clip();
    const iw = src && (src.videoWidth || src.width), ih = src && (src.videoHeight || src.height);
    if (iw && ih) {
      const z = o.zoom || 1, whole = o.fit === "whole" || (o.fit !== "fill" && iw / ih > 1.25);
      c.translate(W / 2, top + h / 2); if (whole) soft(c, src, -CW / 2, -h / 2, CW, h);
      c.scale(z, z); if (whole) contain(c, src, -CW / 2, -h / 2, CW, h); else cover(c, src, -CW / 2, -h / 2, CW, h, o.focus, 0.35);
    }
    c.restore(); if (v) card(c, v, t);
    if (o.subs) talk(c, o.subs, t, o.both); else if (caps) captions(c, o.groups, t, lec ? 1366 : 1478, lec ? { plain: true } : null);
    c.fillStyle = LINE; c.fillRect(0, H - 18, W, 18); c.fillStyle = VIO; c.fillRect(0, H - 18, W * clamp(t / Math.max(0.1, o.total + (o.end ? END : 0)), 0, 1), 18);
    c.restore();
  }
  function ending(c, t, o) {
    if (o && o.brand === "halaqa") {   // no selling: the name, and whose words these are
      const a = ease(t / 0.35); c.save(); c.fillStyle = BG; c.fillRect(0, 0, W, H); ring(c, W / 2, 900, 900, 0.035); c.globalAlpha = a; c.translate(0, (1 - a) * 30); ring(c, W / 2, 700, 150); c.textAlign = "center"; c.textBaseline = "top"; c.fillStyle = INK; c.font = "800 104px " + FONT; c.fillText("Al-Halaqa", W / 2, 910);
      let y = 1070; const who = whoAll(o.who); if (who) { c.font = "500 40px " + FONT; c.fillStyle = INK3; c.fillText("From a lecture by", W / 2, y); y += 66; const F = fit(c, who, 700, 58, 38, 900, 3); c.fillStyle = INK; c.direction = rtlOf(who) ? "rtl" : "ltr"; F.L.forEach(l => { c.fillText(l, W / 2, y); y += F.size * 1.25; }); c.direction = "ltr"; }
      c.restore(); c.fillStyle = VIO; c.fillRect(0, H - 18, W, 18); return;
    }
    const a = ease(t / 0.35), up = (1 - a) * 40; c.save(); c.fillStyle = BG; c.fillRect(0, 0, W, H); mark(c, -260, 1000, 1500, 0.04); c.globalAlpha = a; c.translate(0, up);
    mark(c, 300, 330, 480); c.textAlign = "center"; c.textBaseline = "top";
    const T = fit(c, (o && o.endTitle) || "Learn the whole lesson, free", 800, 108, 70, 900, 3); let y = 830; c.fillStyle = INK; T.L.forEach(l => { c.fillText(l, W / 2, y); y += T.size * 1.15; });
    y += 34; c.font = "500 52px " + FONT; c.fillStyle = INK2; wrap(c, "Join as a ZaMarket affiliate and get the full training.", 840).forEach(l => { c.fillText(l, W / 2, y); y += 74; });
    y += 44; c.font = "800 62px " + FONT; const u = "zamarket.shop/affiliates", uw = c.measureText(u).width + 100; c.fillStyle = VIO; rr(c, (W - uw) / 2, y, uw, 134, 40); c.fill(); c.fillStyle = INK; c.textBaseline = "middle"; c.fillText(u, W / 2, y + 70); c.textBaseline = "top";
    y += 180; c.font = "500 38px " + FONT; c.fillStyle = INK3; c.fillText("Commission on completed sales.", W / 2, y); c.fillText("No guaranteed earnings.", W / 2, y + 54);
    c.restore(); c.fillStyle = VIO; c.fillRect(0, H - 18, W, 18);
  }

  // ---- the shop's own products (public list: name and photos only) ----
  const ZM = "https://nwigwmnkmmwhgnvrzhdd.supabase.co", ZKEY = "sb_publishable_oBOUvncKIVUtpHjLCUsEtA_H7HB9lA-";
  let prodP = null;
  function products() {
    if (!prodP) prodP = fetch(ZM + "/rest/v1/public_products?select=name,slug,category,images&status=eq.published&order=name", { headers: { apikey: ZKEY } }).then(r => (r.ok ? r.json() : Promise.reject(new Error("list")))).then(L => L.map(p => ({ name: p.name, slug: p.slug, category: p.category || "", images: (p.images || []).filter(u => typeof u === "string" && u.startsWith(ZM + "/storage/v1/object/public/")) })).filter(p => p.images.length)).catch(e => { prodP = null; throw e; });
    return prodP;
  }
  // ---- words ----
  const SAY = [[/^za+r?[\s-]?markets?$/i, "ZaMarket"], [/^zed[\s-]?market$/i, "ZaMarket"]];
  function fixNames(words) {   // the brand is always spelled ZaMarket, however it was heard
    const out = []; for (let i = 0; i < words.length; i++) {
      const w = words[i], nx = words[i + 1], strip = s => String(s).replace(/^[^\p{L}\d]+|[^\p{L}\d]+$/gu, ""), tail = s => (/[^\p{L}\d]+$/u.exec(s) || [""])[0];
      if (nx && SAY.some(x => x[0].test(strip(w[2]) + " " + strip(nx[2])))) { out.push([w[0], nx[1], "ZaMarket" + tail(nx[2])]); i++; continue; }
      if (SAY.some(x => x[0].test(strip(w[2])))) { out.push([w[0], w[1], "ZaMarket" + tail(w[2])]); continue; }
      out.push(w);
    } return out;
  }
  function realign(old, text) {   // corrected captions keep the times they were said at
    const T = String(text || "").trim().split(/\s+/).filter(Boolean); if (!old.length || !T.length) return T.length ? old : [];
    const nz = s => String(s).toLowerCase().replace(/[^\p{L}\d]/gu, ""), n = old.length, m = T.length, D = Array.from({ length: n + 1 }, () => new Uint16Array(m + 1));
    for (let i = n - 1; i >= 0; i--) for (let j = m - 1; j >= 0; j--) D[i][j] = nz(old[i][2]) === nz(T[j]) ? D[i + 1][j + 1] + 1 : Math.max(D[i + 1][j], D[i][j + 1]);
    const P = []; for (let i = 0, j = 0; i < n && j < m;) { if (nz(old[i][2]) === nz(T[j])) { P.push([i, j]); i++; j++; } else if (D[i + 1][j] >= D[i][j + 1]) i++; else j++; }
    const out = []; let pi = -1, pj = -1;
    for (const [i, j] of P.concat([[n, m]])) {
      const k = j - pj - 1;
      if (k > 0) { const gone = old.slice(pi + 1, i), a = gone.length ? gone[0][0] : pi >= 0 ? old[pi][1] : old[0][0], b = gone.length ? gone[gone.length - 1][1] : i < n ? old[i][0] : old[n - 1][1] + 0.3 * k, st = Math.max(0.05, (b - a) / k); for (let q = 0; q < k; q++) out.push([a + st * q, a + st * (q + 1), T[pj + 1 + q]]); }
      if (i < n) out.push([old[i][0], old[i][1], T[j]]); pi = i; pj = j;
    } return out;
  }
  // without the AI: a drawing where a word clearly calls for one
  const HINT = [["post_reply", /^(reply|replies|inbox|comment|comments)$/i], ["group", /^(group|groups)$/i], ["search", /^(search|searching|find|finding)$/i], ["link", /^links?$/i], ["delivery", /^(deliver|delivery|delivered)$/i], ["camera", /^(photo|photos|picture|pictures)$/i], ["money", /^(money|commission|kwacha|paid)$/i], ["location", /^(town|area|location|lusaka)$/i], ["target", /^(buyer|buyers|customer|customers)$/i], ["chat", /^(whatsapp|chat|message|messages)$/i], ["order", /^(order|orders)$/i], ["clock", /^(time|daily|every day|minutes)$/i], ["warning", /^(mistake|mistakes|careful|never)$/i]];
  function guess(words, a, b) {
    const out = [], used = {}; let last = a + 0.5;
    for (const w of words || []) { if (w[0] < a + 3.8 || w[0] > b - 2.5 || out.length >= 3 || w[0] < last) continue; const k = HINT.find(h => h[1].test(String(w[2]).replace(/[^\p{L}\d]/gu, "")) && !used[h[0]]); if (k) { used[k[0]] = 1; out.push({ at: w[0], secs: 3.5, kind: "draw", name: k[0], text: "" }); last = w[0] + 7; } }
    return out;
  }
  // ---- a video of you talking (wide or tall): the title at the start, the line along the bottom, the closing card ----
  function title(c, text, t, w, h) {
    const k = Math.min(ease(t / 0.4), ease((3.6 - t) / 0.35)); if (!text || k <= 0) return;
    const wide = w > h, rtl = rtlOf(text), x = wide ? 120 : X, F = fit(c, text, 800, wide ? 96 : 100, 56, wide ? 1500 : 860, 3), lh = F.size * 1.14, hh = F.L.length * lh, y = (wide ? h - 110 : h - 420) - hh;
    c.save(); c.globalAlpha = k; const g = c.createLinearGradient(0, y - 220, 0, h); g.addColorStop(0, "rgba(14,16,19,0)"); g.addColorStop(0.5, "rgba(14,16,19,.8)"); g.addColorStop(1, "rgba(14,16,19,.94)"); c.fillStyle = g; c.fillRect(0, y - 220, w, h - y + 220);
    c.translate(0, (1 - ease(t / 0.4)) * 40); c.fillStyle = VIO; rr(c, rtl ? w - x - 110 : x, y - 44, 110, 12, 6); c.fill();
    c.direction = rtl ? "rtl" : "ltr"; c.font = "800 " + F.size + "px " + (rtl ? arF(o.hook) : FONT); c.fillStyle = INK; c.textBaseline = "top"; c.textAlign = rtl ? "right" : "left"; F.L.forEach((l, i) => c.fillText(l, rtl ? w - x : x, y + i * lh)); c.restore();
  }
  function line(c, p, w, h) { c.fillStyle = "rgba(255,255,255,.18)"; c.fillRect(0, h - 10, w, 10); c.fillStyle = VIO; c.fillRect(0, h - 10, w * clamp(p, 0, 1), 10); }
  const OUT = 2.6;
  function outro(c, t, w, h, academy) {
    const a = ease(t / 0.4), s = w > h ? 420 : 480; c.save(); c.fillStyle = BG; c.fillRect(0, 0, w, h); mark(c, w * 0.42, h * 0.3, w > h ? 1300 : 1200, 0.05);
    c.globalAlpha = a; c.translate(0, (1 - a) * 30); mark(c, (w - s) / 2, h / 2 - s * 0.55 - 40, s); c.textAlign = "center"; c.textBaseline = "top"; c.fillStyle = INK; c.font = "800 76px " + FONT; c.fillText(academy || "ZaMarket Academy", w / 2, h / 2 + 88); c.fillStyle = "#B9A8FF"; c.font = "700 44px " + FONT; c.fillText("zamarket.shop", w / 2, h / 2 + 194); c.restore();
  }
  window.ZS = { whoAt, whoAll, talk, ring, fit, ease, rr, captions, title, line, outro, OUT, END, DRAW, svg, fonts, mark, pic, pics, plan, frame, ending, products, fixNames, realign, guess, W, H };
})();
