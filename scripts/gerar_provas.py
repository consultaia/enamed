#!/usr/bin/env python3
"""Gera as páginas públicas de gabarito comentado (provas/<slug>/index.html),
o índice provas/index.html, sitemap.xml e robots.txt.

Uso: python3 -I scripts/gerar_provas.py <pasta_com_rows_por_prova>
A pasta tem um arquivo <slug>.json por prova, no formato da tabela questoes
(id, area, tema, enunciado, alternativas, correta, comentario). Os dados
completos NÃO entram no repositório: só a amostra comentada vai para o HTML.
"""
import html, json, os, re, sys

RAIZ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SITE = "https://preceptor.api.br"
AREA = {"CM": "Clínica Médica", "CIR": "Cirurgia", "GO": "Ginecologia e Obstetrícia",
        "PED": "Pediatria", "MFC": "Medicina de Família e Preventiva"}
LET = "ABCDE"

PROVAS = [
    {
        "slug": "ses-go-2027",
        "ed": "RESID_SES_GO_2027",
        "arq": "ses-go-2027.json",
        "nome": "SES-GO 2027",
        "titulo": "Gabarito comentado SES-GO 2027 — Residência Médica (Acesso Direto)",
        "desc": "Gabarito e questões comentadas da prova de Residência Médica SES-GO 2027 (Acesso Direto R1, Tipo A, 06/12/2026). Inclui a questão 16, em que o gabarito preliminar diverge do cálculo.",
        "sobre": "Processo Seletivo Unificado da Secretaria de Estado da Saúde de Goiás para ingresso em 2027, Acesso Direto (R1), caderno Tipo A, aplicado em 06/12/2026. São 100 questões.",
        "aviso": "Gabarito baseado no <b>gabarito preliminar</b> da banca. Na questão 16 adotamos a resposta matematicamente correta (B), diferente do preliminar (C). Quando sair o gabarito definitivo, esta página é atualizada.",
        "destaque": [16, 21, 53, 57, 62],
        "anuladas": [],
        "diverge": {16: "Gabarito preliminar: C. A conta dá B (96/120 = 80%)."},
    },
    {
        "slug": "uerj-2027",
        "ed": "RESID_UERJ_2027",
        "arq": "uerj-2027.json",
        "nome": "UERJ 2027",
        "titulo": "Gabarito comentado UERJ 2027 — Residência Médica (Acesso Direto)",
        "desc": "Gabarito pós-recurso e questões comentadas da prova de Residência Médica UERJ 2027, Acesso Direto. Questões 10 e 18 anuladas.",
        "sobre": "Prova objetiva de Acesso Direto da Residência Médica UERJ 2027, com 100 questões de quatro alternativas.",
        "aviso": "Gabarito conferido com o <b>gabarito pós-recurso</b> da banca. As questões 10 e 18 foram anuladas.",
        "destaque": [],
        "anuladas": [10, 18],
        "diverge": {},
    },
]

esc = lambda s: html.escape(str(s), quote=True)


def letra(c):
    """Letra do gabarito; correta < 0 indica questão anulada."""
    return LET[c] if isinstance(c, int) and 0 <= c < len(LET) else "anulada"


def num(q):
    return int(re.search(r"_q(\d+)$", q["id"]).group(1))


def md(texto):
    """Markdown mínimo dos comentários: **negrito**, listas '- ' e parágrafos."""
    out, lista = [], False
    for linha in texto.split("\n"):
        l = linha.strip()
        if not l:
            if lista:
                out.append("</ul>"); lista = False
            continue
        h = re.sub(r"\*\*(.+?)\*\*", r"<b>\1</b>", esc(l))
        if l.startswith("- "):
            if not lista:
                out.append("<ul>"); lista = True
            out.append("<li>" + h[2:] + "</li>")
        else:
            if lista:
                out.append("</ul>"); lista = False
            out.append("<p>" + h + "</p>")
    if lista:
        out.append("</ul>")
    return "\n".join(out)


