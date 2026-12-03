<script setup lang="ts">
import { contacto } from '~/data/carta'
</script>

<template>
  <footer class="border-t border-linea px-8 py-10 text-center text-sm text-texto-3">
    <img src="/logo-sonqo-fondo-oscuro.png" alt="Sonqo Grilled Chickens" class="mx-auto mb-4 h-20 w-auto">
    <p>{{ contacto.direccion }}, {{ contacto.ciudad }} · <a :href="contacto.telefonoHref" class="text-nav no-underline hover:text-brasa-claro">{{ contacto.telefono }}</a></p>
    <p class="mt-2">© {{ new Date().getFullYear() }} Sonqo Chirapa. Todos los derechos reservados.</p>
  </footer>
</template>
