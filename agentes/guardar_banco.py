r"""Guarda o acesso do banco neste PC. Você digita aqui; nada disso passa pelo chat.
Uso:  py guardar_banco.py
"""
import getpass, json, subprocess, sys
from pathlib import Path
from banco import PLUGGY, SEG, banco_limpo, http

COFRE = SEG / "think-banco.json"


def pede(t):
    while True:
        v = input(t).strip()
        if v:
            return v


def main():
    print("\nGuardar o acesso do banco (só leitura)\n")
    quem = "Letícia" if input("De quem é? 1 = Philipe, 2 = Letícia: ").strip() == "2" else "Philipe"
    cid = pede("Cole o Client ID e aperte Enter: ")
    seg = getpass.getpass("Cole o Client Secret e aperte Enter (ele não aparece na tela): ").strip()
    try:
        cab = {"X-API-KEY": http(PLUGGY + "/auth", corpo={"clientId": cid, "clientSecret": seg}, metodo="POST")["apiKey"]}
    except Exception as e:
        sys.exit(f"\nNão deu certo: a Pluggy recusou esse acesso ({e}). Confira os dois códigos e rode de novo. Nada foi guardado.")
    print("Acesso aceito.\n")
    itens = []
    while True:
        iid = pede("Cole o código da conexão (item ID, fica embaixo do nome do banco): ")
        try:
            contas = http(f"{PLUGGY}/accounts?itemId={iid}", cab).get("results") or []
            banco = banco_limpo(input("Qual é o banco? (ex.: Sicredi): "))
            itens.append({"id": iid, "banco": banco})
            print(f"Achei {len(contas)} em {banco}: " + ", ".join("cartão" if c["type"] == "CREDIT" else "conta" for c in contas))
        except Exception as e:
            print(f"Esse código não abriu ({e}). Veja se a conexão já aparece como disponível na API.")
        if input("Tem outro banco nesse mesmo acesso? (s/n): ").strip().lower() != "s":
            break
    if not itens:
        sys.exit("Nenhuma conexão abriu. Nada foi guardado.")
    d = json.loads(COFRE.read_text(encoding="utf-8")) if COFRE.exists() else {"acessos": []}
    d["acessos"] = [a for a in d["acessos"] if a["quem"] != quem] + [{"quem": quem, "id": cid, "segredo": seg, "itens": itens}]
    SEG.mkdir(exist_ok=True)
    COFRE.write_text(json.dumps(d, ensure_ascii=False, indent=1), encoding="utf-8")
    print("\nGuardado. Trazendo os lançamentos agora...\n")
    alvo = Path(__file__).with_name("banco.py")
    subprocess.run([sys.executable, str(alvo)])
    if input("\nQuer que o PC faça isso sozinho todo dia às 7h30? (s/n): ").strip().lower() == "s":
        ps = (f"$a=New-ScheduledTaskAction -Execute 'pyw.exe' -Argument '\"{alvo}\"'; $t=New-ScheduledTaskTrigger -Daily -At 07:30; "
              "$s=New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries; "
              "Register-ScheduledTask -TaskName 'Think - Banco' -Action $a -Trigger $t -Settings $s -Force | Out-Null")
        ok = subprocess.run(["powershell", "-NoProfile", "-Command", ps]).returncode == 0
        print("Pronto: todo dia às 7h30. Se o PC estiver desligado, roda quando ligar." if ok else "Não consegui agendar. Me avise no chat.")
    print("\nAbra o Think em Financeiro › Dinheiro da casa.")


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    main()
