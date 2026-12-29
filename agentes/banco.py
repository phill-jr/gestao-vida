r"""Agente "Banco": lê conta e cartão pelo Open Finance (Pluggy) e grava os lançamentos no Think (Financeiro › Dinheiro da casa).

SÓ LÊ. Não paga, não transfere, não altera nada no banco.
Uso:  py banco.py [--dias 45] [--seco]
Acessos em ~/.segredos/think-banco.json, criado pelo guardar_banco.py. Chaves do Think em ~/.segredos/umsalmo.env.
Quem separa por categoria e dá baixa nas contas é a tela, na hora de mostrar. Aqui só entra o lançamento cru.
"""
import datetime as dt, json, os, re, sys, unicodedata, urllib.error, urllib.parse, urllib.request
from collections import Counter
from pathlib import Path

SEG = Path.home() / ".segredos"
PLUGGY = os.environ.get("PLUGGY_URL", "https://api.pluggy.ai").rstrip("/")
BRT = dt.timezone(dt.timedelta(hours=-3))


def http(url, cab=None, corpo=None, metodo=None):
    req = urllib.request.Request(url, data=None if corpo is None else json.dumps(corpo).encode("utf-8"), method=metodo,
                                 headers={"Content-Type": "application/json", "Accept": "application/json", **(cab or {})})
    r = urllib.request.urlopen(req, timeout=60).read()
    return json.loads(r) if r else None


def dia(iso):
    """Data no horário de Brasília. Meia-noite em UTC é só 'o dia', sem hora: não pode voltar pro dia anterior."""
    if not iso:
        return None
    if "T" not in iso or re.search(r"T00:00:00(\.0+)?Z$", iso):
        return iso[:10]
    return dt.datetime.fromisoformat(iso.replace("Z", "+00:00")).astimezone(BRT).strftime("%Y-%m-%d")


def mais_mes(mes, n):
    a, m = int(mes[:4]), int(mes[5:7]) - 1 + n
    return f"{a + m // 12}-{m % 12 + 1:02d}"


def banco_limpo(nome):
    n = unicodedata.normalize("NFD", nome or "").encode("ascii", "ignore").decode().lower()
    for b in ("sicredi", "nubank", "bradesco", "itau", "santander", "inter", "caixa", "c6"):
        if re.search(rf"\b{b}\b", n):
            return {"itau": "Itaú", "c6": "C6"}.get(b, b.capitalize())
    return (nome or "Banco").strip()


def fatura(t, conta, vencimentos):
    """Mês da fatura em que a compra cai: a conta oficial quando o banco manda; senão, pelo dia de fechamento."""
    meta = t.get("creditCardMetadata") or {}
    if meta.get("billId") in vencimentos:
        return vencimentos[meta["billId"]]
    d, cred = dia(t["date"]), conta.get("creditData") or {}
    fecha, vence = dia(cred.get("balanceCloseDate")), dia(cred.get("balanceDueDate"))
    if not fecha or not vence:
        return None
    mes = d[:7] if int(d[8:]) <= int(fecha[8:]) else mais_mes(d[:7], 1)
    return mes if int(vence[8:]) > int(fecha[8:]) else mais_mes(mes, 1)


def valor(t, cartao):
    v = abs(float(t["amount"]))
    if cartao:  # no cartão, positivo é compra e negativo é pagamento ou estorno
        return round(-v if float(t["amount"]) > 0 else v, 2)
    return round(-v if t.get("type") == "DEBIT" else v, 2)


class Think:
    def __init__(self, env):
        self.url, self.dono = env["HUB_URL"].rstrip("/") + "/rest/v1/", env["HUB_DONO"]
        self.cab = {"apikey": env["HUB_CHAVE"], "Authorization": "Bearer " + env["HUB_CHAVE"]}

    def le(self, t, filtro):
        saida, passo = [], 1000
        while True:
            p = http(f"{self.url}{t}?dono=eq.{self.dono}&{filtro}&order=id&limit={passo}&offset={len(saida)}", self.cab)
            saida += p
            if len(p) < passo:
                return saida

    def grava(self, t, linhas, conflito, ignora=False):
        modo = "ignore" if ignora else "merge"
        return http(f"{self.url}{t}?on_conflict=dono,{conflito}", {**self.cab, "Prefer": f"resolution={modo}-duplicates,return=representation"},
                    [{"dono": self.dono, **l} for l in linhas], "POST") or []

    def muda(self, t, id_, linha):
        http(f"{self.url}{t}?dono=eq.{self.dono}&id=eq.{id_}", {**self.cab, "Prefer": "return=minimal"}, linha, "PATCH")


def movimentos(cab, conta, de):
    q, saida = {"accountId": conta["id"], "dateFrom": de}, []
    for _ in range(40):
        r = http(f"{PLUGGY}/v2/transactions?" + urllib.parse.urlencode(q), cab)
        saida += r.get("results") or []
        prox = r.get("next")
        if not prox:
            return saida
        depois = urllib.parse.parse_qs(urllib.parse.urlparse(prox).query).get("after")
        q["after"] = depois[0] if depois else prox
    raise RuntimeError("O banco devolveu páginas demais; nada desta conta foi gravado.")


