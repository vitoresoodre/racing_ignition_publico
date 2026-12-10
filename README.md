# Racing Ignition

Lobbies de corrida do **Gran Turismo 7** com rating de pilotos (**PI — Pontos Ignition**). Site mobile-first, instalável (PWA).

- Regras: [docs/especificacao.md](docs/especificacao.md)
- Arquitetura: [docs/arquitetura.md](docs/arquitetura.md)

## Rodar localmente

Requer Node.js LTS.

```bash
npm install
cp .env.example .env.local   # preencha com a URL e a chave pública do projeto Supabase
npm run dev                  # http://localhost:3000
```

## Testes

```bash
npm test                                                        # cálculo do PI e leitura do CSV
npx supabase db query --linked -f supabase/tests/fluxo_completo.sql   # regras no banco (sucesso = "OK: todos os testes passaram")
```

## Banco e funções (Supabase)

```bash
npx supabase db push                              # aplica as migrations
npx supabase functions deploy processar-pi        # fila do PI
npx supabase functions deploy enviar-push         # notificações push
npx supabase functions deploy admin-usuarios      # administrador: incluir/excluir contas, senha e e-mail
```