def amostra(qs, destaque, n=10):
    """Questões abertas: as de destaque + rodízio por área até completar n."""
    por_num = {num(q): q for q in qs}
    esc_ = [d for d in destaque if d in por_num]
    areas = ["CM", "CIR", "GO", "PED", "MFC"]
    fila = {a: [num(q) for q in qs if q["area"] == a and num(q) not in esc_] for a in areas}
    while len(esc_) < n and any(fila.values()):
        for a in areas:
            if fila[a] and len(esc_) < n:
                esc_.append(fila[a].pop(0))
    return sorted(esc_)


def funil_script():
    """Mesmo script de funil da landing (mede visitas e cliques; tabela funil, só insert)."""
    s = open(os.path.join(RAIZ, "landing.html"), encoding="utf-8").read()
    m = re.search(r"<script>/\* funil:.*?</script>", s, re.S)
    if not m:
        raise SystemExit("script de funil não encontrado na landing")
    return m.group(0)


CSS = """
:root{--bg:#0d1618;--pan:#12211f;--pan2:#16302b;--line:#1f3d37;--ink:#e8f2ee;--mut:#86aba1;--acc:#3ddc97;--acc-d:#2bbd7f;--gold:#e6b450;--bad:#ff7a7a}
*{box-sizing:border-box}html{-webkit-text-size-adjust:100%}
body{margin:0;background:var(--bg);color:var(--ink);font:16px/1.6 Inter,system-ui,-apple-system,Segoe UI,Roboto,sans-serif}
a{color:var(--acc)}
.wrap{max-width:760px;margin:0 auto;padding:0 16px}
header.top{border-bottom:1px solid var(--line);padding:14px 0}
.brand{display:inline-flex;align-items:center;gap:8px;color:var(--ink);text-decoration:none;font-weight:700}
.mark{display:inline-grid;place-items:center;width:28px;height:28px;border-radius:8px;background:var(--acc);color:#06231a;font-family:Fraunces,Georgia,serif}
h1{font-family:Fraunces,Georgia,serif;font-weight:600;font-size:clamp(26px,6vw,38px);line-height:1.15;margin:28px 0 10px}
h2{font-family:Fraunces,Georgia,serif;font-weight:600;font-size:24px;margin:36px 0 12px}
.mut{color:var(--mut)}
.aviso{background:var(--pan);border:1px solid var(--line);border-left:3px solid var(--gold);border-radius:10px;padding:12px 14px;font-size:14.5px}
.cta{background:var(--pan2);border:1px solid var(--line);border-radius:14px;padding:18px;margin:24px 0}
.cta b{display:block;font-size:18px;margin-bottom:4px}
.btn{display:inline-block;background:var(--acc);color:#06231a;font-weight:700;text-decoration:none;padding:12px 18px;border-radius:10px;margin-top:10px}
.btn:hover{background:var(--acc-d)}
.gab{display:grid;grid-template-columns:repeat(auto-fill,minmax(64px,1fr));gap:6px;font-family:'JetBrains Mono',ui-monospace,monospace;font-size:14px}
.gab span{background:var(--pan);border:1px solid var(--line);border-radius:8px;padding:6px 0;text-align:center}
.gab span.x{color:var(--mut)}.gab span.d{border-color:var(--gold)}
.q{background:var(--pan);border:1px solid var(--line);border-radius:14px;padding:16px;margin:16px 0}
.q h3{margin:0 0 6px;font-size:15px;color:var(--mut);font-weight:600}
.q ol{list-style:none;padding:0;margin:10px 0}
.q li{padding:6px 10px;border-radius:8px;margin:4px 0;background:var(--bg)}
.q li.ok{outline:1px solid var(--acc)}
.com{border-top:1px solid var(--line);margin-top:12px;padding-top:6px;font-size:15px}
.com ul{padding-left:18px}
.lista .q p{margin:6px 0}
footer{border-top:1px solid var(--line);margin-top:40px;padding:20px 0 90px;font-size:13px;color:var(--mut)}
.sticky{position:fixed;left:0;right:0;bottom:0;background:rgba(13,22,24,.96);border-top:1px solid var(--line);padding:10px 16px;text-align:center}
.sticky .btn{margin:0}
"""


