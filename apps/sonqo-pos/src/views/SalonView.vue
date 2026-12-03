<script setup lang="ts">
import { computed, onBeforeUnmount, ref, watch } from 'vue'
import { usePos, type EstadoMesa } from '@/stores/pos'
import { ESTADOS, ORDEN_ESTADOS } from '@/lib/estados'
import { dinero } from '@/lib/formato'
import MesaTile from '@/components/MesaTile.vue'
import DetalleMesa from '@/components/DetalleMesa.vue'
import SelectorProductos from '@/components/SelectorProductos.vue'
import Icono from '@/components/Icono.vue'

const pos = usePos()
const filtroEstado = ref<EstadoMesa | null>(null)
const zona = ref<string>('Todas')
const modoCarta = ref(false)

// Un solo panel montado según el ancho: lateral (≥1024px) u hoja inferior (móvil/tablet vertical)
const mq = window.matchMedia('(min-width: 1024px)')
const esEscritorio = ref(mq.matches)
const alCambiar = (e: MediaQueryListEvent) => (esEscritorio.value = e.matches)
mq.addEventListener('change', alCambiar)
onBeforeUnmount(() => mq.removeEventListener('change', alCambiar))

const zonas = computed(() => ['Todas', ...new Set(pos.mesasActivas.map((m) => m.zona))])
const visibles = computed(() =>
  pos.mesasActivas.filter((m) => (zona.value === 'Todas' || m.zona === zona.value) && (!filtroEstado.value || m.estado === filtroEstado.value)),
)
const conteo = (e: EstadoMesa) => pos.mesasActivas.filter((m) => m.estado === e).length
const mesaSel = computed(() => (pos.seleccion ? pos.mesa(pos.seleccion) : undefined))

// La carta solo tiene sentido con una mesa abierta
watch(() => mesaSel.value?.estado, (e) => { if (e !== 'ocupada') modoCarta.value = false })

function elegir(n: number) {
  pos.seleccion = pos.seleccion === n ? null : n
  modoCarta.value = false
}
function cerrarDetalle() {
  pos.seleccion = null
  modoCarta.value = false
}
</script>

