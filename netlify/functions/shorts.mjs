// Netlify Function: the studio's writer (long videos and Shorts). Finds the best moments in a transcript, writes hooks,
// titles, descriptions and hashtags, scripts for a Short, and ideas for a channel.
// Netlify environment variables:
//   OPENAI_API_KEY (ChatGPT)   or   ANTHROPIC_API_KEY (Claude)
//   SUPABASE_URL and SUPABASE_KEY (to check it's you, so nobody else can spend the key)
//   SHORTS_MODEL (optional: which model to use)
const RULES = "You help a Muslim teacher and content creator make YouTube videos and short vertical videos (YouTube Shorts, TikTok, Instagram Reels). " +
  "Be accurate and respectful about Islam; never invent hadith, verses or rulings. Never suggest music. Plain, punchy, natural language. " +
  "Reply with JSON only.";

// ZaMarket: the shop's affiliate training, not religious content
const RULES_ZM = "You help ZaMarket (zamarket.shop), an online marketplace in Lusaka, Zambia, turn its affiliate training lessons into short vertical videos and posts. " +
  "Affiliates share product links and earn commission on completed sales. The Shorts should give one useful selling tip and make people want the full free training at zamarket.shop/affiliates. " +
  "Never promise or hint at an income, never invent numbers, results, customers or facts that are not in the transcript, never call it a job. Never suggest music. No religious hashtags. " +
  "Always spell the name ZaMarket. Plain, friendly, natural language for people in Zambia. Reply with JSON only.";
const ZM_PHOTO = /^https:\/\/nwigwmnkmmwhgnvrzhdd\.supabase\.co\/storage\/v1\/object\/public\/[\w\-/.%]+$/;

