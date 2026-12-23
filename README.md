# Think · hub da vida

https://phill-jr.github.io/gestao-vida/

Hub pessoal do Philipe: diário de bordo, metas, financeiro, conquistas e Canais Dark.
Desde 23/12/2026 tem código próprio (antes só carregava o `masterinfo-gestao` em modo "Vida").

- `index.html`: o sistema inteiro, numa página só.
- `config.js`: projeto Supabase (chave publishable, pública por natureza; quem protege é o RLS com login).
- `sql/`: tabelas. `THINK-01` = diário, metas, conquistas. `THINK-02-CANAIS-DARK` = fila do aprova e não aprova e esteira dos canais.

## Canais Dark

A fábrica dos canais roda no PC. O hub é o balcão: mostra a esteira e recebe o sim ou o não.
O PC manda as peças (`dark_itens`) e a foto da linha (`dark_canais`), lê a decisão e segue.
