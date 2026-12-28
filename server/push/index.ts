// Sends whatever notifications are waiting. A call carries no input: it only says "look now".
import { newKeys, send } from "./core.js";
const URL0 = Deno.env.get("SUPABASE_URL")!, SITE = "https://basilious00.github.io/site-progress/";
const secret = JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") || "{}").default, old = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
const cors = { "access-control-allow-origin": "*", "access-control-allow-headers": "apikey, content-type", "access-control-allow-methods": "GET, POST, OPTIONS" };
async function rpc(f: string, a: unknown) {
  const headers: Record<string, string> = { "content-type": "application/json", apikey: secret || old! };
  if (!secret) headers.authorization = "Bearer " + old;
  const r = await fetch(`${URL0}/rest/v1/rpc/${f}`, { method: "POST", headers, body: JSON.stringify(a) });
  if (!r.ok) throw new Error(f + " " + r.status + " " + (await r.text()).slice(0, 200));
  const t = await r.text(); return t ? JSON.parse(t) : null;
}
Deno.serve(async (req: Request) => {
  if (req.method == "OPTIONS") return new Response(null, { headers: cors });
  try {
    const q = await rpc("sp_push_take", await newKeys()), gone: string[] = [], n = { sent: 0, gone: 0, failed: 0 };
    await Promise.all(q.l.map(async (m: { e: string }) => {
      try {
        const r = await send(m, q, SITE);
        if (r.s == 404 || r.s == 410) { gone.push(m.e); n.gone++; } else if (r.s < 300) n.sent++; else { n.failed++; console.error("push", new URL(m.e).host, r.s, r.x); }
      } catch (e) { n.failed++; console.error("push", String(e)); }
    }));
    if (gone.length) await rpc("sp_push_gone", { l: gone });
    return Response.json(n, { headers: cors });
  } catch (e) { console.error(String(e)); return Response.json({ error: "try later" }, { status: 500, headers: cors }); }
});
