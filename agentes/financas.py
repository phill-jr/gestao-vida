r"""Agente "Finanças da casa": copia a planilha "Finanças | Casa" pro Think (tela Financeiro › Finanças).

Desde 29/12/2026 as contas também são editadas no Think. Mês que já foi mexido lá NÃO é copiado por cima (use --forcar pra sobrescrever).
Uso:  py financas.py "<planilha exportada em .xlsx>" [--seco] [--forcar]
Lê cada aba de mês (Nov 26, Dez 26, ...), as tabelas ENTRADAS e SAÍDAS, e grava uma linha por mês em fin_planilha.
As chaves vêm de ~/.segredos/umsalmo.env (HUB_URL, HUB_CHAVE, HUB_DONO). Só biblioteca padrão + openpyxl.
"""
import datetime as dt, json, re, sys, urllib.request
from pathlib import Path
import openpyxl

MESES = {"Jan": 1, "Fev": 2, "Mar": 3, "Abr": 4, "Mai": 5, "Jun": 6, "Jul": 7, "Ago": 8, "Set": 9, "Out": 10, "Nov": 11, "Dez": 12}


def num(v):
    if isinstance(v, (int, float)):
        return round(float(v), 2)
    s = re.sub(r"[^\d,.-]", "", str(v or ""))
    if not s:
        return 0.0
    return round(float(s.replace(".", "").replace(",", ".")), 2)


def data(v):
    if isinstance(v, (dt.datetime, dt.date)):
        return v.strftime("%Y-%m-%d")
    m = re.match(r"(\d{1,2})/(\d{1,2})/(\d{4})", str(v or ""))
    return f"{m.group(3)}-{int(m.group(2)):02d}-{int(m.group(1)):02d}" if m else None


def le_mes(ws):
    linhas, lado, na_tabela = [], None, False
    for r in ws.iter_rows(min_row=1, max_col=17, values_only=True):
        a = str(r[0] or "").strip()
        if a.upper().startswith("ENTRADAS"):
            lado, na_tabela = "entrada", False
            continue
        if a.upper().startswith(("SAÍDAS", "SAIDAS")):
            lado, na_tabela = "saida", False
            continue
        if a == "Vencimento":
            na_tabela = True
            continue
        if not na_tabela or not lado or not (r[1] and r[3] not in (None, "")):
            continue
        valor = num(r[3])
        if not valor:
            continue
        tipo = str(r[6] or "").strip()
        grupo = str(r[10] or "").strip() or ("Entrada" if lado == "entrada" else "Custo Fixo" if tipo in ("Fixo", "Parcela") else "Custo Variável")
        linhas.append({"lado": lado, "data": data(r[0]), "desc": str(r[1]).strip(), "cat": str(r[2] or "").strip(), "valor": valor,
                       "quem": str(r[4] or "").strip(), "forma": str(r[5] or "").strip(), "tipo": tipo,
                       "parcela": str(r[12] or "").strip(), "_n": f"{num(r[7]):.0f} de {num(r[8]):.0f}" if r[7] and r[8] else "", "termina": str(r[13] or "").strip(),
                       "pago": str(r[9] or "").strip().lower() == "pago", "grupo": grupo})
    return linhas


def corrige_parcelas(meses):
    """Conta marcada como Fixo mas com número de parcela (o carro, 5 de 36) é parcela: segue a contagem nos meses seguintes e para na última."""
    chave = lambda l: (l["lado"], re.split(r" - Pix", l["desc"])[0].strip().lower())
    ref = {}
    for m in sorted(meses, key=lambda x: x["mes"]):
        ano, mes = map(int, m["mes"].split("-"))
        abs_mes, fica = ano * 12 + mes - 1, []
        for l in m["linhas"]:
            n = re.match(r"(\d+)\D+(\d+)", l["parcela"] or l.pop("_n", ""))
            l.pop("_n", None)
            if l["tipo"] == "Fixo":
                if n:
                    ref[chave(l)] = (abs_mes - int(n[1]), int(n[2]))
                if chave(l) in ref:
                    zero, total = ref[chave(l)]
                    if abs_mes - zero > total:
                        continue
                    fim = zero + total
                    l.update(tipo="Parcela", parcela=f"{abs_mes - zero} de {total}", termina=f"{fim % 12 + 1:02d}/{fim // 12}")
            fica.append(l)
        m["linhas"] = fica


def main():
    arq = Path(sys.argv[1])
    env = dict(l.strip().split("=", 1) for l in (Path.home() / ".segredos" / "umsalmo.env").read_text(encoding="utf-8").splitlines()
               if "=" in l and not l.startswith("#"))
    wb = openpyxl.load_workbook(arq, data_only=True, read_only=True)
    envio = []
    for ws in wb.worksheets:
        m = re.fullmatch(r"(\w{3}) (\d{2})", ws.title.strip())
        if not m or m.group(1) not in MESES:
            continue
        linhas = le_mes(ws)
        mes = f"20{m.group(2)}-{MESES[m.group(1)]:02d}"
        envio.append({"dono": env["HUB_DONO"], "mes": mes, "linhas": linhas, "atualizado_em": dt.datetime.now(dt.timezone.utc).isoformat()})
        ent = sum(l["valor"] for l in linhas if l["lado"] == "entrada"); sai = sum(l["valor"] for l in linhas if l["lado"] == "saida")
        print(f"{mes}: {len(linhas):>3} linhas · entrou {ent:>10,.2f} · saiu {sai:>10,.2f} · saldo {ent - sai:>10,.2f}")
    corrige_parcelas(envio)
    base, cab = env["HUB_URL"].rstrip("/") + "/rest/v1/fin_planilha", {"apikey": env["HUB_CHAVE"], "Authorization": "Bearer " + env["HUB_CHAVE"]}
    if "--forcar" not in sys.argv:
        atual = json.loads(urllib.request.urlopen(urllib.request.Request(f"{base}?select=mes,linhas&dono=eq.{env['HUB_DONO']}", headers=cab), timeout=60).read())
        mexidos = {m["mes"] for m in atual if any(l.get("ed") for l in m["linhas"] or [])}
        if mexidos:
            print("Pulei, porque já foram editados no Think:", ", ".join(sorted(mexidos)))
        envio = [e for e in envio if e["mes"] not in mexidos]
    if "--seco" in sys.argv or not envio:
        return
    req = urllib.request.Request(env["HUB_URL"].rstrip("/") + "/rest/v1/fin_planilha?on_conflict=dono,mes", data=json.dumps(envio).encode("utf-8"), method="POST",
                                 headers={"apikey": env["HUB_CHAVE"], "Authorization": "Bearer " + env["HUB_CHAVE"], "Content-Type": "application/json",
                                          "Prefer": "resolution=merge-duplicates,return=minimal"})
    urllib.request.urlopen(req, timeout=60).read()
    print(f"{len(envio)} meses gravados no Think.")


if __name__ == "__main__":
    main()
