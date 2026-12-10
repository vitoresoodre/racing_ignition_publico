// Notificações push (importado pelo service worker gerado pelo vite-plugin-pwa).

self.addEventListener('push', (evento) => {
  let dados = {};
  try {
    dados = evento.data ? evento.data.json() : {};
  } catch {
    dados = { texto: evento.data ? evento.data.text() : '' };
  }
  evento.waitUntil(self.registration.showNotification(dados.titulo || 'Racing Ignition', {
    body: dados.texto || '',
    icon: '/icons/icon-192.png',
    badge: '/icons/icon-192.png',
    tag: dados.tag,
    data: { url: dados.url || '/avisos' },
  }));
});

self.addEventListener('notificationclick', (evento) => {
  evento.notification.close();
  const url = new URL(evento.notification.data?.url || '/avisos', self.location.origin).href;
  evento.waitUntil((async () => {
    const janelas = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    const aberta = janelas.find((j) => j.url.startsWith(self.location.origin));
    if (aberta) {
      await aberta.focus();
      return aberta.navigate(url);
    }
    return self.clients.openWindow(url);
  })());
});
