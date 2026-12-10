// Mercado Pago: chamadas à API e sincronização com o banco (seção 33 da especificação).
// Usado pelas Edge Functions `pagamentos` (o site chama) e `mp-webhook` (o Mercado Pago avisa).
// O aviso do Mercado Pago nunca é levado ao pé da letra: a função sempre busca o estado
// atual na API com o token e grava o que veio de lá.
//
// Segredos: MP_ACCESS_TOKEN, MP_AMBIENTE ('teste' | 'producao'), SITE_URL (opcional),
// MP_WEBHOOK_SECRET (opcional; com ele, o webhook confere a assinatura do aviso).

import type { SupabaseClient } from 'npm:@supabase/supabase-js@2';
import { mascararDocumento, mascararEmail } from './mascara.ts';

const API = 'https://api.mercadopago.com';

export const AMBIENTE = Deno.env.get('MP_AMBIENTE') === 'producao' ? 'producao' : 'teste';
export const SITE = (Deno.env.get('SITE_URL') ?? 'https://racingignition.com.br').replace(/\/$/, '');
export const URL_WEBHOOK = `${Deno.env.get('SUPABASE_URL')}/functions/v1/mp-webhook`;

export type Periodo = 'mensal' | 'anual';
export type PlanoPago = 'plus' | 'elite' | 'lider' | 'lider_plus';

export const NOME_PLANO: Record<PlanoPago, string> = {
  plus: 'Piloto Plus',
  elite: 'Piloto Elite',
  lider: 'Líder do Paddock',
  lider_plus: 'Líder do Paddock Plus',
};

export interface Assinatura {
  id: string;
  piloto_id: string;
  plano: PlanoPago;
  periodo: Periodo;
  meio: 'cartao' | 'pix';
  valor: number;
  mp_id: string | null;
  status: string;
  valido_ate: string | null;
}

export async function mp<T = Record<string, unknown>>(
  metodo: 'GET' | 'POST' | 'PUT', caminho: string, corpo?: unknown, idempotencia?: string,
): Promise<T> {
  const cabecalhos: Record<string, string> = {
    Authorization: `Bearer ${Deno.env.get('MP_ACCESS_TOKEN')}`,
    'Content-Type': 'application/json',
  };
  if (idempotencia) cabecalhos['X-Idempotency-Key'] = idempotencia;
  const resp = await fetch(`${API}${caminho}`, {
    method: metodo,
    headers: cabecalhos,
    body: corpo === undefined ? undefined : JSON.stringify(corpo),
  });
  const json = await resp.json().catch(() => ({}));
  if (!resp.ok) {
    const msg = (json as { message?: string }).message ?? `status ${resp.status}`;
    throw new Error(`Mercado Pago (${resp.status}): ${msg}`);
  }
  return json as T;
}

// ---------------------------------------------------------------------------
// Registro permanente dos pagamentos (seção 33.7): a prova numa contestação.
// ---------------------------------------------------------------------------

export interface Registro {
  evento: 'pedido' | 'acao_piloto' | 'aviso_mp' | 'estado_mp';
  origem: 'site' | 'webhook';
  piloto?: string | null;
  assinatura?: string | null;
  mpTipo?: 'payment' | 'preapproval' | 'authorized_payment' | string | null;
  mpId?: string | null;
  status?: string | null;
  valor?: number | null;
  ip?: string | null;
  aparelho?: string | null;
  dados?: Record<string, unknown>;
}

/** Grava no registro. Uma falha aqui nunca derruba o pagamento: só vai para o log da função. */
export async function registrar(banco: SupabaseClient, r: Registro): Promise<void> {
  const { error } = await banco.rpc('pagamento_registrar', {
    p_evento: r.evento, p_origem: r.origem, p_piloto: r.piloto ?? null, p_assinatura: r.assinatura ?? null,
    p_mp_tipo: r.mpTipo ?? null, p_mp_id: r.mpId ?? null, p_status: r.status ?? null, p_valor: r.valor ?? null,
    p_ip: r.ip ?? null, p_aparelho: r.aparelho ?? null, p_dados: r.dados ?? {},
  }).then((x) => x, (e) => ({ error: e }));
  if (error) console.error('registro do pagamento', r.evento, r.mpId, error);
}

