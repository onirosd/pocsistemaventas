<script setup lang="ts">
const frases = [
  '¡Ven a disfrutar el mejor pollo a la brasa de Madrid!',
  'Menú Navideño 2026 ya disponible',
  'Reserva tu mesa y elige dónde sentarte',
]
// Se duplica la lista para que el desplazamiento sea continuo.
const items = [...frases, ...frases, ...frases, ...frases]
</script>

<template>
  <div class="overflow-hidden bg-brasa py-2 font-display text-sm tracking-[2px] text-white uppercase" aria-label="Novedades">
    <div class="flex w-max animate-marquesina gap-12 motion-reduce:animate-none">
      <span v-for="(f, i) in items" :key="i" class="flex items-center gap-12 whitespace-nowrap">
        {{ f }}<span class="text-oro" aria-hidden="true">●</span>
      </span>
    </div>
  </div>
</template>
