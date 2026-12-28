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
  const lines = Array.isArray(b.lines) ? b.lines.slice(0, 400).map(x => String(x || "").slice(0, 900)) : [];
  const to = String(b.to || "English").slice(0, 40);
  if (!lines.length) return json({ lines: [] });
  // Shorts of a talk: the lines follow each other, and the ones quoting the Qur'an or a hadith are marked so a person can check them
  if (b.mode === "talk") {
    const L = lines.slice(0, 40), nw = L.map(x => x.trim().split(/\s+/).filter(Boolean)), before = String(b.before || "").slice(-1500), ay0 = Array.isArray(b.ayat) ? b.ayat : [], ayat = L.map((x, i) => ({ line: i + 1, verses: (Array.isArray(ay0[i]) ? ay0[i] : []).slice(0, 6).map(q => ({ ref: String((q && q.ref) || "").slice(0, 8), published: String((q && q.published) || "").slice(0, 1500) })) })).filter(x => x.verses.length);
    const sysT = "You translate an Islamic scholar's talk into " + to + " subtitles. The lines are one continuous talk, cut where the speaker paused, and were written down by a machine that may have misheard a word.\n"
      + "Translate the meaning faithfully and completely in clear, natural " + to + ". Never add, soften, explain, summarise or leave anything out, and never put in an opinion of your own. Read all the lines first, so each one makes sense with the ones around it, but keep each line's meaning on its own line.\n"
      + "The " + to + " must appear on the screen at the moment the speaker says it. So cut each line into parts, in the order he speaks. Each part is a short phrase that says what those words say, and nothing he hasn't said yet. The words of each line are numbered: for each part give \"to\", the number of the last word it covers. Parts are usually 2 to 6 spoken words (an order or a warning like وإياك goes with the words that follow it), the numbers go up, and the last part ends on the line's last number. "
      + "Choose a natural " + to + " word order that follows his order where you can. Where that would change or blur the meaning, keep those words together in one longer part: the right meaning always comes first. Read one after the other, the parts of a line must make one correct, complete sentence or phrase, with nothing repeated.\n"
      + "Write Allah, Qur'an, Sunnah, hadith, tawhid, shirk, bid'ah, salah and names of people in their usual " + to + " spelling. Every form of the salutation on the Prophet, also صلى الله عليه وآله وسلم, is written only as ﷺ, once, where the speaker says it. Never write \"and his family and peace\". "
      + "Phrases of praise (جل وعلا, عز وجل, سبحانه وتعالى) are one short phrase, such as \"the Most High\" or \"the Mighty and Majestic\", never cut in two. The first line may begin in the middle of a sentence: translate only what is there. Translate a hadith as its meaning.\n"
      + "A line may come with ayat: the verse he is reciting and a published translation of it. For the words of that verse use the published wording itself, only the part that he recites in that line, and nothing of your own. Its own words around the verse are translated as usual.\n"
      + "For each line also give kind: \"quran\" if it quotes any part of a verse, \"hadith\" if it quotes a hadith, otherwise \"\"; and sure: false if a word looks misheard or the meaning is doubtful, otherwise true.\n"
      + "Reply with JSON: {\"lines\":[{\"parts\":[{\"t\":\"\",\"to\":3}],\"kind\":\"\",\"sure\":true}]} with exactly " + L.length + " items in the same order.";
    const model = env("TRANSLATE_MODEL") || "gpt-4.1", thinking = /^(gpt-5|o\d)/.test(model);
    const rq = await fetch("https://api.openai.com/v1/chat/completions", { method: "POST", headers: { authorization: "Bearer " + key, "content-type": "application/json" },
      body: JSON.stringify(Object.assign({ model, response_format: { type: "json_object" }, messages: [{ role: "system", content: sysT }, { role: "user", content: JSON.stringify({ said_just_before: before, ayat, lines: nw.map(ws => ws.map((w, i) => (i + 1) + ":" + w).join(" ")) }) }] }, thinking ? {} : { temperature: 0.1 })) }).catch(() => null);
    const dt = rq ? await rq.json().catch(() => ({})) : {};
    if (!rq || !rq.ok) return json({ error: "ai", status: rq ? rq.status : 0, msg: String((dt.error && dt.error.message) || "").slice(0, 200) }, 502);
    let o = []; try { o = JSON.parse(dt.choices[0].message.content).lines || []; } catch (e) {}
    if (o.length !== L.length) return json({ error: "ai", msg: "count" }, 502);   // never let a line land under the wrong words
    // p: [English, the last spoken word it covers]. If the numbers don't add up, the line is kept whole, never put in the wrong place.
    const cut = (x, n) => { const P = (Array.isArray(x && x.parts) ? x.parts : []).map(q => [String((q && q.t) || "").trim(), Math.round(+(q && q.to))]).filter(q => q[0]); let last = 0, ok2 = P.length > 0; for (const q of P) { if (!(q[1] > last && q[1] <= n)) ok2 = false; last = q[1]; } if (ok2) P[P.length - 1][1] = n; return { t: (P.length ? P.map(q => q[0]).join(" ") : String((x && x.t) || "").trim()).slice(0, 600), p: ok2 ? P : null, n }; };
    const T = o.map((x, i) => cut(x, nw[i].length)); if (T.some(x => !x.t)) return json({ error: "ai", msg: "empty" }, 502);
    return json({ talk: o.map((x, i) => Object.assign(T[i], { kind: x && (x.kind === "quran" || x.kind === "hadith") ? x.kind : "", sure: !(x && x.sure === false) })) });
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