def pagina(titulo, desc, url, corpo, extra_head=""):
    return f"""<!DOCTYPE html>
<html lang="pt-BR">
<head>
<meta charset="utf-8" />
{FUNIL}
<meta name="viewport" content="width=device-width,initial-scale=1" />
<title>{esc(titulo)}</title>
<meta name="description" content="{esc(desc)}" />
<link rel="canonical" href="{url}" />
<meta property="og:type" content="article" />
<meta property="og:title" content="{esc(titulo)}" />
<meta property="og:description" content="{esc(desc)}" />
<meta property="og:url" content="{url}" />
<meta name="theme-color" content="#0d1618" />
<link rel="icon" href="/icon-192.png" />
<link rel="preconnect" href="https://fonts.googleapis.com" />
<link rel="preconnect" href="https://fonts.gstatic.com" crossorigin />
<link href="https://fonts.googleapis.com/css2?family=Fraunces:opsz,wght@9..144,600&family=Inter:wght@400;600;700&family=JetBrains+Mono:wght@500&display=swap" rel="stylesheet" />
<style>{CSS}</style>
{extra_head}
</head>
<body>
<header class="top"><div class="wrap"><a class="brand" href="/landing.html"><span class="mark">P</span><span>Preceptor</span></a></div></header>
<main class="wrap">
{corpo}
</main>
<footer><div class="wrap">
<p><a href="/provas/">Todas as provas comentadas</a> · <a href="/landing.html">Conheça o Preceptor</a></p>
<p>Questões reproduzidas das provas públicas para fins educacionais; comentários e gabarito comentado são do Preceptor e não são oficiais. Ferramenta educacional independente, sem vínculo, afiliação ou endosso de qualquer banca examinadora ou instituição. Não substitui orientação médica.</p>
</div></footer>
<script>(function(){{try{{window.__funil&&window.__funil('prova_view',location.pathname);document.addEventListener('click',function(e){{var a=e.target.closest&&e.target.closest('a.btn');if(a&&window.__funil)window.__funil('prova_cta',location.pathname);}});}}catch(e){{}}}})();</script>
</body>
</html>
"""


def cta(slug, texto, ed=None):
    """Botão do teste grátis. Com ed, o app abre direto nessa prova depois do cadastro."""
    href = f"/?app&cadastro&utm_source=gabarito&utm_campaign={slug}" + (f"&prova={ed}" if ed else "")
    return f"""<div class="cta"><b>{texto}</b>
<span class="mut">17 mil+ questões comentadas de provas reais, plano de estudo e simulados. Teste grátis por 24 h, sem cartão; o tempo só começa a contar na primeira questão respondida.</span><br />
<a class="btn" href="{href}">Testar grátis por 24 h →</a></div>"""


def bloco_questao(q, p, completo):
    n = q["n"]
    alts = q.get("alternativas") or []
    lis = "".join(
        f'<li class="{"ok" if (completo and i == q["correta"]) else ""}"><b>{LET[i]})</b> {esc(a)}</li>'
        for i, a in enumerate(alts))
    cab = f'<h3>Questão {n} · {esc(AREA.get(q["area"], q["area"]))} · {esc(q["tema"])}</h3>'
    if completo:
        enun = "".join(f"<p>{esc(l)}</p>" for l in q["enunciado"].split("\n") if l.strip())
        div = p["diverge"].get(n)
        extra = f'<p class="aviso">{esc(div)}</p>' if div else ""
        return (f'<article class="q" id="q{n}">{cab}{enun}<ol>{lis}</ol>'
                f'<p><b>Gabarito: {letra(q["correta"])}</b></p>{extra}'
                f'<div class="com">{md(q["comentario"])}</div></article>')
    resumo = q["resumo"]
    return (f'<article class="q" id="q{n}">{cab}<p>{esc(resumo)}</p>'
            f'<p><b>Gabarito: {letra(q["correta"])}</b> · <span class="mut">comentário completo no app</span></p></article>')


def de_rows(rows, destaque):
    """Converte linhas da tabela questoes no formato único (abre a amostra)."""
    rows = sorted(rows, key=num)
    ab = set(amostra(rows, destaque))
    out = []
    for q in rows:
        t = q["enunciado"].replace("\n", " ")
        out.append({"n": num(q), "area": q["area"], "tema": q["tema"], "correta": q["correta"],
                    "aberta": num(q) in ab, "enunciado": q["enunciado"], "alternativas": q["alternativas"],
                    "comentario": q["comentario"],
                    "resumo": (t[:220].rsplit(" ", 1)[0] + "…") if len(t) > 220 else t})
    return out