/** O que guardar de um pagamento do Mercado Pago (sem dados completos do pagador). */
function resumoPagamento(p: Pagamento, emailConta?: string | null): Record<string, unknown> {
  return {
    status_detail: p.status_detail ?? null,
    valor: p.transaction_amount ?? null,
    valor_estornado: p.transaction_amount_refunded ?? null,
    meio: p.payment_method_id ?? null,
    tipo_meio: p.payment_type_id ?? null,
    cartao_final: p.card?.last_four_digits ?? null,
    criado: p.date_created ?? null,
    aprovado: p.date_approved ?? null,
    external_reference: p.external_reference ?? null,
    pagador_email: mascararEmail(p.payer?.email),
    pagador_email_igual_conta: p.payer?.email && emailConta ? p.payer.email.toLowerCase() === emailConta.toLowerCase() : null,
    pagador_documento: p.payer?.identification?.type
      ? `${p.payer.identification.type} ${mascararDocumento(p.payer.identification.number)}` : null,
    estornos: (p.refunds ?? []).map((e) => ({ id: e.id, valor: e.amount, em: e.date_created, status: e.status })),
  };
}

function resumoPreapproval(pre: Preapproval): Record<string, unknown> {
  return {
    plano_mp: pre.preapproval_plan_id ?? null,
    external_reference: pre.external_reference ?? null,
    pagador_email: mascararEmail(pre.payer_email),
    pagador_id: pre.payer_id ?? null,
    criada: pre.date_created ?? null,
    proxima_cobranca: pre.next_payment_date ?? null,
    cobrancas: pre.summarized?.charged_quantity ?? null,
    ultima_cobranca: pre.summarized?.last_charged_date ?? null,
    valor_cobrado: pre.summarized?.charged_amount ?? null,
  };
}

async function parametro(banco: SupabaseClient, chave: string, padrao: number): Promise<number> {
  const { data } = await banco.from('parametros').select('valor').eq('chave', chave).maybeSingle();
  return data ? Number(data.valor) : padrao;
}

function somarHoras(data: string, horas: number): string {
  return new Date(new Date(data).getTime() + horas * 3_600_000).toISOString();
}

/** Plano do Mercado Pago para (plano, período, valor), criado na primeira vez. */
export async function planoMercadoPago(
  banco: SupabaseClient, plano: PlanoPago, periodo: Periodo, valor: number,
): Promise<string> {
  const { data } = await banco.from('mp_plano').select('mp_plano_id')
    .eq('ambiente', AMBIENTE).eq('plano', plano).eq('periodo', periodo).eq('valor', valor).maybeSingle();
  if (data) return data.mp_plano_id;

  const criado = await mp<{ id: string }>('POST', '/preapproval_plan', {
    reason: `Racing Ignition - ${NOME_PLANO[plano]} (${periodo})`,
    auto_recurring: {
      frequency: periodo === 'anual' ? 12 : 1,
      frequency_type: 'months',
      transaction_amount: valor,
      currency_id: 'BRL',
    },
    payment_methods_allowed: { payment_types: [{ id: 'credit_card' }] },
    back_url: `${SITE}/planos`,
  });
  const { error } = await banco.from('mp_plano').insert({
    ambiente: AMBIENTE, plano, periodo, valor, mp_plano_id: criado.id,
  });
  if (error) {
    // outra chamada criou ao mesmo tempo: usa a que ficou gravada
    const { data: outra } = await banco.from('mp_plano').select('mp_plano_id')
      .eq('ambiente', AMBIENTE).eq('plano', plano).eq('periodo', periodo).eq('valor', valor).maybeSingle();
    if (outra) return outra.mp_plano_id;
    throw new Error(error.message);
  }
  return criado.id;
}

