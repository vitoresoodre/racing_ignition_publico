// Edge Function limpar-prints: apaga do Storage os prints do resultado vencidos
// (especificação, seção 20.1: 30 dias após a publicação, sem contestação aberta)
// e marca como apagados. O resultado fica. Também apaga os vídeos e prints dos incidentes
// (seção 26: 30 dias após a decisão, espaço "incidentes"); o incidente fica. Só o banco aciona (vigiar_prints,
// pg_cron uma vez por dia), com o segredo interno: o banco não apaga arquivo direto.
//
// Secrets: SEGREDO_INTERNO.

import { createClient } from 'npm:@supabase/supabase-js@2';

const servico = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
const MAX_RODADAS = 20; // até 2.000 prints por chamada

function responder(corpo: unknown, status = 200): Response {
  return new Response(JSON.stringify(corpo), { status, headers: { 'Content-Type': 'application/json' } });
}

Deno.serve(async (req) => {
  const segredo = Deno.env.get('SEGREDO_INTERNO');
  if (!segredo || req.headers.get('x-segredo-interno') !== segredo) {
    return responder({ erro: 'Não autorizado.' }, 401);
  }

  let apagados = 0;
  for (let rodada = 0; rodada < MAX_RODADAS; rodada++) {
    const { data: vencidos, error } = await servico.rpc('prints_vencidos', { p_limite: 100 });
    if (error) return responder({ erro: error.message }, 500);
    if (!vencidos?.length) break;

    const lista = vencidos as { id: string; caminho: string }[];
    const { error: erroStorage } = await servico.storage.from('prints-resultado').remove(lista.map((p) => p.caminho));
    if (erroStorage) return responder({ erro: erroStorage.message, apagados }, 500);

    const { error: erroMarcar } = await servico.rpc('prints_marcar_apagados', { p_ids: lista.map((p) => p.id) });
    if (erroMarcar) return responder({ erro: erroMarcar.message, apagados }, 500);
    apagados += lista.length;
  }

  let incidentes = 0;
  for (let rodada = 0; rodada < MAX_RODADAS; rodada++) {
    const { data: vencidos, error } = await servico.rpc('incidentes_vencidos', { p_limite: 100 });
    if (error) return responder({ erro: error.message, apagados }, 500);
    if (!vencidos?.length) break;

    const lista = vencidos as { id: string; caminho: string }[];
    const { error: erroStorage } = await servico.storage.from('incidentes').remove(lista.map((p) => p.caminho));
    if (erroStorage) return responder({ erro: erroStorage.message, apagados, incidentes }, 500);

    const { error: erroMarcar } = await servico.rpc('incidentes_marcar_apagados', { p_ids: lista.map((p) => p.id) });
    if (erroMarcar) return responder({ erro: erroMarcar.message, apagados, incidentes }, 500);
    incidentes += lista.length;
  }
  return responder({ ok: true, apagados, incidentes });
});
