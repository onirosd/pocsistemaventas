<script setup lang="ts">
defineProps<{ mesa: number; resumen: string; nombre: string; codigo: string }>()
const emit = defineEmits<{ otra: [] }>()
</script>

<template>
  <div class="mx-auto my-12 max-w-[580px] animate-entrar rounded-[28px] border border-linea-2 bg-tarjeta px-10 py-14 text-center">
    <div class="mx-auto mb-6 flex size-18 items-center justify-center rounded-full bg-brasa">
      <svg width="36" height="36" viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="2.6" stroke-linecap="round" aria-hidden="true"><path d="M5 12l5 5L20 7" /></svg>
    </div>
    <h2 class="mb-3 font-display text-[44px] leading-none font-bold uppercase">¡Mesa {{ mesa }} reservada!</h2>
    <p class="mb-2 text-lg text-crema">Gracias, {{ nombre }}.</p>
    <p class="mb-3 text-[17px] leading-relaxed text-texto-2">{{ resumen }}</p>
    <p class="mb-7 text-sm text-texto-2">Código de reserva <strong class="block break-all text-crema">{{ codigo }}</strong></p>
    <button type="button" class="cursor-pointer rounded-full bg-brasa px-7 py-4 font-bold text-white transition hover:-translate-y-0.5 hover:bg-brasa-oscuro" @click="emit('otra')">
      Hacer otra reserva
    </button>
  </div>
</template>
