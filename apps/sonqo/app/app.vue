<script setup lang="ts">
const mesas = useMesasStore()

onMounted(() => mesas.conectar())
onBeforeUnmount(() => mesas.desconectar())
</script>

<template>
  <div class="min-h-screen bg-noche font-sans text-crema">
    <MarquesinaPromo />
    <AppHeader />
    <NuxtPage />
    <AppFooter />
    <ToastEnVivo />
  </div>
</template>