def gerar_prova(p, qs):
    por_num = {q["n"]: q for q in qs}
    abertas = [q["n"] for q in qs if q.get("aberta")]
    url = f"{SITE}/provas/{p['slug']}/"

    gab = []
    for n in range(1, max(por_num) + 1):
        if n in p["anuladas"]:
            gab.append(f'<span class="x" title="anulada">{n:02d} ✕</span>')
        elif n in por_num:
            cls = ' class="d"' if n in p["diverge"] else ""
            gab.append(f'<span{cls}><a href="#q{n}" style="color:inherit;text-decoration:none">{n:02d} {letra(por_num[n]["correta"])}</a></span>')
    areas = {}
    for q in qs:
        areas[q["area"]] = areas.get(q["area"], 0) + 1
    dist = " · ".join(f"{AREA[a]}: {areas[a]}" for a in ["CM", "CIR", "GO", "PED", "MFC"] if a in areas)

    corpo = f"""
<h1>{esc(p['titulo'])}</h1>
<p class="mut">{esc(p['sobre'])}</p>
<p class="aviso">{p['aviso']}</p>
{cta(p['slug'], 'Resolva a ' + p['nome'] + ' completa, com todos os comentários', p.get('ed'))}
<h2>Gabarito</h2>
<p class="mut">{len(qs)} questões válidas. {esc(dist)}.</p>
<div class="gab">{''.join(gab)}</div>
<h2>Questões comentadas</h2>
<p class="mut">Comentário completo de {len(abertas)} questões. As demais estão comentadas no app.</p>
{''.join(bloco_questao(por_num[n], p, True) for n in abertas)}
{cta(p['slug'], 'Quer o comentário das outras ' + str(len(qs) - len(abertas)) + ' questões?', p.get('ed'))}
<h2>Todas as questões</h2>
<div class="lista">{''.join(bloco_questao(q, p, False) for q in qs if q["n"] not in abertas)}</div>
{cta(p['slug'], 'Continue no Preceptor', p.get('ed'))}
"""
    ld = {"@context": "https://schema.org", "@type": "BreadcrumbList", "itemListElement": [
        {"@type": "ListItem", "position": 1, "name": "Provas comentadas", "item": f"{SITE}/provas/"},
        {"@type": "ListItem", "position": 2, "name": p["nome"], "item": url}]}
    extra = f'<script type="application/ld+json">{json.dumps(ld, ensure_ascii=False)}</script>'
    out = os.path.join(RAIZ, "provas", p["slug"])
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "index.html"), "w", encoding="utf-8") as f:
        f.write(pagina(p["titulo"], p["desc"], url, corpo, extra))
    return len(qs), abertas


