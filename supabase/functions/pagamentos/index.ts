// Edge Function pagamentos: o site pede para assinar ou pagar um plano (seção 33).
//
// Corpo:
//   { acao: 'assinar', plano, periodo, aceite_renovacao, email_mp } → { url } (página de pagamento do Mercado Pago, cartão;
//     `email_mp`: e-mail da conta do Mercado Pago de quem paga, usado na assinatura do pedido)
//   { acao: 'pix', plano, periodo }       → { assinatura_id, qr_code, qr_code_base64, ticket_url } (1 mês ou 12 meses)
//   { acao: 'confirmar', preapproval_id } → { assinatura } (volta do Mercado Pago para /planos)
//   { acao: 'atualizar', assinatura_id }  → { assinatura } (o site confere se o Pix já foi pago)
//   { acao: 'cancelar', assinatura_id }   → { assinatura } (cancela a renovação; vale até o fim)
//   { acao: 'cancelar_pedido', assinatura_id } → { ok } (desiste do pedido em aberto; o Pix é cancelado no Mercado Pago)
// Resposta de erro: { erro: 'mensagem' } (sempre 200, exceto login ausente).
//
// Um pedido em aberto por piloto (15/10, pedido do Vitor): pedir de novo o mesmo plano, período e
// meio retoma o pedido (o mesmo link do cartão ou o mesmo QR do Pix); outro pedido só depois de
// concluir ou cancelar. Pedido com mais de 24 h vence sozinho (o QR do Pix vale 24 h). O banco
// garante (índice `assinatura_um_pedido`).
//
// Plano pelo apoio ao paddock (seção 29.9): quem ganha um plano por ser apoiador não paga esse plano
// e, num plano maior, paga com o preço do plano do apoio descontado.

import { createClient } from 'npm:@supabase/supabase-js@2';
import {
  AMBIENTE, NOME_PLANO, SITE, URL_WEBHOOK, mp, planoMercadoPago, registrar, sincronizarPagamento, sincronizarPreapproval,
  type Assinatura, type Periodo, type PlanoPago,
} from '../_mercadopago/mercadopago.ts';
import { mascararEmail } from '../_mercadopago/mascara.ts';
import { comCors } from '../_shared/cors.ts';

const URL_PROJETO = Deno.env.get('SUPABASE_URL')!;
const servico = createClient(URL_PROJETO, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);

const cors = {
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
};

function responder(corpo: unknown, status = 200): Response {
  return new Response(JSON.stringify(corpo), { status, headers: { ...cors, 'Content-Type': 'application/json' } });
}

const PLANOS: PlanoPago[] = ['plus', 'elite', 'lider', 'lider_plus'];

async function preco(plano: PlanoPago, periodo: Periodo): Promise<number> {
  const { data } = await servico.from('plano_preco').select('valor').eq('plano', plano).eq('periodo', periodo).maybeSingle();
  if (!data) throw new Error('Plano sem preço.');
  return Number(data.valor);
}

const ORDEM_PLANOS = ['piloto', 'plus', 'elite', 'lider', 'lider_plus'];

/**
 * Preço para este piloto (seção 29.9): o plano do apoio ao paddock e os menores são de graça; o desconto
 * (o preço do plano do apoio) vale só no Piloto Elite (03/11). Líder e Líder Plus, preço cheio.
 */
async function precoPara(pilotoId: string, plano: PlanoPago, periodo: Periodo): Promise<number> {
  const cheio = await preco(plano, periodo);
  const { data, error } = await servico.rpc('plano_de_apoio', { p_piloto: pilotoId });
  if (error) throw new Error(error.message);
  const apoio = (data as { plano: PlanoPago; paddock_nome: string }[] | null)?.[0];
  if (!apoio) return cheio;
  if (ORDEM_PLANOS.indexOf(plano) <= ORDEM_PLANOS.indexOf(apoio.plano)) {
    throw new Error(`Você já tem o ${NOME_PLANO[apoio.plano]} de graça por ser apoiador do paddock ${apoio.paddock_nome}.`);
  }
  if (plano !== 'elite') return cheio;
  return Math.round((cheio - await preco(apoio.plano, periodo)) * 100) / 100;
}

