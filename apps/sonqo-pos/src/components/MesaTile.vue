<script setup lang="ts">
import { computed } from 'vue'
import { usePos, type Mesa } from '@/stores/pos'
import { ESTADOS } from '@/lib/estados'
import { dinero, transcurrido } from '@/lib/formato'
import Icono from './Icono.vue'

const props = defineProps<{ mesa: Mesa; seleccionada: boolean }>()
defineEmits<{ elegir: [] }>()
const pos = usePos()
const e = computed(() => ESTADOS[props.mesa.estado])
const total = computed(() => pos.totalMesa(props.mesa.numero))
const tiempo = computed(() => (props.mesa.abiertaEn ? transcurrido(props.mesa.abiertaEn, pos.ahora) : ''))
</script>

<template>
  <button
    type="button"
    class="relative flex min-h-[148px] cursor-pointer flex-col justify-between border-2 p-4 text-left transition-[transform,background-color,border-color,box-shadow] duration-300 hover:-translate-y-0.5"
    :class="[e.tarjeta, mesa.forma === 'redonda' ? 'aspect-square w-full max-w-48 justify-self-center rounded-full' : mesa.forma === 'rectangular' ? 'rounded-xl' : 'aspect-square w-full max-w-48 justify-self-center rounded-xl', seleccionada && 'ring-4 ring-crema/80 ring-offset-2 ring-offset-noche', mesa.estado === 'por_pagar' && 'animate-latido']"
    :aria-pressed="seleccionada"
    :aria-label="`Mesa ${mesa.numero}, ${e.label}${mesa.reserva ? `, reserva a las ${mesa.reserva.hora}` : ''}`"
    @click="$emit('elegir')"
  >
    <div class="flex items-start justify-between gap-2">
      <span class="font-display text-[44px] leading-none font-bold">{{ mesa.numero }}</span>
      <span class="flex items-center gap-1 text-xs font-semibold opacity-90"><Icono nombre="personas" :size="14" />{{ mesa.comensales ? `${mesa.comensales}/` : '' }}{{ mesa.capacidad }}</span>
    </div>

    <div class="text-[13px] leading-snug">
      <template v-if="mesa.estado === 'ocupada' || mesa.estado === 'por_pagar'">
        <p class="font-display text-xl font-semibold">{{ dinero(total) }}</p>
        <p class="flex items-center gap-1 opacity-90"><Icono nombre="reloj" :size="13" />{{ tiempo }}</p>
      </template>
      <template v-else-if="mesa.estado === 'reservada' && mesa.reserva">
        <p class="font-semibold">{{ mesa.reserva.hora }} · {{ mesa.reserva.personas }} pers.</p>
        <p class="truncate opacity-90">{{ mesa.reserva.nombre }}</p>
      </template>
      <template v-else-if="mesa.estado === 'seleccion'">
        <p class="font-semibold">Cliente web eligiendo…</p>
      </template>
      <p v-if="mesa.reserva && mesa.estado !== 'reservada'" class="mt-1 font-semibold">Reserva a las {{ mesa.reserva.hora }}</p>
      <p class="mt-1.5 text-[11px] font-bold tracking-[1.5px] uppercase">{{ e.label }}</p>
    </div>
  </button>
</template>