# ---- provas do banco (recorte público da Edge Function prova_publica) ----
BANCAS = {"UNIFESP":"UNIFESP","UNICAMP":"UNICAMP","EINSTEIN":"Hospital Israelita Albert Einstein","SIRIO":"Hospital Sírio-Libanês","SANTACASA_SP":"Santa Casa de São Paulo","PSU_MG":"PSU-MG","AMRIGS":"AMRIGS (RS)","AMP_PR":"AMP (PR)","UERJ":"UERJ","FAMERP":"FAMERP","FMABC":"FMABC (Faculdade de Medicina do ABC)","HCPA":"HCPA (Hospital de Clínicas de Porto Alegre)","IAMSPE":"IAMSPE","PUC_SP":"PUC-SP","PUC_PR":"PUC-PR","UFRJ":"UFRJ","UNESP":"UNESP","SCM_BH":"Santa Casa de Belo Horizonte","SCM_RP":"Santa Casa de Ribeirão Preto","UFCSPA":"UFCSPA","DANTE":"Instituto Dante Pazzanese","FAMEMA":"FAMEMA","FELUMA":"FELUMA (Ciências Médicas MG)","SES_DF":"SES-DF","UEPA":"UEPA","UFPA":"UFPA","UFPR":"UFPR","UNITAU":"UNITAU","HPP":"Hospital Pequeno Príncipe","ISCML":"Santa Casa de Limeira","BOS":"Banco de Olhos de Sorocaba","PSU_GO":"PSU-GO","SES_PE":"SES-PE","SES_GO":"SES-GO","UNESC":"UNESC","IAUPE":"IAUPE","ICC":"ICC (CE)","UFSC":"UFSC","UFRN":"UFRN","HUSE":"HUSE (SE)","IDOR":"IDOR","CERMAM":"CERMAM (AM)","USP":"USP","USP_RP":"USP Ribeirão Preto","SMS_SP":"Prefeitura de São Paulo (SMS-SP)","HU_VASSOURAS":"Hospital Universitário de Vassouras","UNIRG":"UNIRG (Gurupi-TO)","IPSEMG":"IPSEMG (MG)","FEAS":"FEAS (Curitiba)","SES_TO":"SES-TO (Tocantins)","UNIP":"UNIP","UNIFIP":"UNIFIP (Patos-PB)","PSU_CE":"PSU-CE (Ceará)","AMB":"AMB (título de área de atuação)","UFGD":"UFGD (Dourados-MS)","SMS_VITORIA":"Prefeitura de Vitória-ES","HR_PRUDENTE":"Hospital Regional de Presidente Prudente","SMS_RJ":"RioSaúde (Prefeitura do Rio)","SBI":"SBI (título de Infectologia)","ABRAMEDE":"ABRAMEDE (título de Medicina de Emergência)","SBMFC":"SBMFC (título de Medicina de Família)","PM_SP":"Polícia Militar de SP","CAMARA_DEPUTADOS":"Câmara dos Deputados"}
NOMES = {"USP_2021":"USP 2021 · Acesso Direto","USP_2022":"USP 2022 · Acesso Direto","USP_2023":"USP 2023 · Acesso Direto","USP_2024":"USP 2024 · Acesso Direto","USP_2025":"USP 2025 · Acesso Direto","USP_2026":"USP 2026 · Acesso Direto","ENARE_2021":"ENARE 2021 · Acesso Direto","ENARE_2022":"ENARE 2022 · Acesso Direto","ENARE_2023":"ENARE 2023 · Acesso Direto","ENARE_2024_2025":"ENARE 2024/2025 · Acesso Direto","ENARE_2026":"ENARE 2026 · R+ Clínica Médica","ENARE_2027":"ENARE 2027 · R+ Clínica Médica","RESID_UNIP_2025_1":"UNIP 2025.1 · Acesso Direto","RESID_UNIP_2025_2":"UNIP 2025.2 · Acesso Direto","REVALIDA_2020":"Revalida 2020","REVALIDA_2024_1":"Revalida 2024/1","REVALIDA_2025_1":"Revalida 2025/1","REVALIDA_2026_1":"Revalida 2026/1","ENAMED_2026":"ENAMED 2026 (INEP)","TECM_SBCM_2026":"Título de Clínica Médica (SBCM) 2026"}
UF = {"BA":"Bahia","SP":"São Paulo"}


def nome_ed(ed):
    if ed in NOMES:
        return NOMES[ed]
    m = re.match(r"^RESID_(.+?)_(\d{4})(_RMAIS)?$", ed)
    if m:
        return f"{BANCAS.get(m.group(1), m.group(1).replace('_', ' '))} {m.group(2)} · {'R+' if m.group(3) else 'Acesso Direto'}"
    m = re.match(r"^SUS_([A-Z]{2})_(\d{4})$", ed)
    if m:
        return f"SUS {UF.get(m.group(1), m.group(1))} {m.group(2)} · Acesso Direto"
    return ed.replace("_", " ")


def grupo_ed(ed):
    if ed.startswith("ENARE"): return "ENARE"
    if ed.startswith("REVALIDA"): return "Revalida"
    if ed.startswith("ENAMED"): return "ENAMED"
    if ed.startswith("SUS_"): return "SUS (provas estaduais)"
    if ed.startswith("USP_"): return "USP"
    if ed.startswith("TECM"): return "Título de especialista"
    return "Residência (instituições)"


