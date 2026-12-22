// Edge Function "avisos": manda as notificações de recuperação (diagnóstico
// pendente, teste acabando, teste acabou, pagamento não concluído).
// Chamada de hora em hora pelo pg_cron.
// GET  -> devolve a chave pública VAPID (o app usa para inscrever o aparelho).
// POST -> com o cabeçalho x-cron correto, envia os avisos pendentes.
// Deploy com verify_jwt = false: a proteção é o segredo do agendador, guardado
// só no banco (tabela push_config, sem acesso público).
import { enviarPush, gerarVapid } from "./webpush.js";

const URL_SB = Deno.env.get("SUPABASE_URL")!;
const SRK = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const H = { apikey: SRK, Authorization: `Bearer ${SRK}`, "Content-Type": "application/json" };
const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "content-type, x-cron",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
};

const MSG: Record<string, { titulo: string; corpo: string }> = {
  teste_acabando: {
    titulo: "Seu teste grátis acaba em poucas horas",
    corpo: "Assine e continue de onde parou: 7 meses (6 + 1 de bônus), em até 12x. Seu progresso fica salvo.",
  },
  diagnostico_pendente: {
    titulo: "Seu diagnóstico está esperando",
    corpo: "10 questões de provas reais e você descobre suas 3 áreas mais fracas. O teste grátis de 24 h só começa na primeira resposta.",
  },
  checkout_abandonado: {
    titulo: "Ficou alguma dúvida no pagamento?",
    corpo: "No Pix a liberação é na hora. Se algo deu errado, toque aqui e fale com a gente pelo Suporte.",
  },
  teste_acabou: {
    titulo: "Seu progresso está guardado",
    corpo: "Questões respondidas, caderno de erros e revisões ficam salvos. Volte quando quiser para continuar.",
  },
};

/** "No diagnóstico você acertou 60%. Para reforçar: Pediatria, GO e Cirurgia. ..." */
export function textoComDiagnostico(d: { acerto_pct: number; areas_fracas: string[] }) {
  const a = (d.areas_fracas || []).filter(Boolean).slice(0, 3);
  const lista = a.length > 1 ? a.slice(0, -1).join(", ") + " e " + a[a.length - 1] : (a[0] || "");
  return `No diagnóstico você acertou ${d.acerto_pct}%.` + (lista ? ` Para reforçar: ${lista}.` : "") +
    " Assine e continue treinando de onde parou: 7 meses em até 12x.";
}

async function rest(path: string, init: RequestInit = {}) {
  const r = await fetch(`${URL_SB}/rest/v1/${path}`, { ...init, headers: { ...H, ...(init.headers || {}) } });
  if (!r.ok) throw new Error(`${path} ${r.status} ${(await r.text()).slice(0, 200)}`);
  const t = await r.text();
  return t ? JSON.parse(t) : null;
}

async function config() {
  const [c] = await rest("push_config?id=eq.1&select=vapid_publica,vapid_privada_jwk,segredo_cron");
  if (c && !c.vapid_publica) {
    const v = await gerarVapid();
    // só grava se ainda estiver vazio (evita duas chaves em execuções simultâneas)
    await rest("push_config?id=eq.1&vapid_publica=is.null", {
      method: "PATCH",
      body: JSON.stringify({ vapid_publica: v.publica, vapid_privada_jwk: v.privadaJwk }),
    });
    const [c2] = await rest("push_config?id=eq.1&select=vapid_publica,vapid_privada_jwk,segredo_cron");
    return c2;
  }
  return c;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: CORS });
  try {
    const c = await config();
    if (req.method === "GET") {
      return new Response(JSON.stringify({ publica: c.vapid_publica }), {
        headers: { ...CORS, "Content-Type": "application/json", "Cache-Control": "public, max-age=3600" },
      });
    }
    if (req.method !== "POST" || req.headers.get("x-cron") !== c.segredo_cron) {
      return new Response("não autorizado", { status: 401, headers: CORS });
    }
    const vapid = { publica: c.vapid_publica, privadaJwk: c.vapid_privada_jwk, contato: "https://preceptor.api.br" };
    const pend: { user_id: string; tipo: string; endpoint: string; p256dh: string; auth: string }[] =
      await rest("rpc/avisos_pendentes", { method: "POST", body: "{}" });

    // resultado do diagnóstico de quem está com o teste acabando (personaliza o aviso)
    const diags = new Map<string, { acerto_pct: number; areas_fracas: string[] }>();
    const idsAcabando = [...new Set(pend.filter((p) => p.tipo === "teste_acabando").map((p) => p.user_id))];
    if (idsAcabando.length) {
      try {
        const linhasDiag: { user_id: string; acerto_pct: number; areas_fracas: string[] }[] =
          await rest(`diagnostico_inicial?select=user_id,acerto_pct,areas_fracas&user_id=in.(${idsAcabando.join(",")})`);
        for (const d of linhasDiag || []) diags.set(d.user_id, d);
      } catch (_e) { /* sem diagnóstico: vai a mensagem padrão */ }
    }

    const porUsuario = new Map<string, { tipo: string; ok: number }>();
    const resultado: Record<string, number> = {};
    for (const p of pend) {
      let m = MSG[p.tipo];
      if (!m) continue;
      const d = p.tipo === "teste_acabando" ? diags.get(p.user_id) : undefined;
      if (d) m = { titulo: m.titulo, corpo: textoComDiagnostico(d) };
      const payload = JSON.stringify({ ...m, url: `/?app&origem=aviso_${p.tipo}`, tag: p.tipo });
      let st = 0;
      try { st = await enviarPush(p, payload, vapid); } catch (_e) { st = -1; }
      resultado[String(st)] = (resultado[String(st)] || 0) + 1;
      if (st === 404 || st === 410) {
        // aparelho desinscrito: remove
        await rest(`push_inscricoes?endpoint=eq.${encodeURIComponent(p.endpoint)}`, { method: "DELETE" });
      }
      const k = p.user_id + "|" + p.tipo;
      const atual = porUsuario.get(k) || { tipo: p.tipo, ok: 0 };
      if (st >= 200 && st < 300) atual.ok++;
      porUsuario.set(k, atual);
    }
    // registra um envio por pessoa e tipo (mesmo se falhou, para não insistir a cada hora)
    const linhas = [...porUsuario.entries()].map(([k, v]) => ({ user_id: k.split("|")[0], tipo: v.tipo, aparelhos: v.ok }));
    if (linhas.length) await rest("avisos_enviados", { method: "POST", body: JSON.stringify(linhas) });
    console.log(JSON.stringify({ evento: "avisos_rodou", pendentes: pend.length, status: resultado }));
    return new Response(JSON.stringify({ pendentes: pend.length, status: resultado }), {
      headers: { ...CORS, "Content-Type": "application/json" },
    });
  } catch (e) {
    console.error(JSON.stringify({ evento: "avisos_erro", erro: String((e as Error).message || e) }));
    return new Response("erro", { status: 500, headers: CORS });
  }
});
