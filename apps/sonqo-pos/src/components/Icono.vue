<script setup lang="ts">
// Iconos de trazo simples (sin dependencias)
defineProps<{ nombre: 'salon' | 'resumen' | 'mesas' | 'productos' | 'salir' | 'mas' | 'menos' | 'cerrar' | 'buscar' | 'reloj' | 'personas' | 'check' | 'nota' | 'tarjeta' | 'efectivo' | 'movil' | 'atras' | 'calendario'; size?: number }>()
</script>

<template>
  <svg :width="size ?? 20" :height="size ?? 20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
    <template v-if="nombre === 'salon'"><rect x="3" y="3" width="7" height="7" rx="1.5" /><rect x="14" y="3" width="7" height="7" rx="1.5" /><rect x="3" y="14" width="7" height="7" rx="1.5" /><circle cx="17.5" cy="17.5" r="3.5" /></template>
    <template v-else-if="nombre === 'resumen'"><path d="M4 20V10M10 20V4M16 20v-7M22 20H2" /></template>
    <template v-else-if="nombre === 'mesas'"><path d="M3 10h18M6 10v9M18 10v9M8 6h8" /></template>
    <template v-else-if="nombre === 'productos'"><path d="M4 7h16M4 12h16M4 17h10" /></template>
    <template v-else-if="nombre === 'salir'"><path d="M15 4h4v16h-4M10 8l-4 4 4 4M6 12h10" /></template>
    <template v-else-if="nombre === 'mas'"><path d="M12 5v14M5 12h14" /></template>
    <template v-else-if="nombre === 'menos'"><path d="M5 12h14" /></template>
    <template v-else-if="nombre === 'cerrar'"><path d="M6 6l12 12M18 6L6 18" /></template>
    <template v-else-if="nombre === 'buscar'"><circle cx="11" cy="11" r="7" /><path d="M20 20l-4-4" /></template>
    <template v-else-if="nombre === 'reloj'"><circle cx="12" cy="12" r="9" /><path d="M12 7v5l3 2" /></template>
    <template v-else-if="nombre === 'personas'"><circle cx="9" cy="8" r="3.5" /><path d="M2.5 20c.8-3.5 3.4-5.5 6.5-5.5s5.7 2 6.5 5.5M16 4.5a3.5 3.5 0 0 1 0 7M18 14.8c1.8.7 3 2.5 3.5 5.2" /></template>
    <template v-else-if="nombre === 'check'"><path d="M5 12l5 5L20 7" /></template>
    <template v-else-if="nombre === 'nota'"><path d="M4 20h4L19 9l-4-4L4 16v4zM13.5 6.5l4 4" /></template>
    <template v-else-if="nombre === 'tarjeta'"><rect x="2" y="5" width="20" height="14" rx="2" /><path d="M2 10h20M6 15h4" /></template>
    <template v-else-if="nombre === 'efectivo'"><rect x="2" y="6" width="20" height="12" rx="2" /><circle cx="12" cy="12" r="2.5" /><path d="M6 12h.01M18 12h.01" /></template>
    <template v-else-if="nombre === 'movil'"><rect x="6" y="2" width="12" height="20" rx="2.5" /><path d="M11 18h2" /></template>
    <template v-else-if="nombre === 'atras'"><path d="M15 5l-7 7 7 7" /></template>
    <template v-else-if="nombre === 'calendario'"><rect x="3" y="5" width="18" height="16" rx="2" /><path d="M3 10h18M8 3v4M16 3v4" /></template>
  </svg>
</template>
