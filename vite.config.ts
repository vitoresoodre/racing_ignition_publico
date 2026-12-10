/// <reference types="vitest" />
import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';
import { VitePWA } from 'vite-plugin-pwa';
import { fileURLToPath } from 'node:url';
import { readFileSync } from 'node:fs';

/** Versão do site (package.json), mostrada nas Configurações. Histórico em docs/versoes.md. */
const versao = JSON.parse(readFileSync(new URL('./package.json', import.meta.url), 'utf-8')).version as string;

export default defineConfig({
  // 3000 = Site URL padrão do Supabase Auth (links de confirmação e de nova senha)
  server: { port: 3000 },
  define: { __VERSAO__: JSON.stringify(versao) },
  resolve: {
    alias: {
      // Código compartilhado com as Edge Functions (cálculo do PI, leitura do CSV)
      '@shared': fileURLToPath(new URL('./supabase/functions/_shared', import.meta.url)),
    },
  },
  plugins: [
    react(),
    VitePWA({
      // Versão nova fica esperando: a faixa "Nova versão disponível" (AvisoAtualizacao) aplica
      // ao tocar em Atualizar; senão, entra na próxima vez que o app abrir do zero.
      registerType: 'prompt',
      // Recebe e abre as notificações push (public/push-sw.js). O MediaPipe (tirar o fundo da foto,
      // seção 48.1a) fica fora do cache: só baixa quando o piloto pede.
      // Imagens guardadas no aparelho: mostra a guardada na hora e atualiza por trás.
      // Fotos do Supabase (avatares, banners, escudos) vêm de outro domínio sem CORS (resposta
      // opaca, status 0, que o Chrome conta como vários MB na cota): por isso o teto menor.
      // Os prints e vídeos privados (links assinados, /object/sign/) ficam de fora.
      workbox: {
        importScripts: ['push-sw.js'],
        // As regras de ultrapassagem (/regras/, seção 26.15) são uma página à parte, fora do app.
        navigateFallbackDenylist: [/^\/regras(\/|$)/],
        // O capacete 3D da apresentação (Three.js, seção 64) também fica fora: só quem abre a página baixa.
        globIgnores: ['**/vision_bundle-*.js', '**/capacete3d-*.js', '**/cortarVideo-*.js'],
        runtimeCaching: [
          {
            urlPattern: ({ sameOrigin, url }) => sameOrigin && url.pathname.startsWith('/pistas/'),
            handler: 'StaleWhileRevalidate',
            options: { cacheName: 'pistas', expiration: { maxEntries: 80 } },
          },
          {
            urlPattern: ({ url }) => url.pathname.startsWith('/storage/v1/object/public/'),
            handler: 'StaleWhileRevalidate',
            options: {
              cacheName: 'imagens-supabase',
              cacheableResponse: { statuses: [0, 200] },
              expiration: { maxEntries: 60, maxAgeSeconds: 30 * 24 * 3600, purgeOnQuotaError: true },
            },
          },
        ],
      },
      includeAssets: ['icons/icone.svg', 'icons/apple-touch-icon.png'],
      manifest: {
        name: 'Racing Ignition',
        short_name: 'Ignition',
        description: 'Lobbies de Gran Turismo 7 e rating de pilotos (PI).',
        lang: 'pt-BR',
        start_url: '/',
        display: 'standalone',
        orientation: 'portrait',
        theme_color: '#17110C',
        background_color: '#17110C',
        icons: [
          { src: '/icons/icon-192.png', sizes: '192x192', type: 'image/png' },
          { src: '/icons/icon-512.png', sizes: '512x512', type: 'image/png' },
          { src: '/icons/icon-maskable-512.png', sizes: '512x512', type: 'image/png', purpose: 'maskable' },
        ],
      },
    }),
  ],
  test: {
    include: ['tests/**/*.test.ts'],
  },
});