interface Preapproval {
  id: string;
  status: 'pending' | 'authorized' | 'paused' | 'cancelled';
  preapproval_plan_id?: string;
  external_reference?: string;
  payer_email?: string;
  payer_id?: number;
  date_created?: string;
  next_payment_date?: string;
  init_point?: string;
  summarized?: { charged_quantity?: number; last_charged_date?: string; charged_amount?: number };
}

/** Margem entre o pedido gravado no site e a assinatura criada no Mercado Pago (relógios diferentes). */
const MARGEM_PEDIDO_MS = 10 * 60_000;

/**
 * Liga uma assinatura do Mercado Pago a um piloto (quando ainda não está ligada). Usa o
 * pedido "pendente" que o site gravou ao abrir o pagamento (desde 15/10, no máximo um por piloto).
 * Sem `pilotoId` (aviso do webhook), só liga se houver um único pedido para esse plano nas
 * últimas 24 h; se não houver pendente, vale o pedido no cartão cancelado na tela nesse prazo
 * (o piloto terminou de pagar no Mercado Pago depois de cancelar), que volta a valer.
 * Desde 18/10 (seção 33.7): a assinatura criada por pedido vem com o id do pedido
 * (`external_reference`) e é ligada por ele; pela volta do Mercado Pago, só liga a um pedido do
 * próprio piloto feito antes da assinatura (sem pedido, recusa: ninguém puxa a assinatura de outro).
 */
async function ligarPreapproval(
  banco: SupabaseClient, pre: Preapproval, pilotoId?: string,
): Promise<Assinatura | null> {
  const { data: ja } = await banco.from('assinatura').select('*').eq('mp_id', pre.id).maybeSingle();
  if (ja) {
    if (pilotoId && ja.piloto_id !== pilotoId) throw new Error('Essa assinatura é de outra conta.');
    return ja as Assinatura;
  }
  if (pre.external_reference && /^[0-9a-f-]{36}$/i.test(pre.external_reference)) {
    const { data: pedido } = await banco.from('assinatura').select('*')
      .eq('id', pre.external_reference).is('mp_id', null).eq('meio', 'cartao').maybeSingle();
    if (pedido) {
      if (pilotoId && pedido.piloto_id !== pilotoId) throw new Error('Essa assinatura é de outra conta.');
      const { data, error } = await banco.from('assinatura').update({ mp_id: pre.id }).eq('id', pedido.id).select('*').single();
      if (error) throw new Error(error.message);
      return data as Assinatura;
    }
  }
  if (!pre.preapproval_plan_id) return null;
  const { data: plano } = await banco.from('mp_plano').select('*').eq('mp_plano_id', pre.preapproval_plan_id).maybeSingle();
  if (!plano) return null; // assinatura de outro produto

  const buscar = (status: string) => {
    let consulta = banco.from('assinatura').select('*')
      .is('mp_id', null).eq('meio', 'cartao').eq('status', status)
      .eq('plano', plano.plano).eq('periodo', plano.periodo).eq('valor', plano.valor)
      .gte('criada_em', new Date(Date.now() - 86_400_000).toISOString())
      .order('criada_em', { ascending: false });
    if (pilotoId) consulta = consulta.eq('piloto_id', pilotoId);
    return consulta;
  };
  // Só pedidos feitos antes da assinatura (com uma margem para a diferença dos relógios).
  const criadaMp = pre.date_created ? new Date(pre.date_created).getTime() : Date.now();
  const anteriores = (lista: unknown[] | null) => (lista ?? [])
    .filter((p) => new Date((p as { criada_em: string }).criada_em).getTime() <= criadaMp + MARGEM_PEDIDO_MS);
  let pedidos = anteriores((await buscar('pendente')).data);
  if (!pedidos.length) pedidos = anteriores((await buscar('expirada')).data);

  let alvo: Assinatura | null = null;
  if (pilotoId) alvo = (pedidos[0] as Assinatura) ?? null;
  else if (pedidos.length === 1) alvo = pedidos[0] as Assinatura;

  if (alvo) {
    const { data, error } = await banco.from('assinatura').update({ mp_id: pre.id, status: 'pendente' }).eq('id', alvo.id).select('*').single();
    if (error) throw new Error(error.message);
    return data as Assinatura;
  }
  if (!pilotoId) return null;
  throw new Error('Não achamos o seu pedido deste plano. Abra o pagamento pela tela Planos; se você já pagou, fale com a gente pelo e-mail ignitionracing769@gmail.com.');
}