def config_ed(ed):
    nome = nome_ed(ed)
    curto = nome.split(" · ")[0]
    slug = re.sub(r"^resid-", "", ed.lower().replace("_", "-")).replace("-rmais", "-r-mais")
    return {"slug": slug, "ed": ed, "nome": curto, "grupo": grupo_ed(ed),
            "titulo": f"Gabarito comentado {nome.replace(' · ', ' — ')}",
            "desc": f"Gabarito e questões comentadas da prova {nome}, com a explicação de cada alternativa. Comentários do Preceptor.",
            "sobre": f"Prova {nome}.",
            "aviso": "Gabarito adotado pelo Preceptor nos comentários (não oficial). Em caso de dúvida, vale sempre o gabarito oficial da banca.",
            "destaque": [], "anuladas": [], "diverge": {}}


def carregar_publico(pasta):
    """Lê <ED>.json da prova_publica. Pula provas com numeração repetida (várias especialidades)."""
    out = []
    for f in sorted(os.listdir(pasta)):
        if not f.endswith(".json"):
            continue
        d = json.load(open(os.path.join(pasta, f), encoding="utf-8"))
        qs = d["questoes"]
        ns = [q["n"] for q in qs]
        if len(ns) != len(set(ns)) or len(qs) < 40:
            print("pulada", d["ed"], "(numeração repetida ou poucas questões)")
            continue
        out.append((config_ed(d["ed"]), qs))
    return out


def gerar_indice(todas):
    grupos = {}
    for p in todas:
        grupos.setdefault(p.get("grupo", "Residência (instituições)"), []).append(p)
    ordem = ["Residência (instituições)", "USP", "ENARE", "SUS (provas estaduais)", "Revalida", "ENAMED", "Título de especialista"]
    blocos = []
    for g in ordem:
        if g not in grupos:
            continue
        itens = "".join(f'<li><a href="/provas/{p["slug"]}/">{esc(p["titulo"].replace("Gabarito comentado ", ""))}</a></li>'
                        for p in sorted(grupos[g], key=lambda p: p["titulo"]))
        blocos.append(f"<h2>{esc(g)}</h2><ul>{itens}</ul>")
    corpo = f"""
<h1>Provas de residência comentadas</h1>
<p class="mut">{len(todas)} provas com gabarito e questões comentadas: residência médica, USP, ENARE, SUS, Revalida e ENAMED, com o porquê de cada alternativa.</p>
{cta('indice', 'Todas as provas, inteiras e comentadas, no app')}
{''.join(blocos)}
"""
    t = "Provas de residência médica comentadas — gabarito e comentários"
    d = f"Gabarito comentado de {len(todas)} provas de residência médica, ENARE, USP, SUS e Revalida, com explicação de cada alternativa."
    with open(os.path.join(RAIZ, "provas", "index.html"), "w", encoding="utf-8") as f:
        f.write(pagina(t, d, f"{SITE}/provas/", corpo))


def gerar_sitemap(todas):
    urls = [f"{SITE}/", f"{SITE}/landing.html", f"{SITE}/provas/"] + [f"{SITE}/provas/{p['slug']}/" for p in todas]
    xml = '<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n'
    xml += "".join(f"  <url><loc>{u}</loc></url>\n" for u in urls) + "</urlset>\n"
    open(os.path.join(RAIZ, "sitemap.xml"), "w").write(xml)
    open(os.path.join(RAIZ, "robots.txt"), "w").write(f"User-agent: *\nAllow: /\n\nSitemap: {SITE}/sitemap.xml\n")


if __name__ == "__main__":
    # uso: gerar_provas.py <pasta_rows_2027> [<pasta_publico>]
    FUNIL = funil_script()
    todas = []
    for p in PROVAS:
        qs = de_rows(json.load(open(os.path.join(sys.argv[1], p["arq"]), encoding="utf-8")), p["destaque"])
        gerar_prova(p, qs); todas.append({**p, "grupo": "Residência (instituições)"})
    feitas = {p["slug"] for p in PROVAS}
    if len(sys.argv) > 2:
        for p, qs in carregar_publico(sys.argv[2]):
            if p["slug"] in feitas:
                continue
            gerar_prova(p, qs); todas.append(p)
    gerar_indice(todas)
    gerar_sitemap(todas)
    print(len(todas), "páginas")