const VALIDADE_PEDIDO_MS = 24 * 3_600_000;

/** Desiste de um pedido em aberto: o Pix é cancelado no Mercado Pago; o pedido fica expirado. */
async function cancelarPedido(a: Assinatura): Promise<void> {
  if (a.meio === 'pix' && a.mp_id) {
    await mp('PUT', `/v1/payments/${a.mp_id}`, { status: 'cancelled' }).catch(() => undefined);
  }
  // Cartão com assinatura criada pelo pedido (seção 33.7): cancela também no Mercado Pago.
  if (a.meio === 'cartao' && a.mp_id) {
    await mp('PUT', `/preapproval/${a.mp_id}`, { status: 'cancelled' }).catch(() => undefined);
  }
  const { error } = await servico.from('assinatura').update({ status: 'expirada', atualizada_em: new Date().toISOString() })
    .eq('id', a.id).eq('status', 'pendente');
  if (error) throw new Error(error.message);
}

/** O pedido em aberto do piloto (o vencido, com mais de 24 h, é cancelado aqui). */
async function pedidoAberto(pilotoId: string): Promise<Assinatura | null> {
  const { data } = await servico.from('assinatura').select('*').eq('piloto_id', pilotoId).eq('status', 'pendente').maybeSingle();
  if (!data) return null;
  const a = data as Assinatura & { criada_em: string };
  if (Date.now() - new Date(a.criada_em).getTime() > VALIDADE_PEDIDO_MS) {
    // Pix: confere antes se não foi pago no último instante.
    if (a.meio === 'pix' && a.mp_id) {
      const atual = await sincronizarPagamento(servico, a.mp_id);
      if (atual && atual.status !== 'pendente') return null;
    }
    await cancelarPedido(a);
    return null;
  }
  return a;
}

const NOME_MEIO = { cartao: 'no cartão', pix: 'no Pix' } as const;

/** Erro de quem tenta outro pedido com um em aberto. */
function erroPedidoAberto(a: Assinatura): Response {
  return responder({
    erro: `Você já tem um pedido em aberto: ${NOME_PLANO[a.plano]} ${a.periodo} ${NOME_MEIO[a.meio]}. Conclua ou cancele esse pedido antes de começar outro.`,
    pedido_aberto: a.id,
  });
}

/** De onde veio o pedido: IP e aparelho (prova numa contestação, seção 33.7). */
function origemDoPedido(req: Request): { ip: string | null; aparelho: string | null } {
  const ip = req.headers.get('cf-connecting-ip') ?? req.headers.get('x-real-ip')
    ?? req.headers.get('x-forwarded-for')?.split(',')[0]?.trim() ?? null;
  return { ip, aparelho: req.headers.get('user-agent') };
}

/** Os termos e a política que o piloto aceitou por último. */
async function ultimoAceite(pilotoId: string): Promise<Record<string, unknown>> {
  const { data } = await servico.from('aceite_termos').select('termos_versao, privacidade_versao, aceito_em')
    .eq('piloto_id', pilotoId).order('aceito_em', { ascending: false }).limit(1).maybeSingle();
  return data ? { termos_versao: data.termos_versao, privacidade_versao: data.privacidade_versao, termos_aceitos_em: data.aceito_em } : {};
}

async function parametroAtivo(chave: string): Promise<boolean> {
  const { data } = await servico.from('parametros').select('valor').eq('chave', chave).maybeSingle();
  return Number(data?.valor ?? 0) >= 1;
}

async function minhaAssinatura(id: string, pilotoId: string): Promise<Assinatura> {
  const { data } = await servico.from('assinatura').select('*').eq('id', id).maybeSingle();
  if (!data || data.piloto_id !== pilotoId) throw new Error('Assinatura não encontrada.');
  return data as Assinatura;
}

