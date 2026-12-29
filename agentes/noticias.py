r"""Grava uma edição das Notícias do mercado no Think (tela Equipe › Notícias).

    py noticias.py edicao.json

O arquivo é um JSON assim:
    { "data": "2027-01-04", "titulo": "...", "resumo": "...",
      "secoes": [ { "t": "Internet e provedores",
                    "itens": [ { "t": "...", "texto": "...", "fonte": "https://..." } ] } ],
      "ideias": [ "ideia de conteúdo", "..." ] }

Rodar de novo com a mesma data troca a edição daquele dia.
Chaves em C:\Users\918ph\.segredos\umsalmo.env: HUB_URL, HUB_CHAVE (secreta, só no PC), HUB_DONO.
Só Python padrão.
"""
import json, re, sys, urllib.error, urllib.request
from pathlib import Path

ENV = Path.home() / ".segredos" / "umsalmo.env"


def chaves():
    d = dict(l.strip().split("=", 1) for l in ENV.read_text(encoding="utf-8").splitlines() if "=" in l and not l.startswith("#"))
    falta = [k for k in ("HUB_URL", "HUB_CHAVE", "HUB_DONO") if not d.get(k)]
    if falta:
        sys.exit("Falta no umsalmo.env: " + ", ".join(falta))
    return d["HUB_URL"].rstrip("/"), d["HUB_CHAVE"], d["HUB_DONO"]


def confere(e):
    if not re.fullmatch(r"\d{4}-\d{2}-\d{2}", str(e.get("data", ""))):
        sys.exit('"data" precisa ser AAAA-MM-DD.')
    if not str(e.get("titulo", "")).strip():
        sys.exit('Falta o "titulo".')
    secoes = e.get("secoes") or []
    if not secoes:
        sys.exit('Falta pelo menos uma seção em "secoes".')
    for s in secoes:
        if not s.get("t") or not s.get("itens"):
            sys.exit("Toda seção precisa de nome (t) e de itens.")
        for i in s["itens"]:
            if not i.get("t") or not i.get("texto"):
                sys.exit(f'Notícia sem título ou sem texto na seção "{s["t"]}".')
            if i.get("fonte") and not re.match(r"https?://", i["fonte"]):
                sys.exit(f'Fonte que não é link: {i["fonte"]}')
    return {"data": e["data"], "titulo": e["titulo"].strip(), "resumo": (e.get("resumo") or "").strip() or None,
            "secoes": secoes, "ideias": [str(x).strip() for x in (e.get("ideias") or []) if str(x).strip()]}


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    linha = confere(json.loads(Path(sys.argv[1]).read_text(encoding="utf-8")))
    url, chave, dono = chaves()
    linha["dono"] = dono
    req = urllib.request.Request(
        url + "/rest/v1/think_noticias?on_conflict=dono,data",
        data=json.dumps(linha, ensure_ascii=False).encode("utf-8"), method="POST",
        headers={"apikey": chave, "Authorization": "Bearer " + chave, "Content-Type": "application/json",
                 "Prefer": "resolution=merge-duplicates,return=minimal", "User-Agent": "think-noticias/1.0"})
    try:
        urllib.request.urlopen(req, timeout=60).read()
    except urllib.error.HTTPError as err:
        sys.exit(f"O Think recusou ({err.code}): {err.read().decode('utf-8', 'replace')[:300]}")
    n = sum(len(s["itens"]) for s in linha["secoes"])
    print(f'Edição de {linha["data"]} gravada: {n} notícias, {len(linha["ideias"])} ideias.')


if __name__ == "__main__":
    main()
