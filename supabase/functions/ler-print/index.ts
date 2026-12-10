// Edge Function ler-print: lê o print do resultado com um modelo de visão do
// Cloudflare Workers AI e devolve as linhas para o site montar o rascunho
// (especificação, seção 20.2). Nada é publicado aqui: o host confere e publica.
//
// Quem chama precisa ser o host do lobby (ou comissário/administrador), com a
// leitura liberada e dentro dos limites; tudo isso é conferido no banco por
// reservar_leitura_print, com o login de quem chamou.
//
// Corpo: { lobby: uuid, tipo?: 'resultado' | 'classificacao' | 'corrida2' | 'corrida3' } ('corrida2'/'corrida3':
// as corridas a mais do lobby de F1, seção 62.10, lidas como o resultado; classificação: o print do grid de
// largada, seção 46.1a; lê só os prints daquele tipo, com outro prompt)
// Resposta: { ok: true, resposta: texto da IA, modelo } ou { erro: 'mensagem' } (sempre 200, exceto login ausente).
// Secrets: CLOUDFLARE_ACCOUNT_ID e CLOUDFLARE_API_TOKEN (token só com Workers AI).

import { createClient } from 'npm:@supabase/supabase-js@2';
import { encodeBase64 } from 'jsr:@std/encoding@1/base64';
import { extrairLinhas, PROMPT_CLASSIFICACAO, PROMPT_LEITURA, PROMPT_LEITURA_F1, type LinhaLida } from '../_shared/leitura.ts';
import { comCors } from '../_shared/cors.ts';

const URL_PROJETO = Deno.env.get('SUPABASE_URL')!;
const servico = createClient(URL_PROJETO, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);

// Principal e reserva (testados em 01/10; os dois na cota grátis).
const MODELOS = ['@cf/meta/llama-4-scout-17b-16e-instruct', '@cf/mistralai/mistral-small-3.1-24b-instruct'];
const TEMPO_LIMITE_MS = 60_000;
const ERRO_PADRAO = 'Não deu para ler o print. Preencha o resultado na mão.';
const ERRO_CLASSIFICACAO = 'Não deu para ler o print. Arraste o grid de largada na mão.';

const cors = {
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
};

function responder(corpo: unknown, status = 200): Response {
  return new Response(JSON.stringify(corpo), { status, headers: { ...cors, 'Content-Type': 'application/json' } });
}

/** Chama um modelo e devolve as linhas lidas (lança erro se a resposta não servir). */
async function lerComModelo(modelo: string, imagens: string[], prompt: string): Promise<{ linhas: LinhaLida[]; bruto: string }> {
  const conta = Deno.env.get('CLOUDFLARE_ACCOUNT_ID');
  const token = Deno.env.get('CLOUDFLARE_API_TOKEN');
  if (!conta || !token) throw new Error('Leitura sem configuração (CLOUDFLARE_ACCOUNT_ID/CLOUDFLARE_API_TOKEN).');

  const r = await fetch(`https://api.cloudflare.com/client/v4/accounts/${conta}/ai/v1/chat/completions`, {
    method: 'POST',
    signal: AbortSignal.timeout(TEMPO_LIMITE_MS),
    headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      model: modelo,
      max_tokens: 2000,
      temperature: 0,
      messages: [{
        role: 'user',
        content: [
          { type: 'text', text: prompt },
          ...imagens.map((url) => ({ type: 'image_url', image_url: { url } })),
        ],
      }],
    }),
  });
  const corpo = await r.json().catch(() => null);
  if (!r.ok) {
    const msg = corpo?.errors?.[0]?.message ?? `HTTP ${r.status}`;
    throw new Error(`${modelo}: ${msg}`);
  }
  const bruto = String(corpo?.choices?.[0]?.message?.content ?? '');
  return { linhas: extrairLinhas(bruto), bruto };
}

Deno.serve(comCors(async (req) => {
  if (req.method === 'OPTIONS') return new Response(null, { headers: cors });

  const token = (req.headers.get('Authorization') ?? '').replace(/^Bearer\s+/i, '');
  const { data: quem } = await servico.auth.getUser(token);
  if (!quem?.user) return responder({ erro: 'Faça login para continuar.' }, 401);

  const corpo = await req.json().catch(() => ({}));
  const lobby = String(corpo.lobby ?? '');
  const classificacao = corpo.tipo === 'classificacao';
  const tipo = classificacao || corpo.tipo === 'corrida2' || corpo.tipo === 'corrida3' ? String(corpo.tipo) : 'resultado';
  const erroPadrao = classificacao ? ERRO_CLASSIFICACAO : ERRO_PADRAO;

  // Permissão, liberação e limites: no banco, como o próprio usuário.
  const comoUsuario = createClient(URL_PROJETO, Deno.env.get('SUPABASE_ANON_KEY')!, {
    global: { headers: { Authorization: `Bearer ${token}` } },
  });
  const { data: reserva, error: erroReserva } = await comoUsuario.rpc('reservar_leitura_print', {
    p_lobby: lobby, p_tipo: tipo,
  });
  if (erroReserva) return responder({ erro: erroReserva.message });
  const leitura = reserva.leitura as string;
  const caminhos = reserva.prints as string[];
  // Lobby de F1 (seção 62): a tela de resultado é outra; a classificação é só da competitiva (GT7).
  const prompt = classificacao ? PROMPT_CLASSIFICACAO : reserva.jogo === 'f1' ? PROMPT_LEITURA_F1 : PROMPT_LEITURA;

  const concluir = (ok: boolean, modelo: string | null, erro: string | null, resposta: unknown) =>
    servico.rpc('concluir_leitura_print', {
      p_leitura: leitura, p_ok: ok, p_modelo: modelo, p_erro: erro, p_resposta: resposta ?? null,
    });

  // Prints do Storage (privado) como data URL.
  let imagens: string[];
  try {
    imagens = await Promise.all(caminhos.map(async (c) => {
      const { data, error } = await servico.storage.from('prints-resultado').download(c);
      if (error || !data) throw new Error(`print ${c}: ${error?.message ?? 'não encontrado'}`);
      return `data:image/jpeg;base64,${encodeBase64(new Uint8Array(await data.arrayBuffer()))}`;
    }));
  } catch (e) {
    await concluir(false, null, String((e as Error).message), null);
    return responder({ erro: erroPadrao });
  }

  const erros: string[] = [];
  for (const modelo of MODELOS) {
    try {
      const { linhas, bruto } = await lerComModelo(modelo, imagens, prompt);
      await concluir(true, modelo, erros.join(' | ') || null, { bruto, linhas });
      return responder({ ok: true, modelo, resposta: bruto, linhas: linhas.length });
    } catch (e) {
      erros.push(String((e as Error).message));
    }
  }
  await concluir(false, null, erros.join(' | '), null);
  return responder({ erro: erroPadrao });
}));