<template>
  <div class="flex min-h-0 flex-1">
    <!-- Columna principal: plano o carta -->
    <section class="min-w-0 flex-1 px-5 py-6 md:px-8">
      <template v-if="!modoCarta || !esEscritorio">
        <!-- Indicadores rápidos -->
        <div class="mb-6 grid grid-cols-2 gap-3 md:grid-cols-4">
          <div class="rounded-2xl border border-linea bg-tarjeta p-4"><p class="text-xs text-texto-3">Mesas libres</p><p class="font-display text-3xl font-semibold text-libre-tx">{{ pos.libres }}</p></div>
          <div class="rounded-2xl border border-linea bg-tarjeta p-4"><p class="text-xs text-texto-3">Pedidos en curso</p><p class="font-display text-3xl font-semibold text-ocupada-tx">{{ pos.enCurso }}</p></div>
          <div class="rounded-2xl border border-linea bg-tarjeta p-4"><p class="text-xs text-texto-3">Por cobrar</p><p class="font-display text-3xl font-semibold text-pagar-tx">{{ pos.porCobrar }}</p></div>
          <div class="rounded-2xl border border-linea bg-tarjeta p-4"><p class="text-xs text-texto-3">Vendido hoy</p><p class="font-display text-3xl font-semibold text-oro">{{ dinero(pos.vendidoHoy) }}</p></div>
        </div>

        <!-- Filtros -->
        <div class="mb-5 flex flex-wrap items-center justify-between gap-3">
          <div class="flex gap-1 rounded-full border border-linea bg-tarjeta p-1" role="group" aria-label="Zona">
            <button
              v-for="z in zonas" :key="z" type="button"
              class="min-h-10 cursor-pointer rounded-full px-4 text-sm font-semibold transition-colors"
              :class="zona === z ? 'bg-crema text-tinta' : 'text-texto-2 hover:text-crema'"
              :aria-pressed="zona === z" @click="zona = z"
            >{{ z }}</button>
          </div>
          <div class="flex flex-wrap gap-2" role="group" aria-label="Filtrar por estado">
            <button
              v-for="e in ORDEN_ESTADOS" :key="e" type="button"
              class="flex min-h-10 cursor-pointer items-center gap-2 rounded-full border px-3 text-[13px] transition-colors"
              :class="filtroEstado === e ? 'border-crema text-crema' : 'border-linea text-texto-2 hover:border-linea-2'"
              :aria-pressed="filtroEstado === e" @click="filtroEstado = filtroEstado === e ? null : e"
            >
              <span class="size-2.5 rounded-full" :class="ESTADOS[e].punto" />{{ ESTADOS[e].label }} <b class="text-crema">{{ conteo(e) }}</b>
            </button>
          </div>
        </div>

        <!-- Plano -->
        <div class="grid grid-cols-[repeat(auto-fill,minmax(150px,1fr))] gap-4">
          <MesaTile v-for="m in visibles" :key="m.numero" :mesa="m" :seleccionada="pos.seleccion === m.numero" @elegir="elegir(m.numero)" />
        </div>
        <p v-if="!visibles.length" class="mt-10 text-center text-texto-3">No hay mesas con ese filtro.</p>
      </template>

      <!-- Carta para agregar productos (escritorio) -->
      <template v-else-if="mesaSel && esEscritorio">
        <button type="button" class="mb-4 flex cursor-pointer items-center gap-2 text-sm text-texto-2 hover:text-crema" @click="modoCarta = false">
          <Icono nombre="atras" :size="16" /> Volver al plano
        </button>
        <SelectorProductos :mesa="mesaSel.numero" />
      </template>
    </section>

    <!-- Panel de detalle (escritorio) -->
    <aside v-if="esEscritorio" class="sticky top-[81px] h-[calc(100dvh-81px)] w-[420px] shrink-0 border-l border-linea bg-noche-2">
      <DetalleMesa v-if="mesaSel" :mesa="mesaSel" :modo-carta="modoCarta" @cerrar="cerrarDetalle" @carta="modoCarta = !modoCarta" />
      <div v-else class="flex h-full flex-col items-center justify-center gap-3 px-10 text-center text-texto-3">
        <span class="flex size-16 items-center justify-center rounded-2xl bg-tarjeta text-texto-2"><Icono nombre="salon" :size="28" /></span>
        <p class="font-display text-xl text-crema uppercase">Detalle de mesa</p>
        <p class="text-sm">Toca una mesa del plano para abrirla, tomar el pedido o cobrar.</p>
      </div>
    </aside>

    <!-- Hoja inferior (móvil / tablet vertical) -->
    <div v-if="mesaSel && !esEscritorio" class="fixed inset-0 z-40 flex flex-col bg-black/60" @click.self="cerrarDetalle">
      <div class="mt-auto flex max-h-[92dvh] animate-subir flex-col overflow-hidden rounded-t-[28px] border-t border-linea bg-noche-2">
        <div v-if="modoCarta" class="scroll-fino flex-1 overflow-y-auto px-5 pt-5 pb-28">
          <button type="button" class="mb-4 flex cursor-pointer items-center gap-2 text-sm text-texto-2" @click="modoCarta = false">
            <Icono nombre="atras" :size="16" /> Volver al pedido
          </button>
          <SelectorProductos :mesa="mesaSel.numero" />
          <button type="button" class="fixed inset-x-5 bottom-5 flex min-h-14 cursor-pointer items-center justify-between rounded-full bg-brasa px-6 font-bold text-white shadow-2xl" @click="modoCarta = false">
            <span>Ver pedido ({{ pos.unidadesMesa(mesaSel.numero) }})</span><span>{{ dinero(pos.totalMesa(mesaSel.numero)) }}</span>
          </button>
        </div>
        <DetalleMesa v-else :mesa="mesaSel" :modo-carta="false" @cerrar="cerrarDetalle" @carta="modoCarta = true" />
      </div>
    </div>
  </div>
</template>
