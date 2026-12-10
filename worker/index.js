// Worker do site: serve os arquivos de dist/ e leva o endereço antigo
// (racing-ignition.racing-ignition.workers.dev) para o domínio próprio.
const DOMINIO = 'racingignition.com.br';
// Só o endereço antigo é levado ao domínio; as prévias de versão (<id>-racing-ignition...workers.dev) abrem normalmente.
const ENDERECO_ANTIGO = 'racing-ignition.racing-ignition.workers.dev';

// No endereço antigo, o app instalado tem um service worker que responde pelo
// cache sem passar pela rede (e o navegador não aceita redirecionar o sw.js).
// Este sw.js substitui o antigo, se desfaz e recarrega as abas, que então
// caem no redirecionamento abaixo.
const SW_DESFAZ = `
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', (e) => e.waitUntil((async () => {
  await self.registration.unregister();
  for (const c of await self.clients.matchAll({ type: 'window' })) c.navigate(c.url);
})()));
`;

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (url.hostname === ENDERECO_ANTIGO) {
      if (url.pathname === '/sw.js') {
        return new Response(SW_DESFAZ, {
          headers: { 'content-type': 'text/javascript; charset=utf-8', 'cache-control': 'no-store' },
        });
      }
      url.hostname = DOMINIO;
      return Response.redirect(url.toString(), 301);
    }
    return comSeguranca(comCache(url, await env.ASSETS.fetch(request)));
  },
};

// O Cloudflare entrega tudo com "max-age=0, must-revalidate": o celular pergunta ao servidor
// por cada foto a cada visita. Arquivos com hash (assets/) nunca mudam; fotos das pistas e
// ícones guardam 30 dias (trocar a foto com o mesmo nome demora a aparecer para quem já a tem).
// Só vale para a resposta certa: caminho que não existe volta o index.html com 200.
const ANO = 'public, max-age=31536000, immutable';
const MES = 'public, max-age=2592000, stale-while-revalidate=604800';

function comCache(url, resposta) {
  if (resposta.status !== 200) return resposta;
  const tipo = resposta.headers.get('content-type') || '';
  let cache = null;
  if (url.pathname.startsWith('/assets/') && !tipo.startsWith('text/html')) cache = ANO;
  else if (/^\/(pistas|icons|apoie)\//.test(url.pathname) && tipo.startsWith('image/')) cache = MES;
  if (!cache) return resposta;
  const nova = new Response(resposta.body, resposta);
  nova.headers.set('cache-control', cache);
  return nova;
}

// Cabeçalhos de segurança: só HTTPS, o site não abre dentro de outro site
// (contra clique enganado), o navegador não adivinha o tipo do arquivo e não manda o endereço
// completo para outros sites. Sem câmera, microfone e localização.
const SEGURANCA = {
  'strict-transport-security': 'max-age=31536000',
  'content-security-policy': "frame-ancestors 'none'; object-src 'none'; base-uri 'self'",
  'x-frame-options': 'DENY',
  'x-content-type-options': 'nosniff',
  'referrer-policy': 'strict-origin-when-cross-origin',
  'permissions-policy': 'camera=(), microphone=(), geolocation=()',
};

function comSeguranca(resposta) {
  const nova = new Response(resposta.body, resposta);
  for (const [nome, valor] of Object.entries(SEGURANCA)) nova.headers.set(nome, valor);
  return nova;
}
