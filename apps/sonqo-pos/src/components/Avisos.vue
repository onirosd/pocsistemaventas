<script setup lang="ts">
import { usePos } from '@/stores/pos'
const pos = usePos()
const color = { info: 'bg-crema', reserva: 'bg-reservada-bd', ok: 'bg-vivo', alerta: 'bg-pagar-bd' } as const
</script>

<template>
  <div class="pointer-events-none fixed right-4 bottom-24 z-50 flex w-[min(360px,calc(100%-2rem))] flex-col gap-2 lg:right-auto lg:bottom-6 lg:left-[256px]" aria-live="polite">
    <TransitionGroup enter-active-class="transition duration-300" enter-from-class="opacity-0 translate-y-2" leave-active-class="transition duration-200" leave-to-class="opacity-0">
      <div v-for="a in pos.avisos" :key="a.id" role="status" class="pointer-events-auto flex items-center gap-3 rounded-2xl bg-crema px-4 py-3.5 text-sm font-semibold text-tinta shadow-[0_14px_40px_rgba(0,0,0,.45)]">
        <span class="size-2.5 shrink-0 rounded-full" :class="color[a.tipo]" />
        {{ a.texto }}
      </div>
    </TransitionGroup>
  </div>
</template>
