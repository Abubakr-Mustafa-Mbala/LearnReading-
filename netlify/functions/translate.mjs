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
  // Shorts of a talk: the lines follow each other, and the ones quoting the Qur'an or a hadith are marked so a person can check them
  if (b.mode === "talk") {
    const L = lines.slice(0, 40), before = String(b.before || "").slice(-1500);
    const sysT = "You translate an Islamic scholar's talk into " + to + " subtitles. The lines are one continuous talk, cut where the speaker paused, and were written down by a machine that may have misheard a word.\n"
      + "Translate the meaning faithfully and completely in clear, natural " + to + ". Never add, soften, explain, summarise or leave anything out, and never put in an opinion of your own. Read all the lines first, so each one makes sense with the ones around it, but keep each line's meaning on its own line.\n"
      + "Write Allah, Qur'an, Sunnah, hadith, tawhid, shirk, bid'ah, salah and names of people in their usual " + to + " spelling. Write ﷺ after the Prophet's name only where the speaker says the salutation. Translate a verse or hadith as its meaning.\n"
      + "For each line also give kind: \"quran\" if it quotes any part of a verse, \"hadith\" if it quotes a hadith, otherwise \"\"; and sure: false if a word looks misheard or the meaning is doubtful, otherwise true.\n"
      + "Reply with JSON: {\"lines\":[{\"t\":\"\",\"kind\":\"\",\"sure\":true}]} with exactly " + L.length + " items in the same order.";
    const model = env("TRANSLATE_MODEL") || "gpt-4.1", thinking = /^(gpt-5|o\d)/.test(model);
    const rq = await fetch("https://api.openai.com/v1/chat/completions", { method: "POST", headers: { authorization: "Bearer " + key, "content-type": "application/json" },
      body: JSON.stringify(Object.assign({ model, response_format: { type: "json_object" }, messages: [{ role: "system", content: sysT }, { role: "user", content: JSON.stringify({ said_just_before: before, lines: L }) }] }, thinking ? {} : { temperature: 0.1 })) }).catch(() => null);
    const dt = rq ? await rq.json().catch(() => ({})) : {};
    if (!rq || !rq.ok) return json({ error: "ai", status: rq ? rq.status : 0, msg: String((dt.error && dt.error.message) || "").slice(0, 200) }, 502);
    let o = []; try { o = JSON.parse(dt.choices[0].message.content).lines || []; } catch (e) {}
    if (o.length !== L.length) return json({ error: "ai", msg: "count" }, 502);   // never let a line land under the wrong words
    return json({ talk: o.map(x => ({ t: String((x && x.t) || "").slice(0, 600), kind: x && (x.kind === "quran" || x.kind === "hadith") ? x.kind : "", sure: !(x && x.sure === false) })) });
  }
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
