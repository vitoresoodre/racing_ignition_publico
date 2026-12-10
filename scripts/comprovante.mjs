// Dossiê dos pagamentos de um piloto: `npm run comprovante -- <ID da PSN ou e-mail>`
// (especificação, seção 33.7).
//
// Junta num arquivo o que prova uma compra numa contestação (chargeback) ou reclamação:
// a conta, os aceites dos termos, os pedidos (com IP, aparelho e o aceite da renovação), a
// linha do tempo do registro dos pagamentos, a conferência na hora com o Mercado Pago e o uso
// do plano depois de pago. Grava em <DADOS>/registros/comprovantes/ (fora do git e do OneDrive, scripts/pastaDados.mjs):
//   AAAA-MM-DD-HHMM_<id-da-psn>.md
// É o arquivo para anexar no painel do Mercado Pago quando chegar uma contestação.
//
// Usa o Supabase CLI já logado e linkado (como o backup) e o token do Mercado Pago de
// produção em .env.mp (fora do git). Sem o .env.mp, sai sem a conferência no Mercado Pago.

import { execFile } from 'node:child_process';
import { mkdir, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { DADOS } from './pastaDados.mjs';

const RAIZ = join(dirname(fileURLToPath(import.meta.url)), '..');
const PASTA = join(DADOS, 'registros', 'comprovantes');

/** Roda um SQL no banco linkado e devolve as linhas (JSON do `db query`). */
function consultar(sql) {
  return new Promise(async (resolver, rejeitar) => {
    const arquivo = join(tmpdir(), `racing-comprovante-${process.pid}-${Date.now()}.sql`);
    await writeFile(arquivo, sql, 'utf8');
    execFile('npx', ['supabase', 'db', 'query', '--linked', '-f', arquivo],
      { cwd: RAIZ, shell: true, maxBuffer: 64 * 1024 * 1024 },
      async (erro, saida, erros) => {
        await rm(arquivo, { force: true });
        const texto = `${saida}`;
        const inicio = texto.indexOf('{');
        if (erro || inicio < 0) return rejeitar(new Error(`Falha na consulta ao banco:\n${erros || saida || erro}`));
        try {
          resolver(JSON.parse(texto.slice(inicio)).rows);
        } catch (e) {
          rejeitar(new Error(`Resposta inesperada do banco: ${e.message}`));
        }
      });
  });
}

const literal = (t) => `'${String(t).replace(/'/g, "''")}'`;

/** Data e hora de Brasília. */
function hora(valor) {
  if (!valor) return '—';
  return new Date(valor).toLocaleString('pt-BR', { timeZone: 'America/Sao_Paulo', dateStyle: 'short', timeStyle: 'medium' });
}
const dinheiro = (v) => (v === null || v === undefined ? '—' : `R$ ${Number(v).toFixed(2).replace('.', ',')}`);
const celula = (v) => String(v ?? '—').replace(/\|/g, '/').replace(/\n/g, ' ');

async function tokenMercadoPago() {
  try {
    return (await readFile(join(RAIZ, '.env.mp'), 'utf8')).match(/^MP_ACCESS_TOKEN=(.*)$/m)?.[1]?.trim() ?? null;
  } catch {
    return null;
  }
}

async function mp(token, caminho) {
  const r = await fetch(`https://api.mercadopago.com${caminho}`, { headers: { Authorization: `Bearer ${token}` } });
  const json = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error(`Mercado Pago (${r.status}): ${json.message ?? ''}`);
  return json;
}

// Mesma regra de supabase/functions/_mercadopago/mascara.ts (o Mercado Pago às vezes já manda mascarado).
const mascararEmail = (e) => (!e ? '—' : e.includes('@') ? `${e.split('@')[0].slice(0, 2)}***@${e.split('@')[1]}` : '(mascarado pelo Mercado Pago)');
function mascararDocumento(numero) {
  const d = String(numero ?? '').replace(/\D/g, '');
  if (!d) return '(mascarado pelo Mercado Pago)';
  return d.length === 11 ? `***.${d.slice(3, 6)}.${d.slice(6, 9)}-**` : `***${d.slice(-4)}`;
}

/** Resumo de um id do Mercado Pago, conferido na hora. */
async function conferir(token, a) {
  if (!a.mp_id) return [`- Pedido ${a.id.slice(0, 8)} (${a.meio}): não chegou ao Mercado Pago.`];
  const linhas = [];
  if (a.meio === 'pix' || /^\d+$/.test(a.mp_id)) {
    const p = await mp(token, `/v1/payments/${a.mp_id}`);
    linhas.push(`- **Pagamento ${p.id}** (${p.payment_method_id ?? a.meio}): **${p.status}** (${p.status_detail ?? '—'}), ${dinheiro(p.transaction_amount)}`,
      `  - criado ${hora(p.date_created)} · aprovado ${hora(p.date_approved)}`,
      `  - pagador ${mascararEmail(p.payer?.email)}${p.payer?.identification?.type ? ` · ${p.payer.identification.type} ${mascararDocumento(p.payer.identification.number)}` : ''}${p.card?.last_four_digits ? ` · cartão final ${p.card.last_four_digits}` : ''}`);
    for (const e of p.refunds ?? []) linhas.push(`  - estorno ${e.id}: ${dinheiro(e.amount)} em ${hora(e.date_created)} (${e.status})`);
  } else {
    const pre = await mp(token, `/preapproval/${a.mp_id}`);
    linhas.push(`- **Assinatura ${pre.id}** (cartão): **${pre.status}**, ${dinheiro(pre.auto_recurring?.transaction_amount)} a cada ${pre.auto_recurring?.frequency ?? '?'} ${pre.auto_recurring?.frequency_type ?? ''}`,
      `  - criada ${hora(pre.date_created)} · pagador ${mascararEmail(pre.payer_email)} (id ${pre.payer_id ?? '—'}) · referência ${pre.external_reference ?? '—'}`,
      `  - cobranças: ${pre.summarized?.charged_quantity ?? 0} · total ${dinheiro(pre.summarized?.charged_amount)} · última ${hora(pre.summarized?.last_charged_date)} · próxima ${hora(pre.next_payment_date)}`);
    const cobrancas = await mp(token, `/authorized_payments/search?preapproval_id=${a.mp_id}`).catch(() => ({ results: [] }));
    for (const c of cobrancas.results ?? []) {
      linhas.push(`  - cobrança ${c.id}: ${c.status} · ${dinheiro(c.transaction_amount)} · ${hora(c.debit_date)} · pagamento ${c.payment?.id ?? '—'} ${c.payment?.status ?? ''} (${c.payment?.status_detail ?? '—'})`);
      if (c.payment?.id) {
        const p = await mp(token, `/v1/payments/${c.payment.id}`).catch(() => null);
        if (p?.card?.last_four_digits) linhas.push(`    - cartão final ${p.card.last_four_digits} · aprovado ${hora(p.date_approved)}`);
        for (const e of p?.refunds ?? []) linhas.push(`    - estorno ${e.id}: ${dinheiro(e.amount)} em ${hora(e.date_created)} (${e.status})`);
      }
    }
  }
  return linhas;
}

/** O que guardar de `dados` numa linha da linha do tempo. */
function resumoDados(d) {
  if (!d) return '';
  const chaves = ['plano', 'periodo', 'meio', 'retomada', 'aceite_renovacao_automatica', 'termos_versao', 'privacidade_versao',
    'status_detail', 'valor_estornado', 'cartao_final', 'pagador_email', 'pagador_email_igual_conta', 'pagador_documento',
    'aprovado', 'proxima_cobranca', 'cobrancas', 'data_cobranca', 'pagamento_status', 'acao', 'request_id',
    'valido_ate', 'plano_ate', 'ligacao_recusada', 'recusado', 'encerrada_por_estorno', 'observacao'];
  const partes = chaves.filter((c) => d[c] !== undefined && d[c] !== null).map((c) => `${c}: ${typeof d[c] === 'object' ? JSON.stringify(d[c]) : d[c]}`);
  if (d.antes) partes.push(`antes: ${JSON.stringify(d.antes)}`);
  return partes.join(' · ');
}

async function main() {
  const busca = process.argv.slice(2).join(' ').trim();
  if (!busca) {
    console.error('Uso: npm run comprovante -- <ID da PSN ou e-mail>');
    process.exit(1);
  }
  const filtro = busca.includes('@')
    ? `lower(u.email) = lower(${literal(busca)}) or exists (select 1 from pagamento_registro r where r.piloto_id = p.id and lower(r.email_conta) = lower(${literal(busca)}))`
    : `lower(p.psn_id) = lower(${literal(busca)}) or exists (select 1 from pagamento_registro r where r.piloto_id = p.id and lower(r.psn_id) = lower(${literal(busca)}))`;
  const [p] = await consultar(`
    select p.id, p.psn_id, p.nome_gt7, p.plano, p.plano_ate, p.criado_em, p.removido_em,
           u.email, u.created_at, u.email_confirmed_at, u.last_sign_in_at
    from piloto p left join auth.users u on u.id = p.id
    where ${filtro} limit 1;`);
  if (!p) {
    console.error(`Nenhum piloto encontrado para "${busca}".`);
    process.exit(1);
  }
  const id = literal(p.id);
  // Uma consulta de cada vez: o CLI não aguenta várias ao mesmo tempo.
  const aceites = await consultar(`select termos_versao, privacidade_versao, aceito_em, origem from aceite_termos where piloto_id = ${id} order by aceito_em;`);
  const assinaturas = await consultar(`select * from assinatura where piloto_id = ${id} order by criada_em;`);
  const registro = await consultar(`select * from pagamento_registro where piloto_id = ${id} or assinatura_id in (select id from assinatura where piloto_id = ${id}) order by id;`);
  const uso = await consultar(`
      with pago as (select min(em) desde from pagamento_registro where piloto_id = ${id} and evento = 'plano' and status <> 'piloto')
      select (select desde from pago) desde,
        (select count(*) from lobby where host_id = ${id} and criado_em >= (select desde from pago)) lobbies_criados,
        (select count(*) from inscricao i join lobby l on l.id = i.lobby_id where i.piloto_id = ${id} and l.criado_em >= (select desde from pago)) inscricoes,
        (select count(*) from resultado_corrida r join corrida c on c.id = r.corrida_id where r.piloto_id = ${id} and c.publicado_em >= (select desde from pago)) corridas,
        (select count(*) from lobby_salvo where piloto_id = ${id}) lobbies_salvos;`).catch(() => [{}]);

  const token = await tokenMercadoPago();
  const conferencia = [];
  if (!token) conferencia.push('_Sem o arquivo .env.mp: conferência no Mercado Pago não feita._');
  for (const a of assinaturas) {
    try {
      conferencia.push(...(await conferir(token, a)));
    } catch (e) {
      conferencia.push(`- ${a.mp_id}: não foi possível conferir (${e.message})`);
    }
    if (!token) break;
  }

  const agora = new Date();
  const texto = [
    `# Comprovante de pagamentos — ${p.psn_id}`,
    '',
    `Gerado em ${hora(agora)} (horário de Brasília) a partir do banco do Racing Ignition (racingignition.com.br) e da API do Mercado Pago. Dados do pagador mascarados.`,
    '',
    '## 1. Conta',
    '',
    `- ID da PSN: **${p.psn_id}** · nome no GT7: ${p.nome_gt7 ?? '—'} · id interno ${p.id}`,
    `- E-mail da conta: ${p.email ?? '—'} · confirmado em ${hora(p.email_confirmed_at)}`,
    `- Conta criada em ${hora(p.created_at ?? p.criado_em)} · último acesso ${hora(p.last_sign_in_at)}`,
    `- Plano agora: **${p.plano}**${p.plano_ate ? ` até ${hora(p.plano_ate)}` : ''}${p.removido_em ? ` · conta anonimizada em ${hora(p.removido_em)}` : ''}`,
    '',
    '## 2. Aceite dos termos de uso e da política de privacidade',
    '',
    ...(aceites.length ? aceites.map((a) => `- Termos ${a.termos_versao} e política ${a.privacidade_versao}, aceitos em ${hora(a.aceito_em)} (${a.origem})`) : ['- Nenhum aceite registrado.']),
    '',
    '## 3. Pedidos e assinaturas',
    '',
    '| Criado | Plano | Meio | Valor | Status | Vale até | Id no Mercado Pago |',
    '|---|---|---|---|---|---|---|',
    ...assinaturas.map((a) => `| ${hora(a.criada_em)} | ${a.plano} ${a.periodo} | ${a.meio} | ${dinheiro(a.valor)} | ${a.status} | ${hora(a.valido_ate)} | ${a.mp_id ?? '—'} |`),
    '',
    '## 4. Conferência no Mercado Pago (feita agora)',
    '',
    ...(conferencia.length ? conferencia : ['- Nenhum pedido.']),
    '',
    '## 5. Linha do tempo (registro permanente dos pagamentos)',
    '',
    '| Quando | Evento | Origem | Status | Valor | Id no Mercado Pago | IP | Aparelho | Detalhes |',
    '|---|---|---|---|---|---|---|---|---|',
    ...registro.map((r) => `| ${hora(r.em)} | ${r.evento} | ${r.origem} | ${celula(r.status)} | ${dinheiro(r.valor)} | ${celula(r.mp_id)} | ${celula(r.ip)} | ${celula(r.aparelho?.slice(0, 60))} | ${celula(resumoDados(r.dados))} |`),
    '',
    '## 6. Uso da plataforma depois do primeiro plano pago',
    '',
    uso[0]?.desde
      ? `Desde ${hora(uso[0].desde)}: ${uso[0].lobbies_criados} lobbies criados, ${uso[0].inscricoes} inscrições em lobbies, ${uso[0].corridas} corridas no resultado, ${uso[0].lobbies_salvos} lobbies salvos. Último acesso: ${hora(p.last_sign_in_at)}.`
      : 'Nenhum plano pago entregue no registro.',
    '',
  ].join('\n');

  await mkdir(PASTA, { recursive: true });
  const carimbo = new Date(agora.getTime() - 3 * 3_600_000).toISOString().slice(0, 16).replace('T', '-').replace(':', '');
  const arquivo = join(PASTA, `${carimbo}_${p.psn_id.replace(/[^\w.-]+/g, '_')}.md`);
  await writeFile(arquivo, texto, 'utf8');
  console.log(`Comprovante de ${p.psn_id}: ${assinaturas.length} pedidos, ${registro.length} linhas no registro.`);
  console.log(arquivo);
}

main().catch((e) => {
  console.error(e.message ?? e);
  process.exit(1);
});
