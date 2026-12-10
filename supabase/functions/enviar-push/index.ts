// Edge Function enviar-push: manda por push os avisos pendentes da tabela
// `notificacao` para os aparelhos cadastrados em `assinatura_push`.
// Só o banco aciona (gatilho da notificacao e vigia), com o segredo interno.
//
// Secrets: VAPID_PUBLIC_KEY, VAPID_PRIVATE_KEY, VAPID_SUBJECT e SEGREDO_INTERNO.

import { createClient } from 'npm:@supabase/supabase-js@2';
import webpush from 'npm:web-push@3.6.7';

interface Aviso {
  id: number;
  usuario_id: string;
  tipo: string;
  lobby_id: string | null;
  paddock_id: string | null;
  texto: string;
  /** Link próprio do aviso (novidade); sem ele, vale o destino pelo tipo. */
  url?: string | null;
}

interface Assinatura {
  id: string;
  usuario_id: string;
  endpoint: string;
  p256dh: string;
  auth: string;
}

const supabase = createClient(
  Deno.env.get('SUPABASE_URL')!,
  Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,
);

function responder(corpo: unknown, status = 200): Response {
  return new Response(JSON.stringify(corpo), { status, headers: { 'Content-Type': 'application/json' } });
}

Deno.serve(async (req) => {
  const segredo = Deno.env.get('SEGREDO_INTERNO');
  if (!segredo || req.headers.get('x-segredo-interno') !== segredo) {
    return responder({ erro: 'Não autorizado.' }, 401);
  }

  const publica = Deno.env.get('VAPID_PUBLIC_KEY');
  const privada = Deno.env.get('VAPID_PRIVATE_KEY');
  if (!publica || !privada) return responder({ erro: 'Chaves VAPID não configuradas.' }, 500);
  webpush.setVapidDetails(Deno.env.get('VAPID_SUBJECT') ?? 'https://racing-ignition.racing-ignition.workers.dev', publica, privada);

  const { data: avisos, error } = await supabase.rpc('push_reservar');
  if (error) return responder({ erro: error.message }, 500);
  if (!avisos?.length) return responder({ enviados: 0 });

  const usuarios = [...new Set((avisos as Aviso[]).map((a) => a.usuario_id))];
  const { data: assinaturas, error: erroAssinaturas } = await supabase
    .from('assinatura_push').select('*').in('usuario_id', usuarios);
  if (erroAssinaturas) return responder({ erro: erroAssinaturas.message }, 500);

  let enviados = 0;
  const expiradas: string[] = [];
  await Promise.all((avisos as Aviso[]).flatMap((aviso) =>
    (assinaturas as Assinatura[]).filter((s) => s.usuario_id === aviso.usuario_id).map(async (s) => {
      const conteudo = JSON.stringify({
        titulo: 'Racing Ignition',
        texto: aviso.texto,
        // Contestação nova vai para o painel do comissário (seção 20.4).
        url: aviso.url ? aviso.url : aviso.tipo === 'contestacao_nova' ? '/comissario' : aviso.tipo === 'plano' ? '/planos'
          : aviso.lobby_id ? `/lobby/${aviso.lobby_id}` : aviso.paddock_id ? `/paddock/${aviso.paddock_id}` : '/avisos',
        tag: `aviso-${aviso.id}`,
      });
      try {
        await webpush.sendNotification({ endpoint: s.endpoint, keys: { p256dh: s.p256dh, auth: s.auth } }, conteudo, { TTL: 1800 });
        enviados++;
      } catch (e) {
        // 404/410: o aparelho cancelou a assinatura; as demais falhas só são registradas.
        const status = (e as { statusCode?: number }).statusCode;
        if (status === 404 || status === 410) expiradas.push(s.id);
        else console.error('Falha no push', status, (e as Error).message);
      }
    })));

  if (expiradas.length) await supabase.from('assinatura_push').delete().in('id', expiradas);
  return responder({ avisos: avisos.length, enviados, removidas: expiradas.length });
});
