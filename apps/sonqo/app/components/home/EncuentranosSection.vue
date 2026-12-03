<script setup lang="ts">
import { ahoraEnMadrid, contacto, horarios } from '~/data/carta'

const hoy = ref<number | null>(null)
onMounted(() => (hoy.value = ahoraEnMadrid().dia))
const fmt = (h: number) => (h === 24 ? '00:00' : `${String(h).padStart(2, '0')}:00`)
</script>

<template>
  <section id="encuentranos" class="mx-auto max-w-[1240px] scroll-mt-24 px-6 pb-24 md:px-8">
    <h2 class="mb-10 font-display text-[clamp(40px,5vw,60px)] leading-none font-bold uppercase">Encuéntranos</h2>
    <div class="flex flex-wrap gap-8">
      <div class="flex-[1_1_380px] rounded-3xl border border-linea bg-tarjeta p-10">
        <h3 class="mb-6 font-display text-[28px] font-semibold uppercase">Horario</h3>
        <div
          v-for="h in horarios" :key="h.day"
          class="flex justify-between border-b border-linea py-3.5"
          :class="hoy === h.day ? 'font-bold text-oro' : 'text-nav'"
        >
          <span>{{ h.nombre }}<template v-if="hoy === h.day"> · hoy</template></span>
          <span>{{ fmt(h.abre) }} – {{ fmt(h.cierra) }}</span>
        </div>
      </div>

      <div class="flex flex-[1_1_480px] flex-col gap-6 rounded-3xl border border-linea bg-tarjeta p-10">
        <div class="flex flex-wrap justify-between gap-6">
          <div>
            <h3 class="mb-2 font-display text-[28px] font-semibold uppercase">Dirección</h3>
            <p class="text-lg leading-relaxed text-nav">{{ contacto.direccion }}<br>{{ contacto.ciudad }}</p>
            <a :href="contacto.mapaUrl" target="_blank" rel="noopener" class="mt-2 inline-block text-sm font-semibold text-oro no-underline hover:underline">Cómo llegar →</a>
          </div>
          <div>
            <h3 class="mb-2 font-display text-[28px] font-semibold uppercase">Llámanos</h3>
            <a :href="contacto.telefonoHref" class="font-display text-3xl text-crema no-underline hover:text-brasa-claro">{{ contacto.telefono }}</a>
            <div class="mt-4 flex gap-3">
              <a
                v-for="r in contacto.redes" :key="r.nombre" :href="r.url" target="_blank" rel="noopener"
                class="rounded-full border border-linea-2 px-4 py-2 text-sm font-semibold text-nav no-underline hover:border-brasa-claro hover:text-crema"
              >{{ r.nombre }}</a>
            </div>
          </div>
        </div>
        <div class="relative min-h-[260px] flex-1 overflow-hidden rounded-2xl">
          <iframe
            :src="contacto.mapaEmbed" title="Mapa: Sonqo en Calle de Francisco Silvela 50, Madrid"
            class="absolute inset-0 size-full border-0 grayscale-[.3] invert-[.9] hue-rotate-180"
            loading="lazy" referrerpolicy="no-referrer-when-downgrade" allowfullscreen
          />
        </div>
      </div>
    </div>
  </section>
</template>
