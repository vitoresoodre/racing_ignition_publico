// Edge Function loja: o site compra um item da Loja da carta (seção 73). Pagamento único, no
// Pix (QR na tela) ou no cartão (página do Mercado Pago, Checkout Pro). O item entra na conta
// quando o pagamento é aprovado (aqui, na volta do site, ou pelo mp-webhook).
//
// Corpo:
//   { acao: 'comprar', item, meio: 'pix' }    → { compra_id, qr_code, qr_code_base64, ticket_url }
//   { acao: 'comprar', item, meio: 'cartao' } → { compra_id, url }
//   { acao: 'atualizar', compra_id }          → { compra } (o site confere se já foi pago)
//   { acao: 'cancelar_pedido', compra_id }    → { ok }
// Resposta de erro: { erro: 'mensagem' } (sempre 200, exceto login ausente).
//
// Um pedido em aberto por piloto: pedir de novo o mesmo item no mesmo meio retoma o pedido;
// outro, só depois de concluir ou cancelar. Pedido com mais de 24 h vence sozinho.

import { createClient } from 'npm:@supabase/supabase-js@2';
import { AMBIENTE, SITE, URL_WEBHOOK, mp, registrar, sincronizarCompraLoja, type CompraLoja } from '../_mercadopago/mercadopago.ts';
import { comCors } from '../_shared/cors.ts';

const URL_PROJETO = Deno.env.get('SUPABASE_URL')!;
const servico = createClient(URL_PROJETO, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);

const cors = { 'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type' };

function responder(corpo: unknown, status = 200): Response {
  return new Response(JSON.stringify(corpo), { status, headers: { ...cors, 'Content-Type': 'application/json' } });
}

const VALIDADE_PEDIDO_MS = 24 * 3_600_000;
const NOME_MEIO = { cartao: 'no cartão', pix: 'no Pix' } as const;

interface Item { id: string; nome: string; preco: number; ativo: boolean }

function origemDoPedido(req: Request): { ip: string | null; aparelho: string | null } {
  const ip = req.headers.get('cf-connecting-ip') ?? req.headers.get('x-real-ip')
    ?? req.headers.get('x-forwarded-for')?.split(',')[0]?.trim() ?? null;
  return { ip, aparelho: req.headers.get('user-agent') };
}

async function ultimoAceite(pilotoId: string): Promise<Record<string, unknown>> {
  const { data } = await servico.from('aceite_termos').select('termos_versao, privacidade_versao, aceito_em')
    .eq('piloto_id', pilotoId).order('aceito_em', { ascending: false }).limit(1).maybeSingle();
  return data ? { termos_versao: data.termos_versao, privacidade_versao: data.privacidade_versao, termos_aceitos_em: data.aceito_em } : {};
}

/** Desiste do pedido: o Pix é cancelado no Mercado Pago; a compra fica expirada. */
async function cancelarPedido(c: CompraLoja): Promise<void> {
  if (c.meio === 'pix' && c.mp_id) {
    await mp('PUT', `/v1/payments/${c.mp_id}`, { status: 'cancelled' }).catch(() => undefined);
  }
  const { error } = await servico.rpc('loja_compra_atualizar', { p_compra: c.id, p_status: 'expirada' });
  if (error) throw new Error(error.message);
}

/** O pedido em aberto do piloto (o vencido é conferido e cancelado aqui). */
async function pedidoAberto(pilotoId: string): Promise<CompraLoja | null> {
  const { data } = await servico.from('loja_compra').select('*').eq('piloto_id', pilotoId).eq('status', 'pendente').maybeSingle();
  if (!data) return null;
  const c = data as CompraLoja;
  if (Date.now() - new Date(c.criada_em).getTime() > VALIDADE_PEDIDO_MS) {
    const atual = await sincronizarCompraLoja(servico, c).catch(() => c);
    if (atual.status !== 'pendente') return null;
    await cancelarPedido(c);
    return null;
  }
  return c;
}

async function minhaCompra(id: string, pilotoId: string): Promise<CompraLoja> {
  const { data } = await servico.from('loja_compra').select('*').eq('id', id).maybeSingle();
  if (!data || data.piloto_id !== pilotoId) throw new Error('Compra não encontrada.');
  return data as CompraLoja;
}

type TransacaoPix = { qr_code?: string; qr_code_base64?: string; ticket_url?: string };