function prompt(b) {
  if (b.mode === "visuals") {
    return "Below is what is said in one short video, as [start-end] text with times in seconds. Choose where a picture helps the viewer understand a point.\n" +
      "Rules: at most 3 pictures, only where they truly help (0 is fine); none in the first 4 seconds; at least 5 seconds apart. " +
      "Use a product photo only when the speaker names that product or clearly talks about that kind of product: then give product, copied exactly from the PRODUCTS list. Otherwise choose the drawing whose meaning fits what is said. " +
      "For each: at (the second when that point is said, from the times), secs (3 to 5), name (one drawing word from the DRAWINGS list, always give it), product (exact name or empty), " +
      "text (3 to 7 words that sum up the point, using the speaker's own words, no new claims, no prices).\n" +
      'JSON: {"visuals":[{"at":0,"secs":4,"name":"","product":"","text":""}]}\n\nDRAWINGS: ' + (Array.isArray(b.draws) ? b.draws : []).slice(0, 40).join(", ").slice(0, 1500) +
      "\nPRODUCTS: " + (Array.isArray(b.products) ? b.products : []).slice(0, 150).join(" | ").slice(0, 7000) + "\n\nWHAT IS SAID:\n" + (Array.isArray(b.lines) ? b.lines : []).join("\n").slice(0, 6000);
  }
  if (b.mode === "people") {
    const u = (Array.isArray(b.urls) ? b.urls : []).filter(x => ZM_PHOTO.test(String(x))).slice(0, 8); if (!u.length || u.length !== (b.urls || []).length) return null; b.pics = u;
    return "There are " + u.length + " product photos, numbered 1 to " + u.length + " in order. Which of them show any person or part of a person's face or body, including models, mannequins with faces, or people printed on packaging? If unsure, include it.\n" + 'JSON: {"people":[1]}';
  }
  const lang = b.out === "English" ? "The talk will be posted with English subtitles: write every title, hook, reason, description and hashtag in English, whatever language is spoken. Say only what the speaker says." : b.lang === "ar" ? "Write the titles and hooks in Arabic." : "Write in the same language as the transcript (English if unsure).";
  // a scholar's lecture: every point, whole, in the order it is taught. Nothing is chosen for being catchy.
  if (b.mode === "points") {
    const max = Math.max(60, Math.min(180, +b.maxLen || 175));
    return "Below is part of an Islamic lecture with times in seconds, one sentence per line, as [start-end] text. It is being divided into short videos to spread knowledge, not to advertise anything.\n" +
      "Go through it from beginning to end and give every point the speaker teaches in full, one by one, in order. Each video must carry ONE complete point, so that someone who watches only that video understands it correctly.\n" +
      "Rules: start where the point begins (the question, the definition or the statement of the issue), and end only after the speaker has finished it: his evidence, conditions, exceptions and conclusion all belong inside. " +
      "If he mentions an opinion and then answers it, both must be inside, never the opinion alone. Never leave out a part that changes the meaning. Never stop early to make people curious. " +
      `Most points take between 30 and ${max} seconds. If a point honestly needs longer, give its true end anyway. Don't split one point in two. ` +
      "Skip greetings, announcements, asides, and a point that starts before this part or is not finished in it. Don't overlap points. If there is no complete point, return an empty list.\n" +
      lang + "\nFor each give: start and end (seconds, from the times), hook (max 8 words: simply what the point is about, a plain heading, no curiosity tricks), title (max 70 characters, plain and accurate), " +
      "why (max 12 words: what is explained), desc (1 or 2 plain sentences, only what the speaker says), tags (4 to 6 relevant hashtags in one string).\n" +
      'JSON: {"points":[{"start":0,"end":0,"hook":"","title":"","why":"","desc":"","tags":""}]}\n\nLECTURE:\n' + (b.lines || []).join("\n").slice(0, 14000);
  }
  // looking at one point again with what comes before and after it
  if (b.mode === "whole") {
    return "Below is a piece of an Islamic lecture, one sentence per line, as [start-end] text with times in seconds. A short video about \"" + String(b.title || "").slice(0, 120) + "\" is planned from " + (+b.start || 0).toFixed(1) + " to " + (+b.end || 0).toFixed(1) + ".\n" +
      "Would someone who sees only that part understand the speaker's point fully and correctly? Move the start earlier if it opens in the middle of an idea or with a word like 'this' or 'he' that nobody could follow. Move the end later if his evidence, a condition, an exception, his answer to an opinion, or his conclusion comes just after. Don't add the next point. If it is already right, give the same times.\n" +
      "Give start and end (from the times), and ok: false only if it still can't be understood on its own or would give a wrong idea of what the speaker holds.\n" +
      'JSON: {"start":0,"end":0,"ok":true}\n\nLECTURE:\n' + (b.lines || []).join("\n").slice(0, 9000);
  }
  if (b.mode === "moments") {
    const n = Math.max(1, Math.min(8, +b.count || 3)), max = Math.max(20, Math.min(180, +b.maxLen || 55));
    return "Below is a transcript with times in seconds, one sentence per line, as [start-end] text.\n" +
      `Choose the ${n} best self-contained moments to post as Shorts. Each must be between 15 and ${max} seconds long, ` +
      "start at the beginning of a sentence with something that grabs attention (a question, a surprising claim, a strong statement), " +
      "carry ONE clear idea a stranger understands without context, and end on a complete thought. Don't overlap moments. " +
      lang + "\nFor each give: start and end (seconds, from the transcript times), score (1-10, how likely it does well), " +
      "hook (max 8 words, to show big on screen in the first seconds, a curiosity gap, no clickbait lies), " +
      "title (max 70 characters, for the post), why (max 12 words: why it works), desc (2 short sentences for the description), " +
      "tags (5-8 relevant hashtags in one string, include #shorts).\n" +
      'JSON: {"moments":[{"start":0,"end":0,"score":0,"hook":"","title":"","why":"","desc":"","tags":""}]}\n\nTRANSCRIPT:\n' + (b.lines || []).join("\n").slice(0, 12000);
  }
  if (b.mode === "kit" && b.long) {
    return "Write what to post with this YouTube video (" + Math.round((+b.dur || 0) / 60) + " minutes). Its transcript, one sentence per line as [seconds] text:\n" + (b.lines || []).join("\n").slice(0, 12000) + "\nIts working title: \"" + String(b.title || "").slice(0, 120) + "\"\n" +
      "Give: titles (3 options, max 70 characters, clear promise, curiosity without lying), desc (3-5 sentences: what the viewer learns, then a question to drive comments; no hashtags in it), " +
      "chapters (5-12 chapters in order: t = the start in seconds taken from the transcript, title max 40 characters; the first must be t 0 titled like Introduction; each at least 15 seconds apart), " +
      "tags (12-20 YouTube tags separated by commas, mix broad and specific), youtube (3 hashtags in one string), pinned (one pinned comment that starts a discussion), " +
      "time (one short sentence: a good time to post for " + (b.brand === "zamarket" ? "people in Zambia" : "a Muslim audience in Africa and the UK") + "). Same language as the video.\n" +
      'JSON: {"titles":["","",""],"desc":"","chapters":[{"t":0,"title":""}],"tags":"","youtube":"","pinned":"","time":""}';
  }
  if (b.mode === "kit") {
    return "Write what to post with this short video. What's said in it:\n\"" + String(b.text || "").slice(0, 4000) + "\"\nIts working title: \"" + String(b.title || "").slice(0, 120) + "\"\n" +
      "Give: titles (3 options, max 70 characters each, curiosity without lying), desc (2-3 short sentences ending with a question to drive comments), " +
      "youtube (5-8 hashtags in one string, include #shorts), tiktok (5-8 hashtags in one string, mix broad and niche), instagram (8-12 hashtags in one string), " +
      "time (one short sentence: a good time of day to post for " + (b.brand === "zamarket" ? "people in Zambia" : "a Muslim audience in Africa and the UK") + ", and why). " + (b.out === "English" ? "Write everything in English, whatever language is spoken." : "Same language as the video.") + "\n" +
      'JSON: {"titles":["","",""],"desc":"","youtube":"","tiktok":"","instagram":"","time":""}';
  }
  if (b.mode === "script") {
    const secs = Math.max(15, Math.min(1200, +b.secs || 45)), words = Math.round(secs * 2.4);
    if (secs > 120) return "Write an outline and script for a " + Math.round(secs / 60) + "-minute YouTube video about: \"" + String(b.idea || "").slice(0, 600) + "\".\n" +
      "Give: hook (the first 15 seconds: why they must watch to the end), script (an intro of 2-3 sentences, then 3-6 sections each starting with a short heading line in capitals followed by the points to say as short sentences; " +
      "if you mention a verse or hadith give its reference and only if you are sure it is authentic), cta (the closing: a recap line and the next step for the viewer), title (max 70 characters). Same language as the idea.\n" +
      'JSON: {"hook":"","script":"","cta":"","title":""}';
    return "Write a script for a " + secs + "-second vertical video (about " + words + " words spoken) about: \"" + String(b.idea || "").slice(0, 600) + "\".\n" +
      "Structure: hook (one sentence, said in the first 2 seconds, makes people stay: a question, a surprising fact, or a bold statement), " +
      "script (the body: short sentences, one idea, concrete, easy to say out loud; if you mention a verse or hadith give its reference and only if you are sure it is authentic), " +
      "cta (one line: a question for the comments, or a reason to follow), title (max 70 characters). Same language as the idea.\n" +
      'JSON: {"hook":"","script":"","cta":"","title":""}';
  }
  if (b.mode === "ideas") {
    const n = Math.max(3, Math.min(15, +b.n || 10));
    return "Give " + n + " ideas for Shorts for a channel about: \"" + String(b.topic || "").slice(0, 300) + "\". Mix formats: myths vs facts, common mistakes, " +
      "'3 things', quick lessons, questions people ask, stories with a lesson, word of the day; and some longer YouTube videos (full lessons, explainers, series). " +
      "Each: fmt (\"short\" or \"long\"; about a third long), title (max 60 characters) and hook (max 10 words, the first line said). Same language as the topic.\n" +
      'JSON: {"ideas":[{"fmt":"short","title":"","hook":""}]}';
  }
  return null;
}

