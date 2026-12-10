// Edge Function excluir-contas: exclui de vez as contas cuja exclusão o próprio piloto pediu e que
// passaram do prazo para reativar (especificação, seção 28.1: 15 dias, `exclusao_conta_dias`).
// Mesma exclusão do administrador (seção 28; `_contas/excluirConta.ts`). Só o banco aciona
// (vigiar_exclusoes, pg_cron uma vez por dia), com o segredo interno.
//
// Secrets: SEGREDO_INTERNO.

import { createClient } from 'npm:@supabase/supabase-js@2';
import { excluirConta } from '../_contas/excluirConta.ts';

const servico = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);

function responder(corpo: unknown, status = 200): Response {
  return new Response(JSON.stringify(corpo), { status, headers: { 'Content-Type': 'application/json' } });
}

Deno.serve(async (req) => {
  const segredo = Deno.env.get('SEGREDO_INTERNO');
  if (!segredo || req.headers.get('x-segredo-interno') !== segredo) {
    return responder({ erro: 'Não autorizado.' }, 401);
  }

  const { data, error } = await servico.rpc('contas_para_excluir', { p_limite: 50 });
  if (error) return responder({ erro: error.message }, 500);

  let excluidas = 0;
  const falhas: { id: string; erro: string }[] = [];
  for (const id of (data ?? []) as string[]) {
    const erro = await excluirConta(servico, id);
    if (erro) falhas.push({ id, erro });
    else excluidas++;
  }
  return responder({ excluidas, falhas });
});