/** E-mail da conta do piloto agora (para comparar com o e-mail de quem pagou). */
async function emailDaConta(banco: SupabaseClient, pilotoId?: string | null): Promise<string | null> {
  if (!pilotoId) return null;
  const { data } = await banco.auth.admin.getUserById(pilotoId).then((x) => x, () => ({ data: null }));
  return data?.user?.email ?? null;
}

export type Origem = 'site' | 'webhook';

/** Busca a assinatura no Mercado Pago e grava o estado (e o plano do piloto). */
export async function sincronizarPreapproval(
  banco: SupabaseClient, preapprovalId: string, pilotoId?: string, origem: Origem = 'site',
): Promise<Assinatura | null> {
  const pre = await mp<Preapproval>('GET', `/preapproval/${encodeURIComponent(preapprovalId)}`);
  let assinatura: Assinatura | null;
  try {
    assinatura = await ligarPreapproval(banco, pre, pilotoId);
  } catch (e) {
    await registrar(banco, {
      evento: 'estado_mp', origem, piloto: pilotoId, mpTipo: 'preapproval', mpId: pre.id, status: pre.status,
      dados: { ...resumoPreapproval(pre), ligacao_recusada: e instanceof Error ? e.message : String(e) },
    });
    throw e;
  }
  await registrar(banco, {
    evento: 'estado_mp', origem, piloto: assinatura?.piloto_id ?? pilotoId, assinatura: assinatura?.id,
    mpTipo: 'preapproval', mpId: pre.id, status: pre.status, dados: resumoPreapproval(pre),
  });
  if (!assinatura) return null;
  // Encerrada pelo estorno da cobrança (encerrarPorEstorno) ou pedido desistido (cancelarPedido): fica expirada.
  if (assinatura.status === 'expirada' && pre.status === 'cancelled') return assinatura;

  const status = { pending: 'pendente', authorized: 'ativa', paused: 'pausada', cancelled: 'cancelada' }[pre.status] ?? 'pendente';
  const cobrou = (pre.summarized?.charged_quantity ?? 0) > 0 || !!pre.summarized?.last_charged_date;
  let validoAte: string | null = null;
  if (pre.status === 'authorized' && cobrou && pre.next_payment_date) {
    validoAte = somarHoras(pre.next_payment_date, await parametro(banco, 'pagamento_tolerancia_horas', 6));
  }
  const { error } = await banco.rpc('assinatura_atualizar', {
    p_assinatura: assinatura.id,
    p_status: status,
    p_valido_ate: validoAte,
    p_proxima_cobranca: pre.status === 'authorized' ? pre.next_payment_date ?? null : null,
  });
  if (error) throw new Error(error.message);
  const { data } = await banco.from('assinatura').select('*').eq('id', assinatura.id).single();
  return data as Assinatura;
}

