/**
 * CORS das Edge Functions chamadas pelo site: só o domínio do site e o
 * `npm run dev` recebem a resposta no navegador. O banco (pg_net) não manda Origin e não é afetado.
 */
const ORIGENS = new Set(['https://racingignition.com.br', 'http://localhost:3000']);

/** Põe o Access-Control-Allow-Origin certo na resposta do `handler` (inclusive no OPTIONS). */
export function comCors(handler: (req: Request) => Response | Promise<Response>) {
  return async (req: Request): Promise<Response> => {
    const resposta = await handler(req);
    const cabecalhos = new Headers(resposta.headers);
    cabecalhos.delete('Access-Control-Allow-Origin');
    cabecalhos.append('Vary', 'Origin');
    const origem = req.headers.get('origin') ?? '';
    if (ORIGENS.has(origem)) cabecalhos.set('Access-Control-Allow-Origin', origem);
    return new Response(resposta.body, { status: resposta.status, statusText: resposta.statusText, headers: cabecalhos });
  };
}