def traz_conta(th, cab, conta, quem, banco, de, seco):
    cartao = conta["type"] == "CREDIT"
    nome = f"{'Cartão' if cartao else 'Conta'} {banco} {quem}"  # mesmo nome que a tela usa quando o extrato vem por arquivo
    fim = re.sub(r"\D", "", str(conta.get("number") or ""))[-4:]
    if conta.get("_repetida"):
        nome += f" {fim}"
    vencimentos = {}
    if cartao:
        try:
            vencimentos = {b["id"]: dia(b["dueDate"])[:7] for b in http(f"{PLUGGY}/bills?accountId={conta['id']}", cab).get("results") or []}
        except urllib.error.HTTPError:
            pass  # nem todo banco manda as faturas fechadas
    movs = [t for t in movimentos(cab, conta, de) if t.get("status") != "PENDING" and float(t.get("amount") or 0)]
    if seco:
        return print(f"  {nome}: {len(movs)} lançamentos (não gravei)")
    ct = th.grava("fin_contas", [{"nome": nome, "tipo": "cartao" if cartao else "corrente", "instituicao": banco,
                                  "saldo": conta.get("balance"), "saldo_em": dt.datetime.now(BRT).strftime("%Y-%m-%d")}], "nome")[0]
    ja = th.le("fin_lancamentos", f"conta_id=eq.{ct['id']}&data=gte.{de}&select=id,data,valor,impressao,observacao")
    meus = {l["impressao"]: l for l in ja}
    # o que já entrou por arquivo não entra de novo: mesma conta, dia e valor
    por_arquivo = Counter((l["data"], round(float(l["valor"]) * 100)) for l in ja if not l["impressao"].startswith("pluggy|"))
    novos, repetidos = [], 0
    for t in movs:
        imp, d, v = "pluggy|" + t["id"], dia(t["date"]), valor(t, cartao)
        f = fatura(t, conta, vencimentos) if cartao else None
        obs = f"fatura:{f}" if f else None
        if imp in meus:
            if obs and meus[imp]["observacao"] != obs:  # a fatura fechou e o banco disse a oficial
                th.muda("fin_lancamentos", meus[imp]["id"], {"observacao": obs})
            repetidos += 1
            continue
        if por_arquivo[(d, round(v * 100))] > 0:
            por_arquivo[(d, round(v * 100))] -= 1
            repetidos += 1
            continue
        meta, desc = t.get("creditCardMetadata") or {}, (t.get("description") or t.get("descriptionRaw") or "Lançamento").strip()
        if (meta.get("totalInstallments") or 0) > 1 and not re.search(r"\d+\s*/\s*\d+", desc):
            desc += f" {meta.get('installmentNumber')}/{meta['totalInstallments']}"
        novos.append({"conta_id": ct["id"], "data": d, "descricao": desc, "descricao_original": t.get("descriptionRaw") or desc, "valor": v,
                      "origem": "ofx", "id_externo": t["id"], "impressao": imp, "observacao": obs})
    for i in range(0, len(novos), 200):
        th.grava("fin_lancamentos", novos[i:i + 200], "impressao", ignora=True)
    print(f"  {nome}: {len(novos)} novos, {repetidos} já estavam")


def main():
    cofre = SEG / "think-banco.json"
    if not cofre.exists():
        sys.exit("Ainda não tem acesso guardado. Rode primeiro: py guardar_banco.py")
    env = dict(l.strip().split("=", 1) for l in (SEG / "umsalmo.env").read_text(encoding="utf-8").splitlines() if "=" in l and not l.startswith("#"))
    dias = int(sys.argv[sys.argv.index("--dias") + 1]) if "--dias" in sys.argv else 45
    de, th, falhas = (dt.datetime.now(BRT) - dt.timedelta(days=dias)).strftime("%Y-%m-%d"), Think(env), 0
    for a in json.loads(cofre.read_text(encoding="utf-8"))["acessos"]:
        try:
            cab = {"X-API-KEY": http(PLUGGY + "/auth", corpo={"clientId": a["id"], "clientSecret": a["segredo"]}, metodo="POST")["apiKey"]}
        except urllib.error.HTTPError as e:
            falhas += 1
            print(f"{a['quem']}: a Pluggy recusou o acesso (erro {e.code}). Gere um novo e rode guardar_banco.py.")
            continue
        for it in a["itens"]:
            print(f"{a['quem']} · {it['banco']}")
            try:
                contas, vistos = http(f"{PLUGGY}/accounts?itemId={urllib.parse.quote(it['id'])}", cab).get("results") or [], Counter()
                for c in contas:
                    c["_repetida"] = vistos[c["type"]] > 0
                    vistos[c["type"]] += 1
                if not any(c["type"] == "CREDIT" for c in contas):
                    print("  O cartão não veio por aqui. Traga a fatura pela tela.")
                for c in contas:
                    if c["type"] in ("BANK", "CREDIT"):
                        traz_conta(th, cab, c, a["quem"], it["banco"], de, "--seco" in sys.argv)
            except (urllib.error.URLError, RuntimeError) as e:
                falhas += 1
                print(f"  Não consegui ler: {e}")
    sys.exit(1 if falhas else 0)


if __name__ == "__main__":
    if sys.stdout is None:  # rodando sozinho pelo Windows, sem janela: guarda o resultado num arquivo
        sys.stdout = sys.stderr = open(SEG / "think-banco.log", "w", encoding="utf-8", buffering=1)
    else:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    main()
