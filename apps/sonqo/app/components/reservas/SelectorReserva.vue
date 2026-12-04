<script setup lang="ts">
export interface OpcionDia { valor: string; titulo: string; sub: string }

const dia = defineModel<string>('dia', { required: true })
const hora = defineModel<string>('hora', { required: true })
const personas = defineModel<number>('personas', { required: true })

defineProps<{ dias: OpcionDia[]; horasDisponibles: string[]; maxPersonas: number; bloqueado: boolean; horarioBloqueado?: boolean; mesaAsignada?: boolean; consultando?: boolean; seccion?: 'horario' | 'personas' }>()

const chip = (activo: boolean) => activo ? 'bg-brasa text-white border-brasa' : 'bg-transparent text-crema border-linea-2 hover:border-brasa-claro'
</script>

<template>
  <div class="flex flex-col gap-7">
    <fieldset v-if="seccion !== 'personas'" :disabled="bloqueado || horarioBloqueado">
      <legend class="mb-3 text-[13px] font-semibold tracking-[2px] text-texto-3 uppercase">Fecha</legend>
      <div class="grid grid-cols-[repeat(auto-fill,minmax(76px,1fr))] gap-2">
        <button
          v-for="d in dias" :key="d.valor" type="button"
          class="flex min-h-16 cursor-pointer flex-col items-center justify-center rounded-[14px] border px-2 py-2 transition-colors"
          :class="chip(dia === d.valor)" :aria-pressed="dia === d.valor" @click="dia = d.valor"
        >
          <span class="text-xs font-semibold">{{ d.titulo }}</span>
          <span class="font-display text-xl">{{ d.sub }}</span>
        </button>
      </div>
    </fieldset>

    <fieldset v-if="seccion !== 'personas'" :disabled="bloqueado || horarioBloqueado">
      <legend class="mb-3 text-[13px] font-semibold tracking-[2px] text-texto-3 uppercase">Hora de Madrid</legend>
      <p v-if="consultando && !horasDisponibles.length" class="text-sm text-texto-3">Consultando turnos…</p>
      <p v-else-if="!horasDisponibles.length" class="text-sm text-texto-3">No quedan turnos para este día. Elige otra fecha.</p>
      <div class="grid grid-cols-3 gap-2 min-[370px]:grid-cols-4 sm:grid-cols-5">
        <button
          v-for="h in horasDisponibles" :key="h" type="button"
          class="min-h-11 cursor-pointer rounded-xl border py-3 text-sm font-semibold transition-colors"
          :class="chip(hora === h)" :aria-pressed="hora === h" @click="hora = h"
        >{{ h }}</button>
      </div>
    </fieldset>

    <fieldset v-if="seccion !== 'horario'" :disabled="bloqueado">
      <legend class="mb-3 text-[13px] font-semibold tracking-[2px] text-texto-3 uppercase">Personas</legend>
      <div class="flex items-center gap-5">
        <button type="button" aria-label="Menos personas" class="size-12 cursor-pointer rounded-full border border-linea-2 text-[22px] text-crema hover:border-brasa-claro disabled:opacity-40" :disabled="personas <= 1" @click="personas--">−</button>
        <span class="min-w-10 text-center font-display text-[34px]" aria-live="polite">{{ personas }}</span>
        <button type="button" aria-label="Más personas" class="size-12 cursor-pointer rounded-full border border-linea-2 text-[22px] text-crema hover:border-brasa-claro disabled:opacity-40" :disabled="personas >= maxPersonas" @click="personas++">+</button>
      </div>
      <p v-if="mesaAsignada" class="mt-2 text-xs text-texto-3">Esta mesa admite hasta {{ maxPersonas }} personas.</p>
      <p v-else class="mt-2 text-xs text-texto-3">Para grupos de más de {{ maxPersonas }} personas, consulta al 919 48 68 15.</p>
    </fieldset>
  </div>
</template>
