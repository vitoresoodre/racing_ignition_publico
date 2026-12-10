# Racing Ignition — Arquitetura

Versão 1.0 · 26/09/2026 · Complementa a [especificação](especificacao.md), que continua sendo a fonte das regras.

Objetivo: **custo zero** para testar com um público pequeno, sem precisar reescrever nada se crescer.

---

## 1. Visão geral

```
Celular / navegador (PWA)
   │
   ├── Cloudflare Workers ── site estático (React + Vite + PWA)
   │
   └── Supabase
        ├── Postgres ─────── dados, parâmetros, regras de acesso (RLS)
        ├── Auth ─────────── e-mail/senha, confirmação, "esqueci a senha"
        ├── Funções SQL ──── ações do lobby (entrar, sair, confirmar, adiar…)
        ├── Edge Functions ─ publicar resultado, calcular PI, enviar push, ler o print
        ├── Storage ──────── fotos, banners, escudos, prints do resultado
        └── pg_cron ──────── relógio a cada 1 min

Cloudflare Workers AI ──────────── leitura do print do resultado (modelo de visão, cota grátis)
MediaPipe (no aparelho) ────────── tirar o fundo da foto da carta (seção 48.1a; motor e modelo baixados na hora, de jsDelivr e Google)

Brevo (depois Resend + domínio) ── e-mails do Auth
Web Push (chaves VAPID) ────────── notificações, sem custo por envio
GitHub Actions ─────────────────── testes e backup semanal do banco
```

## 2. Stack

| Camada | Escolha | Motivo |
|---|---|---|
| Linguagem | TypeScript em tudo | Um só idioma no site e no servidor; o cálculo do PI é compartilhado. |
| Site | React + Vite, app de página única | Tudo exige login, não precisa de SEO; site 100% estático. |
| PWA | `vite-plugin-pwa` (service worker + manifest) | Instalável na tela inicial; recebe Web Push. |
| Hospedagem do site | Cloudflare Workers com arquivos estáticos (`wrangler.jsonc`), no domínio próprio `racingignition.com.br` (desde 05/10) | Grátis, banda ilimitada, uso comercial permitido, publica a cada push na `main`. O Cloudflare hoje cria projetos Git como Worker; o resultado é o mesmo de um site estático. `worker/index.js` roda antes dos arquivos só para levar o endereço antigo (`workers.dev`) ao domínio, com 301, e trocar o `sw.js` antigo por um que se desfaz. |
| Banco | Postgres (Supabase) | Transações e ordem garantida para a fila do PI e o reprocessamento; `decimal(7,2)`. |
| Login | Supabase Auth | E-mail/senha e recuperação prontos. |
| Tirar o fundo da foto | `@mediapipe/tasks-vision` 1.0.1 (Google, Apache 2.0), modelo `selfie_segmenter` | Roda no aparelho do piloto: custo zero e a foto não passa por servidor. A biblioteca é um pedaço à parte do site (fora do cache do PWA); o motor WASM (~12 MB, jsDelivr) e o modelo (~250 KB, Google) só baixam quando o piloto toca em "Tirar o fundo". Descartadas: `@imgly/background-removal` (AGPL) e RMBG-1.4 (uso não comercial). |
| Servidor | Funções SQL (RPC) + Supabase Edge Functions (Deno) | Sem servidor para manter. |
| Agendamento | `pg_cron` no Supabase | Tarefa a cada minuto, sem serviço externo. |
| Testes | Vitest | Casos da seção 11 da especificação como testes do PI. |

## 3. Onde cada regra roda

### 3.1 Ações do lobby → funções SQL
Entrar, sair, entrar na fila, confirmar presença, adiar, cancelar e informar o código da sala são **funções no Postgres** chamadas pelo site (RPC). Cada uma roda numa transação e trava a linha do lobby, o que evita, por exemplo, dois pilotos pegando a última vaga ao mesmo tempo.

O site **não escreve direto nas tabelas**: as regras de acesso (RLS) liberam só leitura; toda escrita passa por uma função que valida as regras (prazos, DNS, fila, papel do usuário).

