// Edge Function mp-webhook: o Mercado Pago avisa quando uma assinatura ou um pagamento muda
// (seção 33). Publicada sem exigir login (supabase/config.toml), porque quem chama é o
// Mercado Pago. O aviso só diz "o item X mudou": a função busca o estado na API com o token
// e grava o que veio de lá, então um aviso falso não muda nada.
//
// Endereço para cadastrar no painel do Mercado Pago (Webhooks), com os eventos
// "Planos e assinaturas" e "Pagamentos":
//   https://<projeto>.supabase.co/functions/v1/mp-webhook
// Com o segredo MP_WEBHOOK_SECRET (a "assinatura secreta" do painel), a função também confere
// o cabeçalho x-signature e recusa avisos sem assinatura válida; sem o segredo, recusa todos.

import { createClient } from 'npm:@supabase/supabase-js@2';
import { registrar, sincronizarCobranca, sincronizarPagamento, sincronizarPreapproval } from '../_mercadopago/mercadopago.ts';

const servico = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);

async function hmacHex(segredo: string, texto: string): Promise<string> {
  const chave = await crypto.subtle.importKey('raw', new TextEncoder().encode(segredo),
    { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  const assinatura = await crypto.subtle.sign('HMAC', chave, new TextEncoder().encode(texto));
  return [...new Uint8Array(assinatura)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

/** Confere o x-signature (ts=…,v1=…) do Mercado Pago. */
async function assinaturaValida(req: Request, dataId: string): Promise<boolean> {
  const segredo = Deno.env.get('MP_WEBHOOK_SECRET');
  if (!segredo) return false; // sem o segredo, recusa tudo: melhor perder o aviso que aceitar um falso
  const partes = Object.fromEntries((req.headers.get('x-signature') ?? '').split(',')
    .map((p) => p.trim().split('=') as [string, string]));
  if (!partes.ts || !partes.v1) return false;
  const id = /^[a-z0-9]+$/i.test(dataId) ? dataId.toLowerCase() : dataId;
  let manifesto = `id:${id};`;
  const requisicao = req.headers.get('x-request-id');
  if (requisicao) manifesto += `request-id:${requisicao};`;
  manifesto += `ts:${partes.ts};`;
  return (await hmacHex(segredo, manifesto)) === partes.v1;
}

Deno.serve(async (req) => {
  const url = new URL(req.url);
  const corpo = req.method === 'POST' ? await req.json().catch(() => ({})) : {};
  const tipo = String(corpo.type ?? corpo.topic ?? url.searchParams.get('type') ?? url.searchParams.get('topic') ?? '');
  const id = String(corpo.data?.id ?? url.searchParams.get('data.id') ?? url.searchParams.get('id') ?? '');

  if (!tipo || !id) return new Response('ok');
  const valida = await assinaturaValida(req, url.searchParams.get('data.id') ?? id);
  // Todo aviso fica no registro (seção 33.7), inclusive os recusados: prova de que chegou.
  await registrar(servico, {
    evento: 'aviso_mp', origem: 'webhook', mpTipo: tipo, mpId: id, status: valida ? 'aceito' : 'assinatura_invalida',
    dados: {
      acao: corpo.action ?? null, aviso_id: corpo.id ?? null, ao_vivo: corpo.live_mode ?? null,
      request_id: req.headers.get('x-request-id'), criado_mp: corpo.date_created ?? null,
    },
  });
  if (!valida) return new Response('assinatura inválida', { status: 401 });

  try {
    if (tipo === 'subscription_preapproval' || tipo === 'preapproval') await sincronizarPreapproval(servico, id, undefined, 'webhook');
    else if (tipo === 'subscription_authorized_payment' || tipo === 'authorized_payment') await sincronizarCobranca(servico, id, 'webhook');
    else if (tipo === 'payment') await sincronizarPagamento(servico, id, 'webhook');
  } catch (e) {
    // Item que não existe (ex.: o aviso de teste do painel): nada a fazer.
    if (/\(404\)/.test(String(e))) return new Response('ok');
    // 500: o Mercado Pago tenta de novo mais tarde.
    console.error(tipo, id, e);
    return new Response('erro', { status: 500 });
  }
  return new Response('ok');
});