Deno.serve(comCors(async (req) => {
  if (req.method === 'OPTIONS') return new Response(null, { headers: cors });

  const token = (req.headers.get('Authorization') ?? '').replace(/^Bearer\s+/i, '');
  const { data: quem } = await servico.auth.getUser(token);
  if (!quem?.user) return responder({ erro: 'Faça login para continuar.' }, 401);
  const eu = quem.user;

  const comoUsuario = createClient(URL_PROJETO, Deno.env.get('SUPABASE_ANON_KEY')!, {
    global: { headers: { Authorization: `Bearer ${token}` } },
  });
  const { data: pode } = await comoUsuario.rpc('pode_pagar');
  if (!pode) return responder({ erro: 'O pagamento dos planos ainda não está aberto.' });

  const corpo = await req.json().catch(() => ({}));
  const { ip, aparelho } = origemDoPedido(req);
  /** Ação do piloto no registro dos pagamentos (seção 33.7). */
  const anotarAcao = (acao: string, a?: Assinatura | null, extra: Record<string, unknown> = {}) => registrar(servico, {
    evento: 'acao_piloto', origem: 'site', piloto: eu.id, assinatura: a?.id, mpId: a?.mp_id ?? null,
    status: acao, valor: a?.valor ?? null, ip, aparelho, dados: extra,
  });
  try {
    if (corpo.acao === 'assinar') {
      const plano = corpo.plano as PlanoPago;
      const periodo = corpo.periodo as Periodo;
      if (!PLANOS.includes(plano) || !['mensal', 'anual'].includes(periodo)) return responder({ erro: 'Plano inválido.' });
      const aberto = await pedidoAberto(eu.id);
      if (aberto && !(aberto.meio === 'cartao' && aberto.plano === plano && aberto.periodo === periodo)) return erroPedidoAberto(aberto);
      const valor = await precoPara(eu.id, plano, periodo);
      const porPedido = await parametroAtivo('pagamento_cartao_por_pedido');
      // O Mercado Pago só aceita pagar a assinatura do pedido logado na conta com este e-mail (teste de 18/10).
      const emailMp = String(corpo.email_mp ?? eu.email ?? '').trim().toLowerCase();
      if (porPedido && (emailMp.length > 254 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(emailMp))) {
        return responder({ erro: 'Informe o e-mail da sua conta do Mercado Pago.' });
      }
      // Pedido pendente: a volta do Mercado Pago (ou o webhook) liga a assinatura a este piloto.
      // O mesmo pedido em aberto é retomado (mesmo link), sem criar outro.
      let pedido = aberto;
      if (!pedido) {
        const { data, error } = await servico.from('assinatura').insert({
          piloto_id: eu.id, plano, periodo, meio: 'cartao', ambiente: AMBIENTE, valor,
        }).select('*').single();
        if (error) throw new Error(/assinatura_um_pedido/.test(error.message) ? 'Você já tem um pedido em aberto.' : error.message);
        pedido = data as Assinatura;
      } else if (Number(pedido.valor) !== valor) {
        // O preço mudou desde o pedido (virou ou deixou de ser apoiador, seção 29.9): o pedido acompanha.
        const { data, error } = await servico.from('assinatura').update({ valor }).eq('id', pedido.id).select('*').single();
        if (error) throw new Error(error.message);
        pedido = data as Assinatura;
      }
      await registrar(servico, {
        evento: 'pedido', origem: 'site', piloto: eu.id, assinatura: pedido.id, mpId: pedido.mp_id, status: 'cartao',
        valor, ip, aparelho, dados: {
          plano, periodo, meio: 'cartao', ambiente: AMBIENTE, retomada: !!aberto,
          aceite_renovacao_automatica: corpo.aceite_renovacao === true,
          modo: porPedido ? 'assinatura_do_pedido' : 'link_do_plano', ...(await ultimoAceite(eu.id)),
          ...(porPedido ? { email_mercado_pago: mascararEmail(emailMp), email_mercado_pago_igual_conta: emailMp === (eu.email ?? '').toLowerCase() } : {}),
        },
      });

      if (porPedido) {
        // Seção 33.7: a assinatura do Mercado Pago nasce com o id do pedido (external_reference).
        // Retomada: mesmo e-mail, mesmo link; e-mail trocado, a assinatura antiga é cancelada e nasce outra.
        if (pedido.mp_id) {
          const atual = await mp<{ init_point: string; status: string; payer_email?: string }>('GET', `/preapproval/${pedido.mp_id}`);
          if (atual.status === 'pending' && (atual.payer_email ?? '').toLowerCase() === emailMp) return responder({ url: atual.init_point });
          await mp('PUT', `/preapproval/${pedido.mp_id}`, { status: 'cancelled' }).catch(() => undefined);
        }
        const criada = await mp<{ id: string; init_point: string }>('POST', '/preapproval', {
          reason: `Racing Ignition - ${NOME_PLANO[plano]} (${periodo})`,
          external_reference: pedido.id,
          payer_email: emailMp,
          auto_recurring: {
            frequency: periodo === 'anual' ? 12 : 1, frequency_type: 'months', transaction_amount: valor, currency_id: 'BRL',
          },
          back_url: `${SITE}/planos`,
          status: 'pending',
        }, pedido.mp_id ? `${pedido.id}:${Date.now()}` : pedido.id);
        const { error } = await servico.from('assinatura').update({ mp_id: criada.id }).eq('id', pedido.id);
        if (error) throw new Error(error.message);
        return responder({ url: criada.init_point });
      }
      const planoMp = await planoMercadoPago(servico, plano, periodo, valor);
      const info = await mp<{ init_point: string }>('GET', `/preapproval_plan/${planoMp}`);
      return responder({ url: info.init_point });
    }

    if (corpo.acao === 'pix') {
      const plano = corpo.plano as PlanoPago;
      const periodo = (corpo.periodo ?? 'anual') as Periodo;
      if (!PLANOS.includes(plano) || !['mensal', 'anual'].includes(periodo)) return responder({ erro: 'Plano inválido.' });
      if (!eu.email) return responder({ erro: 'Sua conta está sem e-mail.' });
      const aberto = await pedidoAberto(eu.id);
      if (aberto && !(aberto.meio === 'pix' && aberto.plano === plano && aberto.periodo === periodo)) return erroPedidoAberto(aberto);
      const anotarPedido = async (a: Assinatura, mpId: string | null) => registrar(servico, {
        evento: 'pedido', origem: 'site', piloto: eu.id, assinatura: a.id, mpTipo: 'payment', mpId, status: 'pix',
        valor: a.valor, ip, aparelho,
        dados: { plano, periodo, meio: 'pix', ambiente: AMBIENTE, retomada: !!aberto, ...(await ultimoAceite(eu.id)) },
      });
      // O mesmo Pix em aberto: devolve o QR que já existe, sem gerar outro.
      if (aberto?.mp_id) {
        await anotarPedido(aberto, aberto.mp_id);
        const atual = await mp<{ point_of_interaction?: { transaction_data?: { qr_code?: string; qr_code_base64?: string; ticket_url?: string } } }>(
          'GET', `/v1/payments/${aberto.mp_id}`);
        const t = atual.point_of_interaction?.transaction_data ?? {};
        return responder({ assinatura_id: aberto.id, qr_code: t.qr_code, qr_code_base64: t.qr_code_base64, ticket_url: t.ticket_url });
      }
      const valor = await precoPara(eu.id, plano, periodo);
      let a: Assinatura;
      if (aberto) {
        a = aberto; // pedido sem Pix gerado (falha no meio do caminho): gera agora
      } else {
        const { data: novo, error } = await servico.from('assinatura').insert({
          piloto_id: eu.id, plano, periodo, meio: 'pix', ambiente: AMBIENTE, valor,
        }).select('*').single();
        if (error) throw new Error(/assinatura_um_pedido/.test(error.message) ? 'Você já tem um pedido em aberto.' : error.message);
        a = novo as Assinatura;
      }

      const expira = new Date(Date.now() + 24 * 3_600_000).toISOString().replace('Z', '-00:00');
      const pag = await mp<{
        id: number;
        point_of_interaction?: { transaction_data?: { qr_code?: string; qr_code_base64?: string; ticket_url?: string } };
      }>('POST', '/v1/payments', {
        transaction_amount: valor,
        description: `Racing Ignition - ${NOME_PLANO[plano]} (${periodo})`,
        payment_method_id: 'pix',
        payer: { email: eu.email },
        external_reference: a.id,
        notification_url: URL_WEBHOOK,
        date_of_expiration: expira,
      }, a.id);
      await servico.from('assinatura').update({ mp_id: String(pag.id) }).eq('id', a.id);
      await anotarPedido(a, String(pag.id));
      const t = pag.point_of_interaction?.transaction_data ?? {};
      return responder({ assinatura_id: a.id, qr_code: t.qr_code, qr_code_base64: t.qr_code_base64, ticket_url: t.ticket_url });
    }

    if (corpo.acao === 'confirmar') {
      const id = String(corpo.preapproval_id ?? '');
      if (!id) return responder({ erro: 'Assinatura não informada.' });
      let assinatura: Assinatura | null;
      try {
        assinatura = await sincronizarPreapproval(servico, id, eu.id);
      } catch (e) {
        await anotarAcao('voltou_do_mercado_pago', null, { preapproval_id: id, recusado: e instanceof Error ? e.message : String(e) });
        throw e;
      }
      await anotarAcao('voltou_do_mercado_pago', assinatura, { preapproval_id: id });
      if (!assinatura) return responder({ erro: 'Essa assinatura não é de um plano do Racing Ignition.' });
      return responder({ assinatura });
    }

    if (corpo.acao === 'atualizar') {
      const a = await minhaAssinatura(String(corpo.assinatura_id ?? ''), eu.id);
      if (!a.mp_id) return responder({ assinatura: a });
      const assinatura = a.meio === 'pix'
        ? await sincronizarPagamento(servico, a.mp_id)
        : await sincronizarPreapproval(servico, a.mp_id, eu.id);
      return responder({ assinatura: assinatura ?? a });
    }

    if (corpo.acao === 'cancelar_pedido') {
      const a = await minhaAssinatura(String(corpo.assinatura_id ?? ''), eu.id);
      if (a.status !== 'pendente') return responder({ erro: 'Esse pedido não está mais em aberto.' });
      // Pix pago no último instante: não cancela.
      if (a.meio === 'pix' && a.mp_id) {
        const atual = await sincronizarPagamento(servico, a.mp_id);
        if (atual && atual.status !== 'pendente') return responder({ erro: 'Esse Pix já foi pago ou expirou.' });
      }
      await cancelarPedido(a);
      await anotarAcao('cancelou_pedido', a);
      return responder({ ok: true });
    }

    if (corpo.acao === 'cancelar') {
      const a = await minhaAssinatura(String(corpo.assinatura_id ?? ''), eu.id);
      if (a.meio !== 'cartao' || !a.mp_id) return responder({ erro: 'Só a assinatura no cartão tem renovação para cancelar.' });
      await mp('PUT', `/preapproval/${a.mp_id}`, { status: 'cancelled' });
      await anotarAcao('cancelou_renovacao', a);
      return responder({ assinatura: await sincronizarPreapproval(servico, a.mp_id, eu.id) });
    }

    return responder({ erro: 'Ação desconhecida.' });
  } catch (e) {
    return responder({ erro: e instanceof Error ? e.message : String(e) });
  }
}));