### 3.2 Status calculado a partir dos horários
Estados que dependem do relógio (confirmação aberta, "Na pista", "Aguardando resultado", "Com comissário") são **calculados na leitura** a partir de `horario_largada` e da hora atual. A tela fica certa no segundo exato, mesmo que o relógio atrase.

### 3.3 Relógio (`pg_cron`, a cada 1 min)
Uma única tarefa, `tick()`, executa o que venceu e ainda não foi feito:

| Momento | Ação |
|---|---|
| 30 min antes | Notificar grid (confirmação aberta; aviso se falta código da sala). |
| 5 min antes | Remover não confirmados que têm substituto na fila (último a entrar sai primeiro), marcar DNS, promover a fila, notificar. |
| Largada | Fechar inscrições, encerrar fila (notificar), travar o tipo. |
| 48 h após a largada | Enviar ao comissário, avisar o host. |
| 7 dias após a largada | Cancelar automaticamente. |

Cada ação grava que foi executada (idempotente): se o relógio falhar um minuto, o seguinte faz o que ficou para trás.

### 3.4 Resultado e PI → função SQL + Edge Function
1. O host envia o CSV ou a ordem manual. A leitura e a validação do CSV (separador, distância de 2 letras, duplicados) rodam **no navegador**, para a conferência ser instantânea.
2. A **prévia da variação de PI** na conferência usa o mesmo módulo de cálculo, também no navegador.
3. Ao publicar, o site chama a função SQL `publicar_resultado`. Ela valida tudo de novo, acrescenta os DNS automáticos, define o tipo final (competitiva, amistosa ou "só DNS") e grava. A corrida entra na **fila do PI**, que segue a coluna `corrida.ordem`.
4. Em seguida, o site chama a Edge Function `processar-pi`, que esvazia a fila **uma corrida por vez**: `pi_proxima_corrida` (snapshot) → cálculo em TypeScript → `pi_aplicar`.
5. `pi_aplicar` grava tudo de uma corrida (HistoricoPI, pilotos, divisões) numa **única transação**, sob uma trava da fila (*advisory lock*). Antes, confere que a corrida ainda é a primeira da fila e que o snapshot não mudou. Se mudou (erro `PI001`), a Edge Function busca de novo e recalcula.
6. Na correção, e também quando o comissário muda a corrida para amistosa, o histórico dessa corrida e de todas as publicadas depois é desfeito e volta para a fila (especificação 10.7). Quando a fila esvazia, quem teve o PI alterado é avisado.
7. Rede de segurança: se a chamada do site à `processar-pi` falhar, o vigia `vigiar_filas()` (pg_cron a cada minuto) aciona a função via `pg_net` quando uma corrida passa de 1 min na fila.

### 3.4.1 Print do resultado e leitura por IA (especificação, seção 20)
1. O site reduz o print (lado maior até 1920 px) e comprime em JPEG no aparelho, envia para o espaço privado `prints-resultado` (pasta do lobby) e registra com `anexar_print`.
2. "Ler o print" chama a Edge Function `ler-print`, que confere com o login de quem chamou (`reservar_leitura_print`: host ou comissário, liberação e limites por corrida e por dia), baixa os prints com a chave de serviço e chama o **Cloudflare Workers AI** pela API REST (Llama 4 Scout; se falhar, Mistral Small 3.1), com todos os prints numa só chamada.
3. A resposta volta ao site como texto; `supabase/functions/_shared/leitura.ts` monta o rascunho linha a linha, reconhecendo cada nome com o `lerCsv` (mesma regra da seção 8). O host ajusta e publica pelo `publicar_resultado`, que exige print na competitiva publicada pelo host.
4. Guarda: `vigiar_prints()` (pg_cron, 1 vez por dia) chama a Edge Function `limpar-prints` quando há print vencido; ela apaga pela API do Storage (o banco não apaga arquivo direto) e marca com `prints_marcar_apagados`.
5. Por que Edge Function e não o Worker do site: o print já está no Storage do Supabase, e a conferência de login, papel e limites fica junto das outras regras; o Worker continua só servindo arquivos.

