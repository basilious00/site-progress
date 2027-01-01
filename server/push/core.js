// Web Push: message encryption (RFC 8291) and the sender's signature (RFC 8292), with the platform's own crypto
const te = new TextEncoder();
export const b64 = (b) => btoa(String.fromCharCode(...new Uint8Array(b))).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
export const un64 = (s) => Uint8Array.from(atob(s.replace(/-/g, "+").replace(/_/g, "/")), (c) => c.charCodeAt(0));
const cat = (...l) => { const o = new Uint8Array(l.reduce((n, x) => n + x.length, 0)); let i = 0; for (const x of l) { o.set(x, i); i += x.length; } return o; };
const hkdf = async (salt, ikm, info, n) => new Uint8Array(await crypto.subtle.deriveBits({ name: "HKDF", hash: "SHA-256", salt, info }, await crypto.subtle.importKey("raw", ikm, "HKDF", false, ["deriveBits"]), n * 8));

export async function newKeys() {
  const k = await crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, ["sign", "verify"]);
  return { pub: b64(await crypto.subtle.exportKey("raw", k.publicKey)), priv: JSON.stringify(await crypto.subtle.exportKey("jwk", k.privateKey)) };
}
export async function encrypt(p256dh, auth, text) {
  const ua = un64(p256dh), salt = crypto.getRandomValues(new Uint8Array(16));
  const me = await crypto.subtle.generateKey({ name: "ECDH", namedCurve: "P-256" }, true, ["deriveBits"]);
  const pub = new Uint8Array(await crypto.subtle.exportKey("raw", me.publicKey));
  const their = await crypto.subtle.importKey("raw", ua, { name: "ECDH", namedCurve: "P-256" }, false, []);
  const shared = new Uint8Array(await crypto.subtle.deriveBits({ name: "ECDH", public: their }, me.privateKey, 256));
  const ikm = await hkdf(un64(auth), shared, cat(te.encode("WebPush: info\0"), ua, pub), 32);
  const key = await hkdf(salt, ikm, te.encode("Content-Encoding: aes128gcm\0"), 16), iv = await hkdf(salt, ikm, te.encode("Content-Encoding: nonce\0"), 12);
  const k = await crypto.subtle.importKey("raw", key, "AES-GCM", false, ["encrypt"]);
  const body = new Uint8Array(await crypto.subtle.encrypt({ name: "AES-GCM", iv }, k, cat(te.encode(text), new Uint8Array([2]))));
  return cat(salt, new Uint8Array([0, 0, 16, 0, 65]), pub, body);
}
export async function sign(endpoint, priv, sub) {
  const head = b64(te.encode(JSON.stringify({ typ: "JWT", alg: "ES256" }))), body = b64(te.encode(JSON.stringify({ aud: new URL(endpoint).origin, exp: Math.floor(Date.now() / 1000) + 43200, sub })));
  const k = await crypto.subtle.importKey("jwk", JSON.parse(priv), { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
  return head + "." + body + "." + b64(await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, k, te.encode(head + "." + body)));
}
const ST = { en: ["Piling", "Structure", "Modules", "Stringing"], ar: ["بايلات", "ستراكشر", "موديولز", "سترينجينج"] };
// the words on the phone
export function words(l, k, d) {
  const ar = l == "ar", j = (...x) => x.filter(Boolean).join(ar ? "، " : ", ");
  if (k == "req") return { t: ar ? `${d.n} عايز ينضم` : `${d.n} asks to join`, b: j(d.j, ar ? "افتح عشان توافق" : "Open to approve"), tag: "req", go: "people", n: d.c };
  if (k == "ok") return { t: ar ? "تمت الموافقة عليك" : "You are approved", b: ar ? `تقدر تبدأ في ${d.pr}` : `You can start on ${d.pr}`, tag: "ok", go: "", st: d.st };
  if (k == "note") return { t: ar ? `كومنت من الكلاينت: ${j(d.t, ST.ar[d.s])}` : `Client comment: ${j(d.t, ST.en[d.s])}`, b: [d.x || (ar ? "صورة" : "Photo"), j(d.pr, d.by)].join("\n"), tag: "n" + Math.random(), go: "comments", st: d.st };
  if (k == "msg") return { t: ar ? `رسالة من ${d.by}` : `Message from ${d.by}`, b: [d.f ? (ar ? "من فضلك ادخل اعمل أبديت للبروجرس." : "Please open the app and update the progress.") : d.x, d.pr].join("\n"), tag: "m" + Math.random(), go: "msgs", st: d.st };
  return { t: ar ? "الإشعارات شغالة" : "Notifications are on", b: ar ? "هتوصلك هنا." : "They will arrive here.", tag: "test", go: "" };
}
export async function send(m, keys, sub, post = fetch) {
  const body = await encrypt(m.p, m.a, JSON.stringify({ ...words(m.l, m.k, m.d), l: m.l }));
  const r = await post(m.e, { method: "POST", body, headers: { ttl: "86400", urgency: "high", "content-encoding": "aes128gcm", "content-type": "application/octet-stream", authorization: `vapid t=${await sign(m.e, keys.priv, sub)}, k=${keys.pub}` } });
  return { s: r.status, x: r.ok ? "" : (await r.text()).slice(0, 200) };
}
