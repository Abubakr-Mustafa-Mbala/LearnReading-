// Background helper: shows the class's phone notifications, even when the app is closed.
self.addEventListener("install", () => self.skipWaiting());
self.addEventListener("activate", e => e.waitUntil(self.clients.claim()));
// in the language this phone chose in the app (the app keeps the words here for it)
async function inMyLanguage(d) {
  try {
    const c = await caches.open("rc-i18n"), r = await c.match("/__i18n"); if (!r) return d;
    const j = await r.json(), D = j && j.d; if (!j || j.lang === "en" || !D) return d;
    const word = t => { const n = [], k = String(t || "").replace(/\s+/g, " ").trim().replace(/\d+(?:[.,:]\d+)*/g, m => { n.push(m); return "{#}"; }); const v = D[k]; if (!v) return null; let i = 0; return v.replace(/\{#\}/g, () => (i < n.length ? n[i++] : "")); };
    const any = t => { if (!t) return t; const w = word(t); if (w) return w; const m = String(t).match(/^(.{2,40}?)(: | · )([\s\S]*)$/); if (m) { const h1 = D[m[1] + m[2].trimEnd()], h2 = word(m[1]); if (h1) return h1 + " " + (word(m[3]) || m[3]); if (h2) return h2 + m[2] + (word(m[3]) || m[3]); } return t; };
    const fill = (k, v) => { const t = k && D[k]; if (!t) return null; return t.replace(/\{([a-z]+)\}/g, (m, x) => (v && v[x] != null ? (D[v[x]] || v[x]) : m)); };
    return Object.assign({}, d, { title: fill(d.tk, d.tv) || any(d.title), body: fill(d.bk, d.bv) || any(d.body) });
  } catch (x) { return d; }
}
self.addEventListener("push", e => {
  let d = {};
  try { d = e.data ? e.data.json() : {}; } catch (x) { d = { body: e.data ? e.data.text() : "" }; }
  e.waitUntil(inMyLanguage(d).then(t => self.registration.showNotification(t.title || "Al-Halaqa", {
    body: t.body || "", icon: "icon-192.png", badge: "icon-192.png", tag: d.tag || "rc", renotify: true, data: { url: d.url || "./" },
  })));
});
self.addEventListener("notificationclick", e => {
  e.notification.close();
  const url = new URL((e.notification.data && e.notification.data.url) || "./", self.registration.scope).href;
  e.waitUntil(self.clients.matchAll({ type: "window", includeUncontrolled: true }).then(list => {
    for (const c of list) if ("focus" in c) return c.focus();
    return self.clients.openWindow(url);
  }));
});

// ---- offline: the app, its last data, and every recording, picture and book page already seen stay on this phone ----
const SHELL = "rc-shell-v1", MEDIA = "rc-media-v1", DATA = "rc-data-v1";
const READ_RPC = /\/rest\/v1\/rpc\/(whoami|schema_version|qa_status|qa_public|qa_mine|my_academies|has_teacher|academy_public|my_courses)(\?|$)/;
const hash = s => { let h = 5381; for (let i = 0; i < s.length; i++) h = ((h << 5) + h + s.charCodeAt(i)) | 0; return (h >>> 0).toString(36); };
self.addEventListener("fetch", e => {
  const r = e.request; let u; try { u = new URL(r.url); } catch (x) { return; }
  if (r.method === "GET" && u.pathname.indexOf("/storage/v1/object/public/") >= 0) { e.respondWith(media(e, r)); return; }
  if (u.pathname.indexOf("/rest/v1/") >= 0 && (r.method === "GET" || (r.method === "POST" && READ_RPC.test(u.pathname)))) { e.respondWith(data(r)); return; }
  if (r.method !== "GET") return;
  if (r.mode === "navigate" && u.origin === self.location.origin && (/^\/q\//.test(u.pathname) || /\/ask(\.html)?$/.test(u.pathname))) return;   // the question form is a page of its own: never swapped for the app, never kept as the app
  if (r.mode === "navigate" && u.origin === self.location.origin) { e.respondWith(page(e, r)); return; }
  if ((u.origin === self.location.origin && u.pathname.indexOf("/.netlify/") < 0 && /\.(js|json|webmanifest|png|svg|glb|bin)$/.test(u.pathname)) || /(^|\.)(cdn\.jsdelivr\.net|fonts\.googleapis\.com|fonts\.gstatic\.com)$/.test(u.host)) { e.respondWith(fresh(r)); return; }
});
// the app's page: the copy kept on this phone opens at once, and the newest is fetched in the background for next time.
// (Waiting for the whole app over a slow connection on every open is what made it slow to start.)
async function page(e, r) {
  const c = await caches.open(SHELL), hit = await c.match("/__page");
  const net = fetch(r).then(res => { if (res.ok) { const changed = hit && (res.headers.get("etag") || res.headers.get("content-length")) !== (hit.headers.get("etag") || hit.headers.get("content-length")); c.put("/__page", res.clone()); if (changed) tellUpdated(); } return res; }).catch(() => null);
  // the newest app when it arrives quickly; the phone's copy only if the internet is slow (under 4 seconds) or off
  if (hit) { e.waitUntil(net); const quick = await Promise.race([net, new Promise(ok => setTimeout(() => ok(null), 4000))]); return quick || hit; }
  return (await net) || Response.error();
}
// a newer app arrived in the background: the open app can offer to use it
async function tellUpdated() { try { for (const w of await self.clients.matchAll({ type: "window" })) w.postMessage({ rcUpdated: true }); } catch (x) {} }
// scripts and fonts: straight from the phone, refreshed in the background
async function fresh(r) {
  const c = await caches.open(SHELL), hit = await c.match(r);
  const net = fetch(r).then(res => { if (res && (res.ok || res.type === "opaque")) c.put(r, res.clone()); return res; }).catch(() => null);
  return hit || (await net) || Response.error();
}
// the class's data: the newest when there's a connection; offline, what was seen last
async function data(r) {
  const c = await caches.open(DATA); let key = r.url;
  if (r.method === "POST") { const b = await r.clone().text().catch(() => ""); key = r.url + (r.url.indexOf("?") >= 0 ? "&" : "?") + "__b=" + hash(b); }
  try { const res = await fetch(r); if (res.ok) c.put(new Request(key), res.clone()).catch(() => {}); return res; }
  catch (x) { const hit = await c.match(key); if (hit) return hit; throw x; }
}
// a recording or picture: from the phone if it's kept; else from the internet (and kept for next time)
async function media(e, r) {
  const c = await caches.open(MEDIA), key = r.url.split("#")[0], range = r.headers.get("range");
  const hit = await c.match(key);
  if (hit) return range ? partial(hit, range) : hit;
  if (range) { e.waitUntil(keep(c, key)); return fetch(r); }   // playing starts at once; the whole file is kept in the background
  try { const res = await fetch(key); if (res.ok && res.status === 200 && +(res.headers.get("content-length") || 0) < 80e6) c.put(key, res.clone()).catch(() => {}); return res; }
  catch (x) { return fetch(r); }
}
async function keep(c, key) { try { if (await c.match(key)) return; const res = await fetch(key); if (res.ok && res.status === 200 && +(res.headers.get("content-length") || 0) < 80e6) await c.put(key, res); } catch (x) {} }
async function partial(res, range) {
  const buf = await res.clone().arrayBuffer(), n = buf.byteLength, m = /bytes=(\d*)-(\d*)/.exec(range || "");
  let a = m && m[1] ? +m[1] : 0, b = m && m[2] ? +m[2] : n - 1; if (m && !m[1] && m[2]) { a = Math.max(0, n - +m[2]); b = n - 1; }
  if (a >= n) return new Response(null, { status: 416, headers: { "Content-Range": "bytes */" + n } });
  b = Math.min(b, n - 1);
  return new Response(buf.slice(a, b + 1), { status: 206, headers: { "Content-Type": res.headers.get("content-type") || "application/octet-stream", "Content-Range": "bytes " + a + "-" + b + "/" + n, "Content-Length": String(b - a + 1), "Accept-Ranges": "bytes" } });
}
// the app asks: is this class kept, and how much is there
self.addEventListener("message", e => {
  const d = e.data || {};
  if (d.t === "forget-data") e.waitUntil(caches.delete(DATA));
});