### 3.5 Módulo do PI
O módulo `supabase/functions/_shared/pi.ts` tem funções puras, sem acesso ao banco: recebe o snapshot, os status e os parâmetros e devolve as variações. O site e a Edge Function importam o mesmo arquivo. Ele fica dentro de `supabase/functions/_shared/` porque é a pasta que o Supabase aceita para código compartilhado entre funções. Os testes estão em `tests/pi.test.ts` e começam pelos exemplos 11.1 e 11.2 da especificação.

### 3.6 Parâmetros
Os números da seção 15 da especificação ficam na tabela `parametros` do banco e são lidos pelas funções SQL, pelo relógio e pelo cálculo. Para mudar um valor, basta editar a tabela, sem publicar código novo.

### 3.7 Datas
Todos os horários são gravados em UTC (`timestamptz`). O site exibe no fuso do aparelho.

## 4. Notificações

- **Web Push** com chaves VAPID geradas uma vez; as assinaturas de cada aparelho vão para a tabela `assinatura_push`.
- Toda notificação é gravada na tabela `notificacao` (o sininho). Um gatilho aciona a Edge Function `enviar-push` via `pg_net`; ela reserva os avisos pendentes (`push_reservar`, um envio por aviso) e manda para os aparelhos do piloto. O vigia tenta de novo o que ficar para trás; avisos com mais de 30 min ficam só no sininho.
- O service worker gerado pelo `vite-plugin-pwa` importa `public/push-sw.js`, que mostra a notificação e abre o lobby ao tocar.
- Atualização (`registerType: 'prompt'`): a versão nova fica esperando; `src/componentes/AvisoAtualizacao.tsx` confere ao voltar para a tela e a cada 30 min e mostra "Nova versão disponível · Atualizar". Sem tocar, entra na próxima abertura do zero.
- O piloto liga as notificações na tela de Avisos; ao sair da conta, a assinatura do aparelho é apagada.
- Assinaturas que o navegador recusar (expiradas) são apagadas.
- O passo a passo de instalação aparece só no iPhone, porque lá o push exige o site na tela inicial.

### 4.1 Arquivos (Storage)

- Foto de perfil no espaço `avatares` do Supabase Storage (público, 1 MB, JPG/PNG/WebP), numa pasta com o id do piloto. As políticas deixam cada piloto mexer só na própria pasta.
- O site recorta e reduz a foto para 256×256 (WebP, ou JPEG no iPhone antigo) antes de enviar; cada troca usa um nome novo e apaga a anterior. O caminho fica em `piloto.avatar_caminho`, gravado por `definir_avatar`.

### 4.2 Administração de usuários

- Lista pela função `admin_listar_usuarios` (junta `piloto` com `auth.users`). Incluir e excluir contas passam pela Edge Function `admin-usuarios`, que confere o papel com o login de quem chamou e usa a chave de serviço do Auth. Conta com histórico não é excluída (`motivo_para_nao_excluir`).

## 5. E-mail

Usado só pelo Auth: confirmação de cadastro e "esqueci a senha".

| Fase | Serviço | Limite gratuito | Observação |
|---|---|---|---|
| Teste | **Brevo** | ~300 e-mails/dia | Sem domínio: remetente é um endereço verificado; pode cair no spam. |
| Crescimento | **Resend** + domínio próprio | ~3.000/mês | Exige domínio (~R$ 40/ano para `.com.br`). E-mail confiável. |

O SMTP embutido do Supabase não serve para o público: só manda poucos e-mails por hora.

## 6. Estrutura do repositório

```
racing_ignition/
├── src/                     site (React): paginas/, componentes/, lib/ (Supabase, sessão, formatos), estilo.css
├── public/icons/            ícones do app (gerados a partir de docs/logo)
├── public/push-sw.js        recebe e abre as notificações push (importado pelo service worker)
├── public/apoie/pix.svg     QR code do Pix (página Apoie o criador)
├── supabase/
│   ├── migrations/          tabelas, funções SQL, RLS, pg_cron (versionado)
│   ├── functions/
│   │   ├── _shared/         código usado pelo site e pelas funções (pi.ts, csv.ts)
│   │   ├── processar-pi/    Edge Function da fila do PI
│   │   ├── enviar-push/     Edge Function das notificações push
│   │   ├── admin-usuarios/  Edge Function do administrador (incluir e excluir contas)
│   │   ├── ler-print/       Edge Function da leitura do print pela IA (Cloudflare Workers AI)
│   │   └── limpar-prints/   Edge Function que apaga os prints vencidos
│   └── tests/               fluxo_completo.sql: regras do banco de ponta a ponta
├── tests/                   Vitest (npm test): PI, CSV e traçados
└── docs/
```