interface Pagamento {
  id: number;
  status: 'pending' | 'approved' | 'authorized' | 'in_process' | 'in_mediation' | 'rejected' | 'cancelled' | 'refunded' | 'charged_back';
  status_detail?: string;
  transaction_amount?: number;
  transaction_amount_refunded?: number;
  payment_method_id?: string;
  payment_type_id?: string;
  date_created?: string;
  date_approved?: string;
  card?: { last_four_digits?: string };
  payer?: { email?: string; identification?: { type?: string; number?: string } };
  refunds?: { id: number; amount: number; date_created: string; status: string }[];
  external_reference?: string;
  metadata?: { preapproval_id?: string };
  point_of_interaction?: { transaction_data?: { qr_code?: string; qr_code_base64?: string; ticket_url?: string } };
}

/** Assinatura do Mercado Pago a que pertence uma cobrança no cartão (null = não é de assinatura). */
async function assinaturaDaCobranca(pag: Pagamento): Promise<string | null> {
  if (pag.metadata?.preapproval_id) return pag.metadata.preapproval_id;
  const busca = await mp<{ results?: { preapproval_id?: string }[] }>(
    'GET', `/authorized_payments/search?payment_id=${encodeURIComponent(String(pag.id))}`);
  return busca.results?.[0]?.preapproval_id ?? null;
}

/**
 * Estorno ou contestação de uma cobrança da assinatura no cartão (15/10): cancela a renovação no
 * Mercado Pago (se ainda não foi) e encerra o plano na hora, como no estorno do Pix.
 */
async function encerrarPorEstorno(banco: SupabaseClient, preapprovalId: string, origem: Origem): Promise<Assinatura | null> {
  let pre = await mp<Preapproval>('GET', `/preapproval/${encodeURIComponent(preapprovalId)}`);
  if (pre.status !== 'cancelled') {
    await mp('PUT', `/preapproval/${encodeURIComponent(preapprovalId)}`, { status: 'cancelled' }).catch(() => undefined);
    pre = { ...pre, status: 'cancelled' };
  }
  const assinatura = await ligarPreapproval(banco, pre);
  await registrar(banco, {
    evento: 'estado_mp', origem, piloto: assinatura?.piloto_id, assinatura: assinatura?.id,
    mpTipo: 'preapproval', mpId: pre.id, status: pre.status, dados: { ...resumoPreapproval(pre), encerrada_por_estorno: true },
  });
  if (!assinatura) return null;
  const { error } = await banco.rpc('assinatura_atualizar', {
    p_assinatura: assinatura.id, p_status: 'expirada', p_valido_ate: new Date().toISOString(), p_proxima_cobranca: null,
  });
  if (error) throw new Error(error.message);
  const { data } = await banco.from('assinatura').select('*').eq('id', assinatura.id).single();
  return data as Assinatura;
}

// ---------------------------------------------------------------------------
// Loja da carta (seção 73): compra avulsa de um item, no Pix ou no cartão (Checkout Pro).
// ---------------------------------------------------------------------------

export interface CompraLoja {
  id: string;
  piloto_id: string;
  item_id: string;
  meio: 'pix' | 'cartao';
  valor: number;
  status: 'pendente' | 'paga' | 'expirada' | 'recusada' | 'estornada';
  mp_id: string | null;
  criada_em: string;
}

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/** O pagamento é de uma compra da loja? (external_reference = id da compra) */
async function compraDoPagamento(banco: SupabaseClient, pag: Pagamento): Promise<CompraLoja | null> {
  if (!pag.external_reference || !UUID.test(pag.external_reference)) return null;
  const { data } = await banco.from('loja_compra').select('*').eq('id', pag.external_reference).maybeSingle();
  return (data as CompraLoja | null) ?? null;
}

