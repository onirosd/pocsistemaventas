<script setup lang="ts">
import { computed, onBeforeUnmount, onMounted, ref } from 'vue'
import { usePos } from '@/stores/pos'
import { fechaLarga } from '@/lib/formato'
import Icono from '@/components/Icono.vue'
import Avisos from '@/components/Avisos.vue'
import LoginView from '@/views/LoginView.vue'
import SalonView from '@/views/SalonView.vue'
import ResumenView from '@/views/ResumenView.vue'
import MesasView from '@/views/MesasView.vue'
import ProductosView from '@/views/ProductosView.vue'

type Vista = 'salon' | 'resumen' | 'mesas' | 'productos'
const pos = usePos()
const vista = ref<Vista>('salon')

const nav: { id: Vista; label: string; icono: 'salon' | 'resumen' | 'mesas' | 'productos' }[] = [
  { id: 'salon', label: 'Salón', icono: 'salon' },
  { id: 'resumen', label: 'Resumen', icono: 'resumen' },
  { id: 'mesas', label: 'Mesas', icono: 'mesas' },
  { id: 'productos', label: 'Productos', icono: 'productos' },
]
const titulo = computed(() => ({ salon: 'Salón', resumen: 'Resumen del día', mesas: 'Maestro de mesas', productos: 'Carta de productos' })[vista.value])
const hoy = computed(() => fechaLarga(new Date(pos.ahora)))
onMounted(() => { void pos.restaurar() })
onBeforeUnmount(pos.desconectar)
</script>

<template>
  <LoginView v-if="!pos.sesion" />

  <div v-else class="flex min-h-dvh">
    <!-- Barra lateral (escritorio / tablet horizontal) -->
    <aside class="sticky top-0 hidden h-dvh w-[232px] shrink-0 flex-col border-r border-linea bg-noche-2 px-4 py-6 lg:flex">
      <img src="/logo-sonqo-fondo-oscuro.png" alt="Sonqo" class="mx-auto mb-8 h-20 w-auto">
      <nav class="flex flex-col gap-1" aria-label="Secciones">
        <button
          v-for="n in nav" :key="n.id" type="button"
          class="flex min-h-12 cursor-pointer items-center gap-3 rounded-xl px-4 text-[15px] font-semibold transition-colors"
          :class="vista === n.id ? 'bg-brasa text-white' : 'text-nav hover:bg-tarjeta hover:text-crema'"
          :aria-current="vista === n.id ? 'page' : undefined"
          @click="vista = n.id"
        >
          <Icono :nombre="n.icono" />{{ n.label }}
          <span v-if="n.id === 'salon' && pos.porCobrar" class="ml-auto rounded-full bg-pagar-bd px-2 text-xs font-bold text-tinta">{{ pos.porCobrar }}</span>
        </button>
      </nav>
      <div class="mt-auto rounded-2xl border border-linea bg-tarjeta p-4">
        <p class="text-sm font-semibold capitalize">{{ pos.sesion.nombre }}</p>
        <p class="text-xs text-texto-3">{{ pos.sesion.rol }}</p>
        <button type="button" class="mt-3 flex cursor-pointer items-center gap-2 text-sm text-texto-2 hover:text-brasa-claro" @click="pos.logout()">
          <Icono nombre="salir" :size="16" /> Cerrar sesión
        </button>
      </div>
    </aside>

    <div class="flex min-w-0 flex-1 flex-col pb-20 lg:pb-0">
      <!-- Barra superior -->
      <header class="sticky top-0 z-20 flex flex-wrap items-center justify-between gap-3 border-b border-linea bg-noche/90 px-5 py-4 backdrop-blur-md md:px-8">
        <div class="flex items-center gap-3">
          <img src="/logo-sonqo-fondo-oscuro.png" alt="" class="h-10 w-auto lg:hidden">
          <div>
            <h1 class="font-display text-2xl leading-none font-bold uppercase md:text-3xl">{{ titulo }}</h1>
            <p class="mt-1 text-xs text-texto-3 first-letter:uppercase">{{ hoy }}</p>
          </div>
        </div>
        <div class="flex items-center gap-2 text-[13px]">
          <span class="flex items-center gap-2 rounded-full border border-linea px-3 py-1.5" :class="pos.conectado ? 'text-vivo-texto' : 'text-ocupada-tx'">
            <span class="size-2 rounded-full" :class="pos.conectado ? 'animate-parpadeo bg-vivo' : 'bg-ocupada-bd'" />
            {{ pos.conectado ? 'En vivo con la web' : 'Sin conexión' }}
          </span>
          <button type="button" class="flex size-10 cursor-pointer items-center justify-center rounded-full border border-linea text-texto-2 lg:hidden" aria-label="Cerrar sesión" @click="pos.logout()">
            <Icono nombre="salir" :size="18" />
          </button>
        </div>
      </header>

      <SalonView v-if="vista === 'salon'" />
      <ResumenView v-else-if="vista === 'resumen'" @ir-salon="vista = 'salon'" />
      <MesasView v-else-if="vista === 'mesas'" />
      <ProductosView v-else />
    </div>

    <!-- Navegación inferior (móvil / tablet vertical) -->
    <nav class="fixed inset-x-0 bottom-0 z-30 grid grid-cols-4 border-t border-linea bg-noche-2/95 pb-[env(safe-area-inset-bottom)] backdrop-blur-md lg:hidden" aria-label="Secciones">
      <button
        v-for="n in nav" :key="n.id" type="button"
        class="relative flex min-h-16 cursor-pointer flex-col items-center justify-center gap-1 text-[11px] font-semibold"
        :class="vista === n.id ? 'text-brasa-claro' : 'text-texto-3'"
        :aria-current="vista === n.id ? 'page' : undefined"
        @click="vista = n.id"
      >
        <Icono :nombre="n.icono" :size="22" />{{ n.label }}
        <span v-if="n.id === 'salon' && pos.porCobrar" class="absolute top-2 left-1/2 ml-2 rounded-full bg-pagar-bd px-1.5 text-[10px] font-bold text-tinta">{{ pos.porCobrar }}</span>
      </button>
    </nav>

    <Avisos />
  </div>
</template>
