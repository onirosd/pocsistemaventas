<script setup lang="ts">
const mesas = useMesasStore()
</script>

<template>
  <Transition
    enter-active-class="transition duration-300" enter-from-class="opacity-0 translate-y-2"
    leave-active-class="transition duration-200" leave-to-class="opacity-0"
  >
    <div
      v-if="mesas.aviso"
      role="status"
      class="fixed bottom-6 left-6 z-30 flex items-center gap-2.5 rounded-2xl bg-crema px-5 py-3.5 text-sm font-semibold text-tinta shadow-[0_12px_40px_rgba(0,0,0,.4)]"
    >
      <span class="size-2 animate-parpadeo rounded-full bg-brasa" />
      {{ mesas.aviso }}
    </div>
  </Transition>
</template>
