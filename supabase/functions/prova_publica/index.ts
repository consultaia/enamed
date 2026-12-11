// Edge Function "prova_publica": devolve SÓ o recorte que vai para as páginas
// públicas de gabarito comentado (provas/<slug>/): gabarito, tema e resumo do
// enunciado de todas as questões, e enunciado + alternativas + comentário de 10
// questões escolhidas. Nada além do que a página publica. Usada pelo gerador
// scripts/gerar_provas.py. GET ?ed=RESID_UNIFESP_2026
const URL_SB = Deno.env.get("SUPABASE_URL")!;
const SRK = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const AREAS = ["CM", "CIR", "GO", "PED", "MFC"];
const RUIM = /figura|imagem|gr[aá]fico|foto|abaixo|a seguir:?\s*$/i;

const num = (id: string) => Number((/_q(\d+)$/.exec(id) || [])[1] || 0);

Deno.serve(async (req) => {
  const ed = new URL(req.url).searchParams.get("ed") || "";
  if (!/^[A-Z0-9_]{3,60}$/.test(ed)) return new Response("ed inválida", { status: 400 });
  const q = `select=id,area,tema,enunciado,alternativas,correta,comentario,imagem&transv=cs.%7B${ed}%7D&organizacao_id=is.null&limit=400`;
  const r = await fetch(`${URL_SB}/rest/v1/questoes?${q}`, { headers: { apikey: SRK, Authorization: `Bearer ${SRK}` } });
  if (!r.ok) return new Response("erro", { status: 500 });
  const rows = (await r.json()).filter((x: any) => num(x.id) > 0).sort((a: any, b: any) => num(a.id) - num(b.id));

  // 10 abertas: rodízio por área, só questões sem imagem e com comentário
  const ok = (x: any) => !x.imagem && !RUIM.test(x.enunciado) && (x.comentario || "").length > 200;
  const fila: Record<string, any[]> = {};
  for (const a of AREAS) fila[a] = rows.filter((x: any) => x.area === a && ok(x));
  const abertas = new Set<string>();
  while (abertas.size < 10 && AREAS.some((a) => fila[a].length)) {
    for (const a of AREAS) if (fila[a].length && abertas.size < 10) abertas.add(fila[a].shift().id);
  }
  const questoes = rows.map((x: any) => {
    const base: any = { id: x.id, n: num(x.id), area: x.area, tema: x.tema, correta: x.correta, nalt: (x.alternativas || []).length };
    if (abertas.has(x.id)) return { ...base, aberta: true, enunciado: x.enunciado, alternativas: x.alternativas, comentario: x.comentario };
    const t = String(x.enunciado || "").replace(/\s+/g, " ");
    return { ...base, resumo: t.length > 220 ? t.slice(0, 220).replace(/\s+\S*$/, "") + "…" : t };
  });
  return new Response(JSON.stringify({ ed, total: rows.length, questoes }), {
    headers: { "Content-Type": "application/json; charset=utf-8", "Cache-Control": "public, max-age=3600" },
  });
});
