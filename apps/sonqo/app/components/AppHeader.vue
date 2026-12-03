<script setup lang="ts">
const mesas = useMesasStore()
const menuAbierto = ref(false)
const links = [
  { to: '/#carta', label: 'Carta' },
  { to: '/#menus', label: 'Menús' },
  { to: '/#esencia', label: 'Nosotros' },
  { to: '/#encuentranos', label: 'Horario y ubicación' },
]
const route = useRoute()
watch(() => route.fullPath, () => (menuAbierto.value = false))
</script>

<template>
  <header class="sticky top-0 z-20 border-b border-linea bg-noche/90 backdrop-blur-md">
    <div class="mx-auto flex max-w-[1240px] items-center justify-between gap-6 px-6 py-3 md:px-8">
      <NuxtLink to="/" class="flex items-center gap-3 no-underline" aria-label="Sonqo, inicio">
        <img src="/logo-sonqo-fondo-oscuro.png" alt="Sonqo Grilled Chickens" class="h-14 w-auto">
      </NuxtLink>

      <nav class="hidden gap-7 text-[15px] font-medium lg:flex" aria-label="Principal">
        <NuxtLink v-for="l in links" :key="l.to" :to="l.to" class="text-nav no-underline transition-colors hover:text-brasa-claro">
          {{ l.label }}
        </NuxtLink>
      </nav>

      <div class="flex items-center gap-4">
        <span v-if="mesas.conectado" class="hidden items-center gap-2 text-[13px] text-vivo-texto sm:flex">
          <span class="size-2 animate-parpadeo rounded-full bg-vivo" />
          {{ mesas.libres }} {{ mesas.libres === 1 ? 'mesa libre' : 'mesas libres' }} {{ mesas.fechaConsultada ? 'en este horario' : 'ahora' }}
        </span>
        <NuxtLink
          to="/reservas"
          class="flex animate-pulso items-center gap-2.5 rounded-full bg-brasa px-6 py-3.5 text-[15px] font-bold text-white no-underline transition hover:-translate-y-0.5 hover:bg-brasa-oscuro hover:shadow-[0_12px_32px_rgba(212,42,36,.45)]"
        >
          <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" aria-hidden="true">
            <rect x="3" y="5" width="18" height="16" rx="2" /><path d="M3 10h18M8 3v4M16 3v4" />
          </svg>
          Reservar mesa
        </NuxtLink>
        <button
          type="button" class="flex size-11 items-center justify-center rounded-full border border-linea-2 lg:hidden"
          :aria-expanded="menuAbierto" aria-label="Abrir menú" @click="menuAbierto = !menuAbierto"
        >
          <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><path d="M4 7h16M4 12h16M4 17h16" /></svg>
        </button>
      </div>
    </div>
    <nav v-if="menuAbierto" class="flex flex-col border-t border-linea px-6 py-3 lg:hidden" aria-label="Principal móvil">
      <NuxtLink v-for="l in links" :key="l.to" :to="l.to" class="py-3 text-nav no-underline">{{ l.label }}</NuxtLink>
    </nav>
  </header>
</template>
