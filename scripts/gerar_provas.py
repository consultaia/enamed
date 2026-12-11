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


def cta(slug, texto):
    href = f"/?app&cadastro&utm_source=gabarito&utm_campaign={slug}"
    return f"""<div class="cta"><b>{texto}</b>
<span class="mut">17 mil+ questões comentadas de provas reais, plano de estudo e simulados. Teste grátis por 24 h, sem cartão; o tempo só começa a contar na primeira questão respondida.</span><br />
<a class="btn" href="{href}">Testar grátis por 24 h →</a></div>"""


def bloco_questao(q, p, completo):
    n = num(q)
    alts = q["alternativas"]
    lis = "".join(
        f'<li class="{"ok" if (completo and i == q["correta"]) else ""}"><b>{LET[i]})</b> {esc(a)}</li>'
        for i, a in enumerate(alts))
    cab = f'<h3>Questão {n} · {esc(AREA.get(q["area"], q["area"]))} · {esc(q["tema"])}</h3>'
    enun = "".join(f"<p>{esc(l)}</p>" for l in q["enunciado"].split("\n") if l.strip())
    if completo:
        div = p["diverge"].get(n)
        extra = f'<p class="aviso">{esc(div)}</p>' if div else ""
        return (f'<article class="q" id="q{n}">{cab}{enun}<ol>{lis}</ol>'
                f'<p><b>Gabarito: {LET[q["correta"]]}</b></p>{extra}'
                f'<div class="com">{md(q["comentario"])}</div></article>')
    resumo = q["enunciado"].replace("\n", " ")
    resumo = (resumo[:220].rsplit(" ", 1)[0] + "…") if len(resumo) > 220 else resumo
    return (f'<article class="q" id="q{n}">{cab}<p>{esc(resumo)}</p>'
            f'<p><b>Gabarito: {LET[q["correta"]]}</b> · <span class="mut">comentário completo no app</span></p></article>')


def gerar_prova(p, dados):
    qs = sorted(json.load(open(os.path.join(dados, p["arq"]), encoding="utf-8")), key=num)
    por_num = {num(q): q for q in qs}
    abertas = amostra(qs, p["destaque"])
    url = f"{SITE}/provas/{p['slug']}/"

    gab = []
    for n in range(1, 101):
        if n in p["anuladas"]:
            gab.append(f'<span class="x" title="anulada">{n:02d} ✕</span>')
        elif n in por_num:
            cls = ' class="d"' if n in p["diverge"] else ""
            gab.append(f'<span{cls}><a href="#q{n}" style="color:inherit;text-decoration:none">{n:02d} {LET[por_num[n]["correta"]]}</a></span>')
    areas = {}
    for q in qs:
        areas[q["area"]] = areas.get(q["area"], 0) + 1
    dist = " · ".join(f"{AREA[a]}: {areas[a]}" for a in ["CM", "CIR", "GO", "PED", "MFC"] if a in areas)

    corpo = f"""
<h1>{esc(p['titulo'])}</h1>
<p class="mut">{esc(p['sobre'])}</p>
<p class="aviso">{p['aviso']}</p>
{cta(p['slug'], 'Resolva a ' + p['nome'] + ' completa, com todos os comentários')}
<h2>Gabarito</h2>
<p class="mut">{len(qs)} questões válidas. {esc(dist)}.</p>
<div class="gab">{''.join(gab)}</div>
<h2>Questões comentadas</h2>
<p class="mut">Comentário completo de {len(abertas)} questões. As demais estão comentadas no app.</p>
{''.join(bloco_questao(por_num[n], p, True) for n in abertas)}
{cta(p['slug'], 'Quer o comentário das outras ' + str(len(qs) - len(abertas)) + ' questões?')}
<h2>Todas as questões</h2>
<div class="lista">{''.join(bloco_questao(q, p, False) for q in qs if num(q) not in abertas)}</div>
{cta(p['slug'], 'Continue no Preceptor')}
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


def gerar_indice():
    itens = "".join(
        f'<article class="q"><h3>Residência Médica</h3><p><a href="/provas/{p["slug"]}/"><b>{esc(p["titulo"])}</b></a></p><p class="mut">{esc(p["desc"])}</p></article>'
        for p in PROVAS)
    corpo = f"""
<h1>Provas de residência comentadas</h1>
<p class="mut">Gabarito e questões comentadas das provas de residência médica mais recentes, com o porquê de cada alternativa.</p>
{itens}
{cta('indice', 'Todas as provas, inteiras e comentadas, no app')}
"""
    t = "Provas de residência médica comentadas — gabarito e comentários"
    d = "Gabarito comentado das provas de residência médica 2027: SES-GO, UERJ e outras, com explicação de cada alternativa."
    with open(os.path.join(RAIZ, "provas", "index.html"), "w", encoding="utf-8") as f:
        f.write(pagina(t, d, f"{SITE}/provas/", corpo))


def gerar_sitemap():
    urls = [f"{SITE}/", f"{SITE}/landing.html", f"{SITE}/provas/"] + [f"{SITE}/provas/{p['slug']}/" for p in PROVAS]
    xml = '<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n'
    xml += "".join(f"  <url><loc>{u}</loc></url>\n" for u in urls) + "</urlset>\n"
    open(os.path.join(RAIZ, "sitemap.xml"), "w").write(xml)
    open(os.path.join(RAIZ, "robots.txt"), "w").write(f"User-agent: *\nAllow: /\n\nSitemap: {SITE}/sitemap.xml\n")


if __name__ == "__main__":
    dados = sys.argv[1]
    FUNIL = funil_script()
    for p in PROVAS:
        n, ab = gerar_prova(p, dados)
        print(p["slug"], n, "questões; abertas:", ab)
    gerar_indice()
    gerar_sitemap()
