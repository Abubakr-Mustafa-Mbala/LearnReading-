/* Videos ZaMarket gives to its affiliates. Each one is finished on the affiliate's own phone:
   the same picture and sound, with THEIR link, QR code and call to action on the closing card.
   Loaded only when the Share page is opened. */
(function () {
  const ZM = "https://nwigwmnkmmwhgnvrzhdd.supabase.co", KEY = "sb_publishable_oBOUvncKIVUtpHjLCUsEtA_H7HB9lA-";
  const W = 1080, H = 1920, FPS = 30, CARD = 5;
  const rpc = async (fn, body) => { const r = await fetch(ZM + "/rest/v1/rpc/" + fn, { method: "POST", headers: { apikey: KEY, "content-type": "application/json" }, body: JSON.stringify(body || {}) }); if (!r.ok) throw new Error("net"); return r.json(); };
  const url = p => (p ? ZM + "/storage/v1/object/public/share-kit/" + p : null);
  const list = () => rpc("share_kit_live");
  const mine = code => (code ? rpc("academy_affiliate", { p_code: code }) : Promise.resolve(null));
  // the affiliate's own short link: zamarket.shop/r/<code>/<page>
  const linkFor = (it, aff) => "https://zamarket.shop/r/" + encodeURIComponent(String(aff.code).toLowerCase()) + (it.slug ? "/" + encodeURIComponent(it.slug) : "");
  // TikTok and Instagram captions can't be tapped, so they point to the bio and give the address to type
  function caption(it, aff, bio) {
    const l = linkFor(it, aff), t = String(it.caption || "{link}"), full = t.includes("{link}") ? t : t + "\n\n{link}";
    return bio ? full.split("\n").map(x => (x.includes("{link}") ? x.replace(/[^\n]*\{link\}[^\n]*/, "") : x)).join("\n").replace(/\n{3,}/g, "\n\n").trim() + "\n\n🔗 Link in bio, or type " + l.replace("https://", "") : full.split("{link}").join(l);
  }
  const photo = src => new Promise(ok => { if (!src) return ok(null); const i = new Image(); i.crossOrigin = "anonymous"; const t = setTimeout(() => ok(null), 9000); i.onload = () => { clearTimeout(t); ok(i); }; i.onerror = () => { clearTimeout(t); ok(null); }; i.src = src; });

  // ---- the closing card (1080 x 1920) ----
  function card(c, Z, o, t) {
    const FONT = "'Plus Jakarta Sans', Inter, -apple-system, 'Segoe UI', sans-serif", a = Z.ease(t / 0.35), P = o.phone ? 850 : 930;
    c.save(); c.fillStyle = "#0E1013"; c.fillRect(0, 0, W, H);
    if (o.photo) {
      const s = Math.max(W / o.photo.width, P / o.photo.height) * (1.02 + 0.03 * Math.min(1, t / 5)), w = o.photo.width * s, h = o.photo.height * s;
      c.save(); c.beginPath(); c.rect(0, 0, W, P); c.clip(); c.drawImage(o.photo, (W - w) / 2, (P - h) / 2, w, h); c.restore();
      const g = c.createLinearGradient(0, P - 420, 0, P); g.addColorStop(0, "rgba(14,16,19,0)"); g.addColorStop(1, "#0E1013"); c.fillStyle = g; c.fillRect(0, P - 420, W, 422);
      const u = c.createLinearGradient(0, 0, 0, 240); u.addColorStop(0, "rgba(14,16,19,.72)"); u.addColorStop(1, "rgba(14,16,19,0)"); c.fillStyle = u; c.fillRect(0, 0, W, 240);
    } else Z.mark(c, 130, 200, 820, 0.09);
    c.globalAlpha = a; c.textAlign = "left"; c.textBaseline = "middle"; c.font = "800 64px " + FONT;
    const bw = c.measureText("ZaMarket").width, lx = (W - bw - 156) / 2; Z.mark(c, lx, 66, 132); c.fillStyle = "#fff"; c.fillText("ZaMarket", lx + 156, 122);
    c.textAlign = "center"; c.textBaseline = "top"; let y = o.photo ? P - 110 : 470;
    if (o.title) { const f = Z.fit(c, o.title, 800, 62, 40, W - 140, 2); c.fillStyle = "#fff"; f.L.slice(0, 2).forEach((l, i) => c.fillText(l, W / 2, y + i * f.size * 1.16)); y += Math.min(2, f.L.length) * f.size * 1.16 + 12; }
    if (o.price) { const f = Z.fit(c, o.price, 800, 78, 46, W - 140, 1); c.fillStyle = "#B9A8FF"; c.fillText(f.L[0], W / 2, y); y += f.size * 1.2 + 8; }
    y = Math.max(y + 16, o.photo ? P + 110 : 860);
    // the call to action
    const f = Z.fit(c, o.cta || "Order it on ZaMarket", 800, 54, 34, W - 250, 1), pop = 1 + 0.03 * Math.sin(Math.max(0, t - 0.5) * 3.4) * (t > 0.5 ? 1 : 0), bwid = Math.min(W - 120, c.measureText(f.L[0]).width + 120);
    c.save(); c.translate(W / 2, y + 60); c.scale(pop, pop); c.fillStyle = "#7C5CFF"; Z.rr(c, -bwid / 2, -60, bwid, 120, 60); c.fill(); c.fillStyle = "#fff"; c.textBaseline = "middle"; c.font = "800 " + f.size + "px " + FONT; c.fillText(f.L[0], 0, 4); c.restore(); y += 164;
    // their QR code and link
    const q = o.phone ? 330 : 390; c.fillStyle = "#fff"; Z.rr(c, W / 2 - q / 2, y, q, q, 34); c.fill(); if (o.qr) { c.imageSmoothingEnabled = false; c.drawImage(o.qr, W / 2 - q / 2 + 24, y + 24, q - 48, q - 48); c.imageSmoothingEnabled = true; } y += q + 34;
    const parts = o.link.replace("https://", ""), cut = parts.indexOf("/r/"), site = parts.slice(0, cut), rest = parts.slice(cut);
    c.textBaseline = "top"; c.fillStyle = "#fff"; c.font = "800 62px " + FONT; c.fillText(site, W / 2, y); y += 74;
    let size = 54; const rows = r => { c.font = "800 " + size + "px " + FONT; if (c.measureText(r).width <= W - 120) return [r]; const out = []; let ln = ""; for (const p of r.split(/(?<=[-/])/)) { if (ln && c.measureText(ln + p).width > W - 120) { out.push(ln); ln = p; } else ln += p; } out.push(ln); return out; };
    let R = rows(rest); while (R.length > 2 && size > 32) { size -= 2; R = rows(rest); } c.fillStyle = "#B9A8FF"; R.slice(0, 3).forEach((l, i) => c.fillText(l, W / 2, y + i * size * 1.18)); y += Math.min(3, R.length) * size * 1.18 + 22;
    if (o.phone) { c.fillStyle = "#fff"; c.font = "700 44px " + FONT; c.fillText((o.name ? "Ask " + o.name + " on WhatsApp: " : "WhatsApp: ") + o.phone, W / 2, y, W - 100); y += 62; }
    c.fillStyle = "#C2C8D0"; c.font = "500 36px " + FONT; c.fillText(o.foot || "Scan the code or type the link", W / 2, Math.min(y + 4, H - 90), W - 100);
    c.restore(); c.textAlign = "left"; c.textBaseline = "alphabetic";
  }

  // A showroom video keeps its own closing scene; only the strip under it, from
  // y 1500 down, becomes THEIRS. t: seconds since the closing scene began.
  function strip(c, Z, o, t) {
    const k = Math.min(1, Math.max(0, (t - 0.8) / 0.6)), y = H + 10 - (H + 10 - 1500) * (1 - Math.pow(1 - k, 4)); if (k <= 0) return;
    const pop = a => { const x = Math.min(1, Math.max(0, (t - 0.8 - a) / 0.45)); return x <= 0 ? 0 : 1 + 2.4 * Math.pow(x - 1, 3) + 1.4 * Math.pow(x - 1, 2); }, F = "'Plus Jakarta Sans', Inter, -apple-system, 'Segoe UI', sans-serif";
    c.save(); c.fillStyle = "#0E1013"; c.fillRect(0, y, W, H - y + 10); c.fillStyle = "#7C5CFF"; c.fillRect(0, y, W, 8); c.textAlign = "left";
    const fit = (text, w, size, most, least) => { let s = size; c.font = w + " " + s + "px " + F; while (c.measureText(text).width > most && s > least) { s--; c.font = w + " " + s + "px " + F; } };
    c.save(); c.translate(64, y + 84); c.scale(pop(0.35), pop(0.35)); fit(o.cta, 800, 54, 640, 28); const w = c.measureText(o.cta).width; c.fillStyle = "#7C5CFF"; Z.rr(c, 0, -54, w + 100, 108, 54); c.fill(); c.textBaseline = "middle"; c.fillStyle = "#fff"; c.fillText(o.cta, 50, 4); c.restore();
    c.textBaseline = "alphabetic"; const line = (text, dy, size, w, col) => { fit(text, w, size, 695, 18); c.fillStyle = col; c.fillText(text, 66, y + dy); };
    line(o.link.replace("https://", ""), 216, 42, 800, "#fff"); line(o.phone ? (o.name ? "Ask " + o.name + " on WhatsApp: " : "WhatsApp: ") + o.phone : "Scan the code or type the link", 270, 32, 700, "#fff"); if (o.foot) line(o.foot, 340, 27, 600, "#A4ABB6");
    const q = pop(0.5); if (q > 0 && o.qr) { c.translate(900, y + 178); c.scale(q, q); c.fillStyle = "#fff"; Z.rr(c, -122, -122, 244, 244, 22); c.fill(); c.imageSmoothingEnabled = false; c.drawImage(o.qr, -108, -108, 216, 216); c.imageSmoothingEnabled = true; }
    c.restore();
  }

  // ---- which way this phone can build a video (budget phones only take sideways sizes, marked "turn 90") ----
  let shapeP = null;
  function shape() {
    if (shapeP) return shapeP;
    return (shapeP = (async () => {
      if (typeof VideoEncoder === "undefined" || typeof VideoFrame === "undefined") return null;
      for (const s of [{ w: 720, h: 1280, rot: 0 }, { w: 1280, h: 720, rot: 90 }, { w: 960, h: 540, rot: 90 }]) for (const codec of ["avc1.64001f", "avc1.4d001f", "avc1.42e01f"]) if (await works(s, codec)) return Object.assign({ codec }, s);
      return null;
    })());
  }
  async function works(s, codec) {
    const cfg = { codec, width: s.w, height: s.h, bitrate: 2800000, framerate: 30 };
    try { if (!(await VideoEncoder.isConfigSupported(cfg)).supported) return false; } catch (e) { return false; }
    return new Promise(res => {
      let n = 0, bad = false, enc; const end = ok => { try { enc.close(); } catch (e) {} res(ok); }, tm = setTimeout(() => end(false), 4000);
      try {
        enc = new VideoEncoder({ output: () => { n++; }, error: () => { bad = true; } }); enc.configure(cfg);
        const c = document.createElement("canvas"); c.width = s.w; c.height = s.h; c.getContext("2d").fillRect(0, 0, s.w, s.h);
        for (let i = 0; i < 3; i++) { const f = new VideoFrame(c, { timestamp: i * 33333, duration: 33333 }); enc.encode(f, { keyFrame: !i }); f.close(); }
        enc.flush().then(() => { clearTimeout(tm); end(!bad && n > 0); }, () => { clearTimeout(tm); end(false); });
      } catch (e) { clearTimeout(tm); end(false); }
    });
  }

  const kept = new Map();
  async function get(path, onP) {
    if (kept.has(path)) return kept.get(path);
    const r = await fetch(url(path)); if (!r.ok) throw new Error("net");
    const all = +r.headers.get("content-length") || 0, rd = r.body && r.body.getReader(); let b;
    if (rd) { const C = []; let n = 0; for (;;) { const { done, value } = await rd.read(); if (done) break; C.push(value); n += value.length; if (all && onP) onP(Math.min(1, n / all)); } b = new Blob(C, { type: r.headers.get("content-type") || "video/mp4" }); } else b = await r.blob();
    if (kept.size > 2) kept.delete(kept.keys().next().value); kept.set(path, b); return b;
  }
  const breathe = () => new Promise(ok => { const c = new MessageChannel(); c.port1.onmessage = () => ok(); c.port2.postMessage(0); });

  // o: { it, aff, sound: "made" | "voice" | "own" | "none", own: Blob, cta, phone, qr(text, px), MB, Z }
  async function make(o, onP) {
    const { it, MB, Z } = o, say = onP || (() => {}), S = await shape(); if (!S) throw new Error("NOENC");
    await Z.fonts().catch(() => {});
    const film = await get(it.file, p => say(p * 0.25, "Getting the video…"));
    const input = new MB.Input({ source: new MB.BlobSource(film), formats: MB.ALL_FORMATS }), vt = await input.getPrimaryVideoTrack(); if (!vt) throw new Error("read");
    if (!(await vt.canDecode())) throw new Error("NOENC");
    const full = await input.computeDuration(), at = Math.max(0.3, Math.min(+it.end_at || full - CARD, full)), total = it.end && it.end.room ? full : Math.max(full, at + CARD - 0.5), frames = Math.ceil(total * FPS);
    const link = linkFor(it, o.aff), E = it.end || {}, X = { photo: await photo(it.photo), title: E.title || "", price: E.price || "", foot: E.foot || "", cta: (o.cta || it.cta || "").trim(), link, phone: o.phone || "", name: o.aff.name || "", qr: o.qr(link, 480) };
    const cv = document.createElement("canvas"); cv.width = S.w; cv.height = S.h; const c = cv.getContext("2d", { alpha: false }), k = (S.rot ? S.h : S.w) / W;
    const place = () => { if (S.rot) c.setTransform(0, -k, k, 0, 0, W * k); else c.setTransform(k, 0, 0, k, 0, 0); };
    const target = new MB.BufferTarget(), out = new MB.Output({ format: new MB.Mp4OutputFormat({ fastStart: "in-memory" }), target });
    const vs = new MB.CanvasSource(cv, { codec: "avc", fullCodecString: S.codec, bitrate: 3000000, keyFrameInterval: 2 }); out.addVideoTrack(vs, S.rot ? { rotation: S.rot, frameRate: FPS } : { frameRate: FPS });
    // the sound: copied exactly as it is, or the affiliate's own voice
    let copy = null, pcm = null, pk = null, as = null;
    if (o.sound === "made" && it.has_sound) copy = await input.getPrimaryAudioTrack();
    else if (o.sound === "voice" && it.voice_file) copy = await new MB.Input({ source: new MB.BlobSource(await get(it.voice_file)), formats: MB.ALL_FORMATS }).getPrimaryAudioTrack();
    else if (o.sound === "own" && o.own) { await MB.aac(); pcm = await voice(o.own, total); }
    if (copy) { pk = new MB.EncodedAudioPacketSource(copy.codec); out.addAudioTrack(pk); } else if (pcm) { as = new MB.AudioBufferSource({ codec: "aac", bitrate: 128000 }); out.addAudioTrack(as); }
    await out.start();
    const sound = (async () => {
      if (as) { await as.add(pcm); as.close(); return; } if (!pk) return;
      const dc = await copy.getDecoderConfig(), sink = new MB.EncodedPacketSink(copy); let first = true;
      for await (const p of sink.packets()) { if (p.timestamp >= total) break; if (p.timestamp < 0) continue; await pk.add(p, first ? { decoderConfig: dc } : undefined); first = false; } pk.close();
    })();
    sound.catch(() => {});
    const sink = new MB.VideoSampleSink(vt); let f0 = 0; try { f0 = await vt.getFirstTimestamp(); } catch (e) {}
    const own = !!E.room, nBody = own ? frames : Math.min(frames, Math.round(at * FPS)); let i = 0;
    const times = (function* () { for (let n = 0; n < nBody; n++) yield f0 + n / FPS + 0.001; })();
    for await (const s of sink.samplesAtTimestamps(times)) {
      if (s) { place(); s.draw(c, 0, 0, W, H); s.close(); if (own && i / FPS >= at) strip(c, Z, X, i / FPS - at); }
      await vs.add(i / FPS, 1 / FPS); i++; if (i % 8 === 0) { say(0.25 + 0.75 * i / frames, "Putting your link in…"); await breathe(); }
    }
    for (; i < frames; i++) { place(); card(c, Z, X, (i - nBody) / FPS); await vs.add(i / FPS, 1 / FPS); if (i % 8 === 0) { say(0.25 + 0.75 * i / frames, "Putting your link in…"); await breathe(); } }
    vs.close(); await sound; await out.finalize(); say(1, "Ready");
    return new Blob([target.buffer], { type: "video/mp4" });
  }
  // a recorded voice: one steady level, as long as the video
  async function voice(blob, secs) {
    const raw = await new OfflineAudioContext(1, 48000, 48000).decodeAudioData(await blob.arrayBuffer()), n = Math.round(secs * 48000), b = new AudioBuffer({ length: n, numberOfChannels: 1, sampleRate: 48000 }), d = b.getChannelData(0), s = raw.getChannelData(0);
    let e = 0, m = 0, pk = 0; for (let i = 0; i < s.length; i += 4) { const a = Math.abs(s[i]); if (a > 0.004) { e += a * a; m++; } if (a > pk) pk = a; }
    const g = m && pk ? Math.min(8, 0.16 / Math.sqrt(e / m), 0.94 / pk) : 1; for (let i = 0; i < Math.min(n, s.length); i++) d[i] = s[i] * g; return b;
  }
  async function preview(cv, o) {   // the closing card as a picture, before anything is made
    const { it, Z } = o; await Z.fonts().catch(() => {}); const E = it.end || {}, link = linkFor(it, o.aff);
    const p = await photo(E.room ? url(E.room) : it.photo), k = cv.width / W, c = cv.getContext("2d"); c.setTransform(k, 0, 0, k, 0, 0);
    if (E.room && p) { c.drawImage(p, 0, 0, W, H); strip(c, Z, { foot: E.foot || "", cta: (o.cta || it.cta || "").trim(), link, phone: o.phone || "", name: o.aff.name || "", qr: o.qr(link, 480) }, 9); return; }
    card(c, Z, { photo: p, title: E.title || "", price: E.price || "", foot: E.foot || "", cta: (o.cta || it.cta || "").trim(), link, phone: o.phone || "", name: o.aff.name || "", qr: o.qr(link, 480) }, 3);
  }
  // ---- a poster: ZaMarket's picture, and under it a strip with THEIR link, QR code and call to action (1080 x 1350) ----
  const PH = 1350, PT = 1144;
  async function poster(cv, o) {
    const { it, Z } = o; await Z.fonts().catch(() => {}); const pic = await photo(url(it.file)); if (!pic) throw new Error("net");
    const link = linkFor(it, o.aff), light = !!(it.end && it.end.light), FONT = "'Plus Jakarta Sans', Inter, -apple-system, 'Segoe UI', sans-serif", b = document.createElement("canvas"), c = b.getContext("2d"); b.width = W; b.height = PH;
    c.drawImage(pic, 0, 0, W, PT); c.fillStyle = light ? "#FAF9F6" : "#0E1013"; c.fillRect(0, PT, W, PH - PT); if (it.end && it.end.night) { c.fillStyle = "#2B3038"; c.fillRect(50, PT, W - 100, 2); }
    const cta = (o.cta || it.cta || "Order it on ZaMarket").trim(), top = PT + (o.phone ? 26 : 40); let size = 40; do { size -= 2; c.font = "800 " + size + "px " + FONT; } while (c.measureText(cta).width > 720 && size > 22);
    c.textBaseline = "middle"; c.textAlign = "left"; c.fillStyle = "#7C5CFF"; Z.rr(c, 50, top, c.measureText(cta).width + 68, 76, 38); c.fill(); c.fillStyle = "#fff"; c.fillText(cta, 84, top + 40);
    c.fillStyle = light ? "#0E1013" : "#fff"; const t = link.replace("https://", ""); let ls = 30; do { ls -= 1; c.font = "700 " + ls + "px " + FONT; } while (c.measureText(t).width > 810 && ls > 17); c.fillText(t, 52, top + (o.phone ? 108 : 114));
    if (o.phone) { c.font = "700 27px " + FONT; c.fillText((o.name || o.aff.name ? "Ask " + (o.name || o.aff.name) + " on WhatsApp: " : "WhatsApp: ") + o.phone, 52, top + 148, 810); }
    c.fillStyle = "#fff"; Z.rr(c, 890, PT + 24, 158, 158, 16); c.fill(); c.imageSmoothingEnabled = false; const q = o.qr(link, 480); c.drawImage(q, 902, PT + 36, 134, 134); c.imageSmoothingEnabled = true;
    cv.width = W; cv.height = PH; cv.getContext("2d").drawImage(b, 0, 0); return cv;
  }
  window.ZK = { list, mine, url, linkFor, caption, make, preview, shape, card, poster };
})();