Deno.serve(comCors(async (req) => {
  if (req.method === 'OPTIONS') return new Response(null, { headers: cors });

  const token = (req.headers.get('Authorization') ?? '').replace(/^Bearer\s+/i, '');
  const { data: quem } = await servico.auth.getUser(token);
  if (!quem?.user) return responder({ erro: 'Faça login para continuar.' }, 401);
  const eu = quem.user;

  // Como o piloto: a liberação da loja e o catálogo que ele enxerga (RLS).
  const comoUsuario = createClient(URL_PROJETO, Deno.env.get('SUPABASE_ANON_KEY')!, {
    global: { headers: { Authorization: `Bearer ${token}` } },
  });
  const { data: ve } = await comoUsuario.rpc('ve_loja');
  if (!ve) return responder({ erro: 'A loja ainda não está aberta.' });

  const corpo = await req.json().catch(() => ({}));
  const { ip, aparelho } = origemDoPedido(req);

  try {
    if (corpo.acao === 'comprar') {
      const meio = corpo.meio as 'pix' | 'cartao';
      if (!['pix', 'cartao'].includes(meio)) return responder({ erro: 'Escolha Pix ou cartão.' });
      const { data: itemData } = await comoUsuario.from('loja_item').select('id, nome, preco, ativo')
        .eq('id', String(corpo.item ?? '')).maybeSingle();
      const item = itemData as Item | null;
      if (!item) return responder({ erro: 'Item não encontrado na loja.' });
      const { data: tenho } = await servico.from('loja_posse').select('item_id').eq('piloto_id', eu.id).eq('item_id', item.id).maybeSingle();
      if (tenho) return responder({ erro: 'Você já tem este item.' });
      if (meio === 'pix' && !eu.email) return responder({ erro: 'Sua conta está sem e-mail.' });

      const aberto = await pedidoAberto(eu.id);
      if (aberto && !(aberto.item_id === item.id && aberto.meio === meio)) {
        return responder({
          erro: `Você já tem um pedido em aberto ${NOME_MEIO[aberto.meio]}. Conclua ou cancele esse pedido antes de começar outro.`,
          pedido_aberto: aberto.id,
        });
      }
      const valor = Number(item.preco);
      let compra = aberto;
      if (!compra) {
        const { data, error } = await servico.from('loja_compra').insert({
          piloto_id: eu.id, item_id: item.id, meio, ambiente: AMBIENTE, valor,
        }).select('*').single();
        if (error) throw new Error(/loja_compra_um_pedido/.test(error.message) ? 'Você já tem um pedido em aberto.' : error.message);
        compra = data as CompraLoja;
      }
      await registrar(servico, {
        evento: 'pedido', origem: 'site', piloto: eu.id, mpTipo: 'payment', mpId: compra.mp_id, status: meio, valor: compra.valor,
        ip, aparelho, dados: { loja_compra: compra.id, loja_item: item.id, meio, ambiente: AMBIENTE, retomada: !!aberto, ...(await ultimoAceite(eu.id)) },
      });
      const descricao = `Racing Ignition - ${item.nome} (carta)`;

      if (meio === 'pix') {
        if (compra.mp_id) {
          const atual = await mp<{ point_of_interaction?: { transaction_data?: TransacaoPix } }>('GET', `/v1/payments/${compra.mp_id}`);
          const t = atual.point_of_interaction?.transaction_data ?? {};
          return responder({ compra_id: compra.id, qr_code: t.qr_code, qr_code_base64: t.qr_code_base64, ticket_url: t.ticket_url });
        }
        const expira = new Date(Date.now() + VALIDADE_PEDIDO_MS).toISOString().replace('Z', '-00:00');
        const pag = await mp<{ id: number; point_of_interaction?: { transaction_data?: TransacaoPix } }>('POST', '/v1/payments', {
          transaction_amount: Number(compra.valor),
          description: descricao,
          payment_method_id: 'pix',
          payer: { email: eu.email },
          external_reference: compra.id,
          notification_url: URL_WEBHOOK,
          date_of_expiration: expira,
        }, compra.id);
        await servico.from('loja_compra').update({ mp_id: String(pag.id) }).eq('id', compra.id);
        const t = pag.point_of_interaction?.transaction_data ?? {};
        return responder({ compra_id: compra.id, qr_code: t.qr_code, qr_code_base64: t.qr_code_base64, ticket_url: t.ticket_url });
      }

      // Cartão: a página de pagamento do Mercado Pago (pagamento único, sem parcelar).
      const volta = `${SITE}/loja?compra=${compra.id}`;
      const pref = await mp<{ init_point: string }>('POST', '/checkout/preferences', {
        items: [{ id: item.id, title: descricao, quantity: 1, unit_price: Number(compra.valor), currency_id: 'BRL' }],
        payer: eu.email ? { email: eu.email } : undefined,
        external_reference: compra.id,
        notification_url: URL_WEBHOOK,
        back_urls: { success: volta, failure: volta, pending: volta },
        auto_return: 'approved',
        payment_methods: { excluded_payment_types: [{ id: 'ticket' }, { id: 'atm' }], installments: 1 },
        statement_descriptor: 'RACINGIGNITION',
        expires: true,
        expiration_date_to: new Date(new Date(compra.criada_em).getTime() + VALIDADE_PEDIDO_MS).toISOString().replace('Z', '-00:00'),
      });
      return responder({ compra_id: compra.id, url: pref.init_point });
    }

    if (corpo.acao === 'atualizar') {
      const c = await minhaCompra(String(corpo.compra_id ?? ''), eu.id);
      if (c.status !== 'pendente') return responder({ compra: c });
      return responder({ compra: await sincronizarCompraLoja(servico, c) });
    }

    if (corpo.acao === 'cancelar_pedido') {
      const c = await minhaCompra(String(corpo.compra_id ?? ''), eu.id);
      if (c.status !== 'pendente') return responder({ erro: 'Esse pedido não está mais em aberto.' });
      const atual = await sincronizarCompraLoja(servico, c).catch(() => c);
      if (atual.status !== 'pendente') return responder({ erro: 'Esse pedido já foi pago ou expirou.' });
      await cancelarPedido(c);
      await registrar(servico, {
        evento: 'acao_piloto', origem: 'site', piloto: eu.id, mpId: c.mp_id, status: 'cancelou_pedido', valor: c.valor,
        ip, aparelho, dados: { loja_compra: c.id, loja_item: c.item_id },
      });
      return responder({ ok: true });
    }

    return responder({ erro: 'Ação desconhecida.' });
  } catch (e) {
    return responder({ erro: e instanceof Error ? e.message : String(e) });
  }
}));
