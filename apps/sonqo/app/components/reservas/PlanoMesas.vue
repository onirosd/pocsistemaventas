<script setup lang="ts">
import type { Mesa } from '~/services/mesasService'

const props = defineProps<{ mesas: Mesa[]; personas: number; seleccionada: number | null; conectado: boolean; bloqueado: boolean; explorar?: boolean }>()
const emit = defineEmits<{ seleccionar: [numero: number] }>()

interface Vista { clases: string; etiqueta: string; deshabilitada: boolean; atenuada: boolean }

function vista(m: Mesa): Vista {
  const pequena = m.capacidad < props.personas
  if (props.seleccionada === m.numero) {
    return { clases: 'bg-brasa border-brasa text-white', etiqueta: 'Tu mesa', deshabilitada: false, atenuada: false }
  }
  if (m.estado === 'en_seleccion' || (props.explorar && m.vence)) {
    return { clases: 'bg-reservada-bg border-reservada-bd text-reservada-tx', etiqueta: 'En selección', deshabilitada: true, atenuada: false }
  }
  if (props.explorar) return { clases: 'bg-tarjeta border-linea-2 text-crema', etiqueta: 'Ver turnos', deshabilitada: false, atenuada: false }
  switch (m.estado) {
    case 'reservada':
      return { clases: 'bg-reservada-bg border-reservada-bd text-reservada-tx', etiqueta: 'Reservada', deshabilitada: true, atenuada: false }
    case 'ocupada':
    case 'por_pagar':
      return { clases: 'bg-ocupada-bg border-ocupada-bd text-ocupada-tx', etiqueta: 'Ocupada', deshabilitada: true, atenuada: false }
    default:
      return { clases: 'bg-libre-bg border-libre-bd text-libre-tx', etiqueta: pequena ? 'Pequeña' : 'Libre', deshabilitada: pequena, atenuada: pequena }
  }
}

const leyenda = [
  { label: 'Libre', clases: 'border-2 border-libre-bd bg-libre-bg' },
  { label: 'Reservada', clases: 'border-2 border-reservada-bd bg-reservada-bg' },
  { label: 'Ocupada', clases: 'border-2 border-ocupada-bd bg-ocupada-bg' },
  { label: 'Tu selección', clases: 'bg-brasa' },
]
</script>

<template>
  <div class="min-w-0 rounded-3xl border border-linea bg-noche-2 p-4 sm:p-8">
    <div class="mb-6 flex flex-wrap items-center justify-between gap-4">
      <h2 class="text-[22px] font-semibold">{{ explorar ? 'Elige una mesa' : 'Salón principal' }}</h2>
      <span class="flex items-center gap-2 text-[13px] text-vivo-texto">
        <span v-if="conectado" class="size-2 animate-parpadeo rounded-full bg-vivo" />
        {{ conectado ? 'En vivo · sincronizado con el salón' : 'Conectando con el salón…' }}
      </span>
    </div>

    <div class="grid grid-cols-2 gap-3 sm:grid-cols-[repeat(auto-fill,minmax(118px,1fr))] sm:gap-4">
      <button
        v-for="m in mesas" :key="m.numero" type="button"
        class="flex min-h-28 cursor-pointer flex-col items-center justify-center gap-1 border-2 p-3 transition-[transform,background-color,border-color] duration-300 enabled:hover:scale-105 disabled:cursor-not-allowed"
        :class="[vista(m).clases, m.capacidad <= 2 ? 'rounded-full' : 'rounded-[18px]', vista(m).atenuada && 'opacity-45']"
        :disabled="bloqueado || vista(m).deshabilitada"
        :aria-pressed="seleccionada === m.numero"
        :aria-label="`Mesa ${m.numero}, ${m.capacidad} personas, ${vista(m).etiqueta}`"
        @click="emit('seleccionar', m.numero)"
      >
        <span class="text-[28px] font-bold">{{ m.numero }}</span>
        <span class="text-xs">{{ m.capacidad }} pers.</span>
        <span class="text-[11px] font-bold tracking-wider uppercase">{{ vista(m).etiqueta }}</span>
      </button>
    </div>

    <div v-if="!explorar" class="mt-6 flex flex-wrap gap-5 text-[13px] text-nav">
      <span v-for="l in leyenda" :key="l.label" class="flex items-center gap-2">
        <span class="size-3.5 rounded" :class="l.clases" />{{ l.label }}
      </span>
    </div>
  </div>
</template>