O banco é sempre alterado por **migrations** versionadas no Git, nunca à mão pelo painel.

## 7. Ambientes

| Ambiente | Onde | Uso |
|---|---|---|
| Local | `npm run dev` apontando para o projeto Supabase | Desenvolvimento. |
| Produção | Cloudflare Workers + projeto Supabase `<id-do-projeto>` | Público. |

Decisão de 26/09/2026 (opção A): o projeto que era de teste vira a produção, depois de zerar os dados de teste. Fica um único projeto. Mudanças de banco são testadas pelo `supabase/tests/fluxo_completo.sql`, que desfaz tudo no fim. Se um dia precisar de um ambiente separado, o plano gratuito permite um segundo projeto Supabase.

## 8. Contas necessárias

| Serviço | Para quê | Quando |
|---|---|---|
| GitHub | Código, testes, backup | Já existe. |
| Supabase | Banco, login, funções, relógio | Ao criar o banco (entrar com o GitHub). |
| Cloudflare | Hospedar o site | Na primeira publicação. |
| Brevo | E-mails do login | Antes de abrir para o público. |
| Cloudflare Workers AI | Leitura do print | Ao ligar a leitura do print (seção 20). |

Na máquina: **Node.js LTS** (obrigatório) e **Docker Desktop** (opcional).

## 9. Limites do gratuito e caminho de crescimento

Valores de referência; conferir nos sites ao criar as contas.

| Ponto | Limite / risco no gratuito | Quando pesar | Saída |
|---|---|---|---|
| Supabase pausa por inatividade | Pausa após ~1 semana sem uso | Fases paradas no teste | Reativar no painel; no Pro (~US$ 25/mês) não pausa. |
| Supabase banco | ~500 MB | Milhares de corridas | Pro: 8 GB. |
| Supabase backup | Sem backup automático | Sempre | `pg_dump` semanal via GitHub Actions (grátis). |
| Edge Functions | ~500 mil chamadas/mês | Muito longe | Pro. |
| E-mail | Brevo cai no spam | Ao abrir para mais gente | Domínio + Resend. |
| Cloudflare Workers (estático) | Folgado para site estático | — | — |
| Cloudflare Workers AI | 10.000 neurons/dia (cerca de 85 a 110 por imagem lida); passou, dá erro até o dia seguinte | Mais de ~100 imagens por dia | Plano pago do Workers (US$ 0,011 a cada 1.000 neurons) ou limite `leitura_print_por_dia` menor. |

Como tudo é Postgres padrão e TypeScript, dá para trocar de fornecedor sem reescrever as regras.

## 10. Decisões

| Decisão | Motivo |
|---|---|
| Supabase em vez de Firebase | Postgres relacional para a fila e o reprocessamento do PI; tarefas agendadas no gratuito. |
| Cloudflare em vez de Vercel | Vercel grátis proíbe uso comercial e só agenda 1 vez por dia. |
| Supabase em vez de Cloudflare Workers + D1 | D1 (SQLite) tem transações limitadas; login teria que ser feito à mão. |
| App de página única (SPA) | Sem conteúdo público para indexar; hospedagem só estática. |
| Escritas só por funções | Regras garantidas no servidor, não no navegador. |
| Status dependente de horário calculado na leitura | Não depende da pontualidade do relógio. |
| Um relógio por minuto, idempotente | Simples; se atrasar, recupera sozinho. |
| Cálculo do PI em TypeScript compartilhado | Mesma conta na prévia e no oficial; testável com os exemplos da especificação. |
| Brevo agora, domínio + Resend depois | Custo zero no teste; e-mail confiável ao crescer. |
