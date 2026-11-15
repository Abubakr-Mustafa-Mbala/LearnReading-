// Netlify Function: the Android app's proof that this website is its own (so it opens full screen, without a browser bar).
// Netlify environment variables, from PWABuilder's Android package: ANDROID_PACKAGE (e.g. com.alhalaqa.app) and
// ANDROID_SHA256 (the signing fingerprint; two or more separated by commas if Google Play signs it too).
export default async () => {
  const pkg = (process.env.ANDROID_PACKAGE || "").trim(), fps = (process.env.ANDROID_SHA256 || "").split(",").map(x => x.trim().toUpperCase()).filter(x => /^([0-9A-F]{2}:){31}[0-9A-F]{2}$/.test(x));
  const body = pkg && fps.length ? [{ relation: ["delegate_permission/common.handle_all_urls"], target: { namespace: "android_app", package_name: pkg, sha256_cert_fingerprints: fps } }] : [];
  return new Response(JSON.stringify(body), { headers: { "content-type": "application/json", "cache-control": "public, max-age=300" } });
};
export const config = { path: "/.well-known/assetlinks.json" };
