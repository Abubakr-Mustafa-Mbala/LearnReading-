// Netlify Function: translating subtitle lines (for the clips studio). Uses OpenAI.
// Netlify environment variables: OPENAI_API_KEY (needed), SUPABASE_URL and SUPABASE_KEY (to check who is asking).
// Paid tools are yours: you, your own media manager when you allow it, or an academy you've given the clips studio to.
export default async (req) => {
  const json = (o, status = 200) => new Response(JSON.stringify(o), { status, headers: { "content-type": "application/json" } });
  if (req.method !== "POST") return json({ error: "post only" }, 405);
  const env = k => (process.env[k] || "").trim();
  const key = env("OPENAI_API_KEY");
  if (!key) return json({ off: true });
  const auth = req.headers.get("authorization") || "";
  const url = env("SUPABASE_URL").replace(/\/+$/, ""), anon = env("SUPABASE_KEY");
  if (!/^Bearer \S+/.test(auth) || !url || !anon) return json({ error: "sign in" }, 401);
  const w = await fetch(url + "/rest/v1/rpc/whoami", { method: "POST", headers: { apikey: anon, authorization: auth, "content-type": "application/json" }, body: "{}" }).then(r => (r.ok ? r.json() : null)).catch(() => null);
  let ok = !!w && (w.owner === true || w.paid === true || (w.owner === undefined && w.teacher === true));
  if (!ok && w && (w.teacher || w.media) && w.org) {
    const o = await fetch(url + "/rest/v1/orgs?id=eq." + encodeURIComponent(w.org) + "&select=settings", { headers: { apikey: anon, authorization: auth } }).then(r => (r.ok ? r.json() : [])).catch(() => []);
    ok = !!(o[0] && o[0].settings && o[0].settings.studio === true);
  }
  if (!ok) return json({ error: "owner only" }, 403);
  let b = {};
  try { b = await req.json(); } catch (e) { return json({ error: "bad body" }, 400); }
  const lines = Array.isArray(b.lines) ? b.lines.slice(0, 400).map(x => String(x || "").slice(0, 300)) : [];
  const to = String(b.to || "English").slice(0, 40);
  if (!lines.length) return json({ lines: [] });
  const sys = "You translate the subtitle lines of an Islamic lecture or answer into " + to + ". Translate faithfully and plainly, as a careful student of knowledge would. "
    + "Keep the names of Allah, the Prophet (ﷺ) and well-known Islamic terms recognisable. Quote Qur'an and hadith meanings carefully; never add, explain or comment. "
    + "Return JSON: {\"lines\": [...]} with exactly one translated line for each input line, in the same order.";
  const r = await fetch("https://api.openai.com/v1/chat/completions", { method: "POST", headers: { authorization: "Bearer " + key, "content-type": "application/json" },
    body: JSON.stringify({ model: "gpt-4o-mini", temperature: 0.2, response_format: { type: "json_object" }, messages: [{ role: "system", content: sys }, { role: "user", content: JSON.stringify({ lines }) }] }) }).catch(() => null);
  const d = r ? await r.json().catch(() => ({})) : {};
  if (!r || !r.ok) return json({ error: "ai", status: r ? r.status : 0 }, 502);
  let out = [];
  try { out = JSON.parse(d.choices[0].message.content).lines || []; } catch (e) { return json({ error: "ai" }, 502); }
  return json({ lines: lines.map((_, i) => String(out[i] || "")) });
};
