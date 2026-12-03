<script setup lang="ts">
import { carta, enlaces } from '~/data/carta'

const activa = ref(carta[0]!.id)
const categoria = computed(() => carta.find((c) => c.id === activa.value)!)
const fotosRotas = reactive(new Set<string>())
</script>

<template>
  <section id="carta" class="scroll-mt-24 border-y border-linea bg-noche-2">
    <div class="mx-auto max-w-[1240px] px-6 py-24 md:px-8">
      <div class="mb-10 flex flex-wrap items-end justify-between gap-6">
        <div>
          <p class="mb-3 text-[13px] font-semibold tracking-[3px] text-brasa-claro uppercase">La carta</p>
          <h2 class="font-display text-[clamp(40px,5vw,60px)] leading-none font-bold uppercase">Nuestros platos</h2>
        </div>
        <a :href="enlaces.cartaCompleta" class="text-[15px] font-semibold text-oro no-underline underline-offset-4 hover:underline">Ver carta completa →</a>
      </div>

      <div class="mb-10 flex gap-2 overflow-x-auto pb-2" role="tablist" aria-label="Categorías de la carta">
        <button
          v-for="c in carta" :key="c.id" type="button" role="tab"
          class="min-h-11 shrink-0 cursor-pointer rounded-full border px-5 py-2.5 text-sm font-semibold whitespace-nowrap transition-colors"
          :class="activa === c.id ? 'border-brasa bg-brasa text-white' : 'border-linea-2 bg-transparent text-crema hover:border-brasa-claro'"
          :aria-selected="activa === c.id"
          @click="activa = c.id"
        >
          {{ c.nombre }}
        </button>
      </div>

      <TransitionGroup tag="div" role="tabpanel" class="grid grid-cols-[repeat(auto-fill,minmax(min(280px,100%),1fr))] gap-6" enter-active-class="animate-entrar">
        <article
          v-for="p in categoria.platos" :key="categoria.id + p.nombre"
          class="group flex flex-col overflow-hidden rounded-[20px] border border-linea bg-tarjeta transition hover:-translate-y-1.5 hover:border-brasa-claro"
        >
          <div class="relative aspect-[4/3] overflow-hidden bg-linea">
            <img
              v-if="!fotosRotas.has(p.foto)"
              :src="p.foto" :alt="p.nombre" loading="lazy"
              class="size-full object-cover transition duration-500 group-hover:scale-105"
              @error="fotosRotas.add(p.foto)"
            >
            <div v-else class="flex size-full items-center justify-center text-sm text-texto-3">[Foto: {{ p.nombre }}]</div>
            <span class="absolute top-3 right-3 rounded-full bg-oro px-3 py-1 text-sm font-bold text-tinta">{{ p.precio }}</span>
          </div>
          <div class="flex flex-1 flex-col p-5">
            <h3 class="font-display text-[22px] font-semibold tracking-wide uppercase">{{ p.nombre }}</h3>
            <p class="mt-2 line-clamp-3 text-sm leading-normal text-texto-3">{{ p.descripcion }}</p>
          </div>
        </article>
      </TransitionGroup>
    </div>
  </section>
</template>
