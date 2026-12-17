// Webhook da Kiwify -> libera/corta acesso ao Preceptor.
// Segredo (Edge Functions > Secrets): KIWIFY_TOKEN (o token mostrado no cadastro do webhook na Kiwify).
// A Kiwify assina o corpo: ?signature=<HMAC-SHA1 hex do corpo cru, chave = token>.
// Também aceita ?token=<token> na URL, como alternativa.
import "jsr:@supabase/functions-js/edge-runtime.d.ts";

const json = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

function iguais(a: string, b: string): boolean {
  const x = new TextEncoder().encode(a);
  const y = new TextEncoder().encode(b);
  if (x.length !== y.length) return false;
  let d = 0;
  for (let i = 0; i < x.length; i++) d |= x[i] ^ y[i];
  return d === 0;
}

async function hmacSha1Hex(chave: string, corpo: string): Promise<string> {
  const k = await crypto.subtle.importKey("raw", new TextEncoder().encode(chave),
    { name: "HMAC", hash: "SHA-1" }, false, ["sign"]);
  const sig = await crypto.subtle.sign("HMAC", k, new TextEncoder().encode(corpo));
  return [...new Uint8Array(sig)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

Deno.serve(async (req: Request) => {
  if (req.method === "GET") return json(200, { ok: true, servico: "kiwify-webhook" });
  if (req.method !== "POST") return json(405, { erro: "metodo" });

  const segredo = Deno.env.get("KIWIFY_TOKEN") ?? "";
  if (!segredo) return json(503, { erro: "KIWIFY_TOKEN nao configurado" });

  const corpo = await req.text();
  const q = new URL(req.url).searchParams;
  const assinatura = (q.get("signature") ?? req.headers.get("x-kiwify-signature") ?? "").toLowerCase();
  const tokenUrl = q.get("token") ?? "";

  let ok = false;
  if (assinatura) ok = iguais(assinatura, await hmacSha1Hex(segredo, corpo));
  if (!ok && tokenUrl) ok = iguais(tokenUrl, segredo);
  if (!ok) {
    console.warn("kiwify: assinatura invalida", { temSignature: !!assinatura, temToken: !!tokenUrl });
    return json(401, { erro: "assinatura invalida" });
  }

  let payload: Record<string, unknown>;
  try {
    payload = JSON.parse(corpo);
  } catch {
    return json(400, { erro: "json invalido" });
  }

  const produtoEsperado = Deno.env.get("KIWIFY_PRODUCT_ID");
  // deno-lint-ignore no-explicit-any
  const produto = String((payload as any)?.Product?.product_id ?? "");
  if (produtoEsperado && produto && produto !== produtoEsperado) {
    return json(200, { resultado: "outro_produto" });
  }

  const url = Deno.env.get("SUPABASE_URL")!;
  const chave = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const r = await fetch(`${url}/rest/v1/rpc/kiwify_processar`, {
    method: "POST",
    headers: { apikey: chave, Authorization: `Bearer ${chave}`, "Content-Type": "application/json" },
    body: JSON.stringify({ p: payload }),
  });
  if (!r.ok) {
    console.error("kiwify_processar falhou", r.status, await r.text());
    return json(500, { erro: "falha ao processar" }); // Kiwify reenvia
  }
  return json(200, { resultado: await r.json() });
});
