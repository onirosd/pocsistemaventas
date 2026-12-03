<script setup lang="ts">
import { computed } from 'vue'
import { usePos } from '@/stores/pos'
import { dinero, hora } from '@/lib/formato'

defineEmits<{ 'ir-salon': [] }>()
const pos = usePos()

const ticketMedio = computed(() => (pos.ventasMonedaActual.length ? pos.vendidoHoy / pos.ventasMonedaActual.length : 0))
const porMetodo = computed(() => {
  const r = { tarjeta: 0, efectivo: 0, bizum: 0, sin_registro: 0 }
  pos.ventasMonedaActual.forEach((v) => (r[v.metodo] += v.total))
  return r
})
const ocupacion = computed(() => {
  const act = pos.mesasActivas.length || 1
  return Math.round((pos.mesasActivas.filter((m) => m.estado === 'ocupada' || m.estado === 'por_pagar').length / act) * 100)
})
const etiquetaMetodo = { tarjeta: 'Tarjeta', efectivo: 'Efectivo', bizum: 'Bizum', sin_registro: 'Sin registrar' } as const
const actividad: Record<string, string> = {
  abrir: 'Pedido abierto', ajustar: 'Cantidad modificada', anotar: 'Nota guardada', pedir: 'Cuenta solicitada',
  volver: 'Cuenta reabierta', cerrar: 'Venta registrada', liberar: 'Pedido vacío cancelado',
  apertura_forzada: 'Reserva cancelada por apertura forzada', reserva_ausente: 'Reserva marcada como ausente',
  mesa: 'Maestro de mesas actualizado', producto: 'Carta actualizada',
}
</script>

<template>
  <section class="mx-auto w-full max-w-[1200px] px-5 py-6 md:px-8">
    <div class="mb-6 grid grid-cols-2 gap-3 lg:grid-cols-4">
      <div class="rounded-3xl bg-brasa p-6 text-white"><p class="text-sm text-white/80">Vendido hoy</p><p class="mt-1 font-display text-4xl">{{ dinero(pos.vendidoHoy) }}</p><p class="mt-1 text-sm text-white/80">{{ pos.ventas.length }} ventas</p></div>
      <div class="rounded-3xl border border-linea bg-tarjeta p-6"><p class="text-sm text-texto-3">Ticket medio</p><p class="mt-1 font-display text-4xl text-oro">{{ dinero(ticketMedio) }}</p></div>
      <div class="rounded-3xl border border-linea bg-tarjeta p-6"><p class="text-sm text-texto-3">Ocupación ahora</p><p class="mt-1 font-display text-4xl">{{ ocupacion }} %</p><p class="mt-1 text-sm text-texto-3">{{ pos.libres }} mesas libres</p></div>
      <button type="button" class="cursor-pointer rounded-3xl border border-pagar-bd bg-pagar-bg p-6 text-left text-pagar-tx" @click="$emit('ir-salon')"><p class="text-sm">Cuentas por cerrar</p><p class="mt-1 font-display text-4xl">{{ pos.porCobrar }}</p><p class="mt-1 text-sm">Ir al salón →</p></button>
    </div>

    <div class="grid gap-6 lg:grid-cols-[1.4fr_1fr]">
      <div class="rounded-3xl border border-linea bg-tarjeta p-6">
        <h2 class="mb-4 font-display text-2xl uppercase">Historial de movimientos</h2>
        <ul class="divide-y divide-linea">
          <li v-for="v in pos.ventas" :key="v.id" class="flex items-center justify-between gap-4 py-3.5">
            <div>
              <p class="font-semibold">Venta cerrada · Mesa {{ v.mesa }}</p>
              <p class="text-sm text-texto-3">{{ hora(v.fecha) }} · {{ v.items }} productos · {{ etiquetaMetodo[v.metodo] }}</p>
            </div>
            <span class="font-display text-xl text-oro">{{ dinero(v.total, v.moneda) }}</span>
          </li>
        </ul>
        <p v-if="!pos.ventas.length" class="py-6 text-center text-texto-3">Aún no hay ventas hoy.</p>
      </div>

      <div class="flex flex-col gap-6">
        <div class="rounded-3xl border border-linea bg-tarjeta p-6">
          <h2 class="mb-4 font-display text-2xl uppercase">Reservas de hoy</h2>
          <ul class="flex flex-col gap-2">
            <li v-for="r in pos.reservasHoy" :key="r.id" class="flex items-center gap-4 rounded-2xl bg-reservada-bg px-4 py-3 text-reservada-tx">
              <span class="font-display text-2xl">{{ r.hora }}</span>
              <div class="min-w-0 flex-1"><p class="truncate font-semibold text-crema">{{ r.nombre }}</p><p class="text-sm">Mesa {{ r.mesa }} · {{ r.personas }} pers. · {{ r.origen === 'web' ? 'Web' : 'Teléfono' }}</p></div>
            </li>
          </ul>
          <p v-if="!pos.reservasHoy.length" class="text-texto-3">Sin reservas pendientes.</p>
        </div>

        <div class="rounded-3xl border border-linea bg-tarjeta p-6">
          <h2 class="mb-4 font-display text-2xl uppercase">Cobros por método</h2>
          <div v-for="(valor, m) in porMetodo" :key="m" class="mb-3">
            <div class="mb-1 flex justify-between text-sm"><span>{{ etiquetaMetodo[m] }}</span><span class="font-semibold">{{ dinero(valor) }}</span></div>
            <div class="h-2 overflow-hidden rounded-full bg-linea"><div class="h-full rounded-full bg-oro" :style="{ width: `${pos.vendidoHoy ? (valor / pos.vendidoHoy) * 100 : 0}%` }" /></div>
          </div>
        </div>
      </div>
    </div>
    <section class="mt-6 rounded-3xl border border-linea bg-tarjeta p-6">
      <h2 class="mb-4 font-display text-2xl uppercase">Movimientos recientes</h2>
      <ul class="divide-y divide-linea">
        <li v-for="m in pos.historial" :key="m.id" class="flex flex-wrap justify-between gap-2 py-3 text-sm">
          <span>{{ actividad[m.tipo] ?? m.tipo }}<template v-if="m.mesa"> · Mesa {{ m.mesa }}</template></span>
          <span class="text-texto-3">{{ hora(new Date(m.fecha)) }}</span>
        </li>
      </ul>
      <p v-if="!pos.historial.length" class="text-sm text-texto-3">Aún no hay movimientos.</p>
    </section>
  </section>
</template>
