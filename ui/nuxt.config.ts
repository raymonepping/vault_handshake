// nuxt.config.ts: the Handshake console (D18). An SPA (ssr: false) served by
// its own Nitro server, which is also the backend-for-frontend: Keycloak's
// code exchange, every Vault call and the event stream happen server side;
// the browser holds an opaque session cookie and receives events. Nitro
// serves HTTPS itself (NITRO_SSL_CERT and NITRO_SSL_KEY, set by the image's
// entrypoint from the mounted certificate).
import tailwindcss from '@tailwindcss/vite';

export default defineNuxtConfig({
  compatibilityDate: '2026-12-01',
  ssr: false,
  devtools: { enabled: false },
  telemetry: false,
  css: ['~/assets/css/main.css', '~/assets/css/handshake.css', '~/assets/css/charts.css'],
  vite: { plugins: [tailwindcss()] },
  app: {
    head: {
      title: 'The Handshake',
      htmlAttrs: { lang: 'en' },
      meta: [
        { name: 'viewport', content: 'width=device-width, initial-scale=1' },
        { name: 'color-scheme', content: 'light' },
        { name: 'description', content: 'Ansible reaches out. Vault decides. Live from the audit log.' },
      ],
    },
  },
  nitro: {
    preset: 'node-server',
    routeRules: {
      '/**': {
        headers: {
          'Strict-Transport-Security': 'max-age=31536000',
          'X-Content-Type-Options': 'nosniff',
          'Referrer-Policy': 'no-referrer',
          'X-Frame-Options': 'DENY',
          'Permissions-Policy': 'camera=(), microphone=(), geolocation=()',
        },
      },
      '/api/**': { headers: { 'Cache-Control': 'no-store' } },
    },
  },
});