/** Grava o estado do pagamento na compra (o item entra na conta ao pagar e sai no estorno). */
async function sincronizarCompra(banco: SupabaseClient, compra: CompraLoja, pag: Pagamento, origem: Origem): Promise<CompraLoja> {
  await registrar(banco, {
    evento: 'estado_mp', origem, piloto: compra.piloto_id, mpTipo: 'payment', mpId: String(pag.id), status: pag.status,
    valor: pag.transaction_amount,
    dados: { ...resumoPagamento(pag, await emailDaConta(banco, compra.piloto_id)), loja_compra: compra.id, loja_item: compra.item_id },
  });
  // No cartão (Checkout Pro), o id do pagamento só existe depois: guarda o primeiro que aparecer.
  if (!compra.mp_id) {
    await banco.from('loja_compra').update({ mp_id: String(pag.id) }).eq('id', compra.id).is('mp_id', null);
  }
  const novo = pag.status === 'approved' ? 'paga'
    : pag.status === 'rejected' ? (compra.meio === 'cartao' ? null : 'recusada') // cartão recusado: pode tentar de novo no mesmo link
    : ['refunded', 'charged_back'].includes(pag.status) ? 'estornada'
    : pag.status === 'cancelled' ? (compra.status === 'paga' ? 'estornada' : 'expirada')
    : null;
  if (novo && novo !== compra.status) {
    const { error } = await banco.rpc('loja_compra_atualizar', { p_compra: compra.id, p_status: novo });
    if (error) throw new Error(error.message);
  }
  const { data } = await banco.from('loja_compra').select('*').eq('id', compra.id).single();
  return data as CompraLoja;
}

/** Confere uma compra da loja no Mercado Pago (o pagamento pelo id, ou a busca pela referência no cartão). */
export async function sincronizarCompraLoja(banco: SupabaseClient, compra: CompraLoja, origem: Origem = 'site'): Promise<CompraLoja> {
  let pag: Pagamento | null = null;
  if (compra.mp_id) {
    pag = await mp<Pagamento>('GET', `/v1/payments/${encodeURIComponent(compra.mp_id)}`);
  } else {
    const busca = await mp<{ results?: Pagamento[] }>(
      'GET', `/v1/payments/search?external_reference=${encodeURIComponent(compra.id)}&sort=date_created&criteria=desc`);
    const lista = busca.results ?? [];
    pag = lista.find((p) => p.status === 'approved') ?? lista[0] ?? null;
  }
  if (!pag) return compra;
  return sincronizarCompra(banco, compra, pag, origem);
}

