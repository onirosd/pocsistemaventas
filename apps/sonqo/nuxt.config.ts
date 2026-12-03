import tailwindcss from '@tailwindcss/vite'

export default defineNuxtConfig({
  compatibilityDate: '2026-12-01',
  devtools: { enabled: false },
  modules: ['@pinia/nuxt'],
  css: ['~/assets/css/main.css'],
  vite: {
    plugins: [tailwindcss()],
    optimizeDeps: { include: ['@supabase/supabase-js'] },
  },
  app: {
    head: {
      htmlAttrs: { lang: 'es' },
      title: 'Restaurante Sonqo | Pollo a la Brasa Peruano en Madrid',
      meta: [
        { name: 'viewport', content: 'width=device-width, initial-scale=1' },
        { name: 'description', content: 'Restaurante de comida peruana en Madrid especialista en pollos a la brasa. Reserva tu mesa y elige dónde sentarte.' },
        { name: 'keywords', content: 'Pollo a la brasa, pollo a la brasa en Madrid, restaurante peruano, restaurante peruano en Madrid, comida peruana, comida peruana en Madrid' },
        { name: 'theme-color', content: '#0E0D0B' },
        { property: 'og:image', content: '/logo-sonqo.png' },
      ],
      link: [
        { rel: 'icon', type: 'image/png', href: '/favicon.png' },
        { rel: 'preconnect', href: 'https://fonts.googleapis.com' },
        { rel: 'preconnect', href: 'https://fonts.gstatic.com', crossorigin: '' },
        {
          rel: 'stylesheet',
          href: 'https://fonts.googleapis.com/css2?family=Oswald:wght@500;600;700&family=Montserrat:ital,wght@0,400;0,500;0,600;0,700;1,600&display=swap',
        },
      ],
    },
  },
  runtimeConfig: {
    public: {
      supabaseUrl: process.env.VITE_SUPABASE_URL ?? '',
      supabaseAnonKey: process.env.VITE_SUPABASE_PUBLISHABLE_KEY ?? '',
    },
  },
})
