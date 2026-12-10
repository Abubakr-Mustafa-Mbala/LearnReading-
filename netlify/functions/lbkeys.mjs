// Netlify Function: Lesson books (your own study). Your PC reads a long lesson itself, straight with OpenAI
// (writing down the speech) and Anthropic (reading the board and the books), so a 3-hour lesson isn't cut off by a
// helper's time limit. This hands the two keys to YOU only: signed in, and the owner of the class. Teachers,
// academies and students get nothing. The keys are kept in the page's memory while it's open, never saved.
// Netlify environment variables: OPENAI_API_KEY, ANTHROPIC_API_KEY, SUPABASE_URL, SUPABASE_KEY.
export default async (req) => {
  const json = (o, status = 200) => new Response(JSON.stringify(o), { status, headers: { "content-type": "application/json", "cache-control": "no-store" } });
  if (req.method !== "POST") return json({ error: "post only" }, 405);
  const env = k => (process.env[k] || "").trim();
  const url = env("SUPABASE_URL").replace(/\/+$/, ""), anon = env("SUPABASE_KEY");
  const auth = req.headers.get("authorization") || "";
  if (!/^Bearer \S+/.test(auth) || !url || !anon) return json({ error: "sign in" }, 401);
  const who = await fetch(url + "/auth/v1/user", { headers: { apikey: anon, authorization: auth } }).catch(() => null);
  if (!who || !who.ok) return json({ error: "sign in" }, 401);
  const own = await fetch(url + "/rest/v1/rpc/is_owner", { method: "POST", headers: { apikey: anon, authorization: auth, "content-type": "application/json" }, body: "{}" })
    .then(r => (r.ok ? r.json() : false)).catch(() => false);
  if (own !== true) return json({ error: "owner only" }, 403);
  return json({ openai: env("OPENAI_API_KEY"), anthropic: env("ANTHROPIC_API_KEY") });
};