/** Pagamento avulso (Pix), cobrança de uma assinatura no cartão ou compra da loja. */
export async function sincronizarPagamento(
  banco: SupabaseClient, pagamentoId: string, origem: Origem = 'site',
): Promise<Assinatura | null> {
  const pag = await mp<Pagamento>('GET', `/v1/payments/${encodeURIComponent(pagamentoId)}`);

  // Loja da carta (seção 73): não é plano.
  const compra = await compraDoPagamento(banco, pag);
  if (compra) {
    await sincronizarCompra(banco, compra, pag, origem);
    return null;
  }

  const { data: a } = await banco.from('assinatura').select('*').eq('mp_id', String(pag.id)).maybeSingle();
  if (!a || a.meio !== 'pix') {
    // Cobrança de assinatura: estorno e contestação encerram; o resto só sincroniza a assinatura.
    const preapprovalId = await assinaturaDaCobranca(pag);
    // Cada cobrança do cartão fica no registro, com a assinatura a que pertence.
    const { data: dona } = preapprovalId
      ? await banco.from('assinatura').select('id, piloto_id').eq('mp_id', preapprovalId).maybeSingle()
      : { data: null };
    await registrar(banco, {
      evento: 'estado_mp', origem, piloto: dona?.piloto_id, assinatura: dona?.id, mpTipo: 'payment',
      mpId: String(pag.id), status: pag.status, valor: pag.transaction_amount,
      dados: { ...resumoPagamento(pag, await emailDaConta(banco, dona?.piloto_id)), assinatura_mp: preapprovalId },
    });
    if (!preapprovalId) return null;
    if (pag.status === 'refunded' || pag.status === 'charged_back') return encerrarPorEstorno(banco, preapprovalId, origem);
    return sincronizarPreapproval(banco, preapprovalId, undefined, origem);
  }
  const assinatura = a as Assinatura;
  await registrar(banco, {
    evento: 'estado_mp', origem, piloto: assinatura.piloto_id, assinatura: assinatura.id, mpTipo: 'payment',
    mpId: String(pag.id), status: pag.status, valor: pag.transaction_amount,
    dados: resumoPagamento(pag, await emailDaConta(banco, assinatura.piloto_id)),
  });

  if (pag.status === 'approved') {
    if (assinatura.status === 'paga') return assinatura; // aviso repetido
    // Renovação do mesmo plano soma o período (1 ou 12 meses) ao que ainda falta.
    const { data: atual } = await banco.from('assinatura').select('valido_ate')
      .eq('piloto_id', assinatura.piloto_id).eq('plano', assinatura.plano).neq('id', assinatura.id)
      .in('status', ['ativa', 'pausada', 'cancelada', 'paga']).gt('valido_ate', new Date().toISOString())
      .order('valido_ate', { ascending: false }).limit(1).maybeSingle();
    const base = atual?.valido_ate ? new Date(atual.valido_ate) : new Date();
    if (assinatura.periodo === 'anual') base.setFullYear(base.getFullYear() + 1);
    else base.setMonth(base.getMonth() + 1);
    const { error } = await banco.rpc('assinatura_atualizar', {
      p_assinatura: assinatura.id, p_status: 'paga', p_valido_ate: base.toISOString(), p_proxima_cobranca: null,
    });
    if (error) throw new Error(error.message);
  } else if (['rejected', 'cancelled', 'refunded', 'charged_back'].includes(pag.status)) {
    const status = pag.status === 'rejected' ? 'recusada' : 'expirada';
    // Estorno de um Pix já pago: o plano deixa de valer agora.
    const validoAte = assinatura.status === 'paga' ? new Date().toISOString() : null;
    const { error } = await banco.rpc('assinatura_atualizar', {
      p_assinatura: assinatura.id, p_status: status, p_valido_ate: validoAte, p_proxima_cobranca: null,
    });
    if (error) throw new Error(error.message);
  }
  const { data } = await banco.from('assinatura').select('*').eq('id', assinatura.id).single();
  return data as Assinatura;
}

/** Cobrança de uma assinatura (tópico subscription_authorized_payment). */
export async function sincronizarCobranca(
  banco: SupabaseClient, cobrancaId: string, origem: Origem = 'webhook',
): Promise<Assinatura | null> {
  const cob = await mp<{
    preapproval_id?: string; status?: string; transaction_amount?: number; debit_date?: string;
    date_created?: string; retry_attempt?: number; payment?: { id?: number; status?: string; status_detail?: string };
  }>('GET', `/authorized_payments/${encodeURIComponent(cobrancaId)}`);
  const { data: dona } = cob.preapproval_id
    ? await banco.from('assinatura').select('id, piloto_id').eq('mp_id', cob.preapproval_id).maybeSingle()
    : { data: null };
  await registrar(banco, {
    evento: 'estado_mp', origem, piloto: dona?.piloto_id, assinatura: dona?.id, mpTipo: 'authorized_payment',
    mpId: cobrancaId, status: cob.status ?? null, valor: cob.transaction_amount ?? null,
    dados: {
      assinatura_mp: cob.preapproval_id ?? null, data_cobranca: cob.debit_date ?? null, criada: cob.date_created ?? null,
      tentativa: cob.retry_attempt ?? null, pagamento_id: cob.payment?.id ?? null,
      pagamento_status: cob.payment?.status ?? null, pagamento_detalhe: cob.payment?.status_detail ?? null,
    },
  });
  return cob.preapproval_id ? sincronizarPreapproval(banco, cob.preapproval_id, undefined, origem) : null;
}