export default async (req) => {
  const json = (o, status = 200) => new Response(JSON.stringify(o), { status, headers: { "content-type": "application/json" } });
  if (req.method !== "POST") return json({ error: "post only" }, 405);
  const env = k => (process.env[k] || "").trim();
  const openai = env("OPENAI_API_KEY"), claude = env("ANTHROPIC_API_KEY");
  if (!openai && !claude) return json({ off: true });
  const auth = req.headers.get("authorization") || "";
  const url = env("SUPABASE_URL").replace(/\/+$/, ""), anon = env("SUPABASE_KEY");
  if (!/^Bearer \S+/.test(auth) || !url || !anon) return json({ error: "sign in" }, 401);
  const who = await fetch(url + "/auth/v1/user", { headers: { apikey: anon, authorization: auth } }).catch(() => null);
  if (!who || !who.ok) return json({ error: "sign in" }, 401);
  // paid tools are yours alone (and your own media team's, when you allow it)
  const w = await fetch(url + "/rest/v1/rpc/whoami", { method: "POST", headers: { apikey: anon, authorization: auth, "content-type": "application/json" }, body: "{}" }).then(r => (r.ok ? r.json() : null)).catch(() => null);
  if (!w || !(w.owner === true || w.paid === true || (w.owner === undefined && w.teacher === true))) return json({ error: "owner only" }, 403);
  let b = {};
  try { b = await req.json(); } catch (e) { return json({ error: "bad body" }, 400); }
  const p = prompt(b);
  if (!p) return json({ error: "bad mode" }, 400);
  const rules = b.brand === "zamarket" ? RULES_ZM : RULES, pics = b.mode === "people" ? b.pics : [];
  const maxOut = b.mode === "visuals" ? 600 : b.mode === "people" ? 200 : b.mode === "moments" ? 1400 : b.mode === "points" ? 2200 : b.mode === "whole" ? 120 : b.mode === "ideas" ? 1000 : b.mode === "kit" && b.long ? 1400 : b.mode === "script" && +b.secs > 120 ? 2400 : 700;
  let reply = "", fail = null;
  if (openai) {
    const model = env("SHORTS_MODEL") || (b.mode === "whole" ? "gpt-4.1" : "gpt-4.1-mini"), thinking = /^(gpt-5|o\d)/.test(model);
    const body = { model, messages: [{ role: "system", content: rules }, { role: "user", content: pics.length ? [{ type: "text", text: p }].concat(pics.map(u => ({ type: "image_url", image_url: { url: u, detail: "low" } }))) : p }], response_format: { type: "json_object" } };
    if (thinking) { body.max_completion_tokens = maxOut + 1500; body.reasoning_effort = "minimal"; } else { body.max_tokens = maxOut; body.temperature = b.mode === "people" || b.mode === "whole" ? 0 : b.mode === "points" ? 0.2 : b.mode === "visuals" ? 0.3 : 0.7; }
    const r = await fetch("https://api.openai.com/v1/chat/completions", { method: "POST", headers: { authorization: "Bearer " + openai, "content-type": "application/json" }, body: JSON.stringify(body) }).catch(() => null);
    const d = r ? await r.json().catch(() => ({})) : {};
    if (!r || !r.ok) fail = { who: "ChatGPT", status: r ? r.status : 0, msg: (d.error && d.error.message) || "" };
    else reply = ((d.choices || [])[0] || {}).message ? d.choices[0].message.content || "" : "";
  } else {
    const r = await fetch("https://api.anthropic.com/v1/messages", {
      method: "POST", headers: { "x-api-key": claude, "anthropic-version": "2023-06-01", "content-type": "application/json" },
      body: JSON.stringify({ model: env("SHORTS_MODEL") || "claude-sonnet-5-5", max_tokens: maxOut, system: rules, messages: [{ role: "user", content: pics.length ? [{ type: "text", text: p }].concat(pics.map(u => ({ type: "image", source: { type: "url", url: u } }))) : p }] }),
    }).catch(() => null);
    const d = r ? await r.json().catch(() => ({})) : {};
    if (!r || !r.ok) fail = { who: "Claude", status: r ? r.status : 0, msg: (d.error && d.error.message) || "" };
    else reply = (d.content || []).map(c => c.text || "").join("");
  }
  if (fail) return json({ error: "ai", who: fail.who, status: fail.status, msg: String(fail.msg).slice(0, 200) }, 502);
  let o = {};
  try { o = JSON.parse(reply.slice(reply.indexOf("{"), reply.lastIndexOf("}") + 1)); } catch (e) { return json({ error: "ai", msg: "unreadable reply" }, 502); }
  const S = (x, n) => String(x == null ? "" : x).slice(0, n);
  if (b.mode === "visuals") return json({ visuals: (Array.isArray(o.visuals) ? o.visuals : []).slice(0, 3).map(v => ({ at: +v.at || 0, secs: Math.max(3, Math.min(5, +v.secs || 4)), name: S(v.name, 30).replace(/\s*\(.*$/, "").trim(), product: S(v.product, 200), text: S(v.text, 60) })) });
  if (b.mode === "people") return Array.isArray(o.people) ? json({ people: o.people.map(Number).filter(n => n >= 1 && n <= pics.length) }) : json({ error: "ai", msg: "unreadable reply" }, 502);
  if (b.mode === "points") return Array.isArray(o.points) ? json({ points: o.points.slice(0, 25).map(m => ({ start: +m.start || 0, end: +m.end || 0, hook: S(m.hook, 90), title: S(m.title, 100), why: S(m.why, 140), desc: S(m.desc, 500), tags: S(m.tags, 300) })) }) : json({ error: "ai", msg: "unreadable reply" }, 502);
  if (b.mode === "whole") return json({ start: +o.start || 0, end: +o.end || 0, ok: o.ok !== false });
  if (b.mode === "moments") return json({ moments: (Array.isArray(o.moments) ? o.moments : []).slice(0, 10).map(m => ({ start: +m.start || 0, end: +m.end || 0, score: +m.score || 0, hook: S(m.hook, 90), title: S(m.title, 100), why: S(m.why, 140), desc: S(m.desc, 500), tags: S(m.tags, 300) })) });
  if (b.mode === "kit" && b.long) return json({ titles: (Array.isArray(o.titles) ? o.titles : []).slice(0, 3).map(t => S(t, 100)), desc: S(o.desc, 1500), chapters: (Array.isArray(o.chapters) ? o.chapters : []).slice(0, 20).map(c => ({ t: Math.max(0, +c.t || 0), title: S(c.title, 60) })).sort((x, y) => x.t - y.t).map((c, i) => (i === 0 ? Object.assign(c, { t: 0 }) : c)), tags: S(o.tags, 500), youtube: S(o.youtube, 200), pinned: S(o.pinned, 400), time: S(o.time, 200) });
  if (b.mode === "kit") return json({ titles: (Array.isArray(o.titles) ? o.titles : []).slice(0, 3).map(t => S(t, 100)), desc: S(o.desc, 800), youtube: S(o.youtube, 300), tiktok: S(o.tiktok, 300), instagram: S(o.instagram, 500), time: S(o.time, 200) });
  if (b.mode === "script") return json({ hook: S(o.hook, 300), script: S(o.script, 9000), cta: S(o.cta, 200), title: S(o.title, 100) });
  return json({ ideas: (Array.isArray(o.ideas) ? o.ideas : []).slice(0, 15).map(x => ({ fmt: x.fmt === "long" ? "long" : "short", title: S(x.title, 100), hook: S(x.hook, 120) })) });
};
