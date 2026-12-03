<script setup lang="ts">
import { enlaces, menus } from '~/data/carta'
</script>

<template>
  <section id="menus" class="mx-auto max-w-[1240px] scroll-mt-24 px-6 py-24 md:px-8">
    <div class="grid grid-cols-[repeat(auto-fit,minmax(min(380px,100%),1fr))] gap-8">
      <div>
        <p class="mb-3 text-[13px] font-semibold tracking-[3px] text-brasa-claro uppercase">Menús y más</p>
        <h2 class="mb-8 font-display text-[clamp(40px,5vw,60px)] leading-none font-bold uppercase">Para cada momento</h2>
        <div class="grid grid-cols-[repeat(auto-fill,minmax(min(200px,100%),1fr))] gap-3">
          <a
            v-for="m in menus" :key="m.nombre" :href="m.url"
            class="flex min-h-16 items-center justify-between gap-3 rounded-2xl border px-5 py-4 font-semibold no-underline transition hover:-translate-y-0.5"
            :class="m.destacado ? 'border-oro bg-oro/10 text-oro sm:col-span-2' : 'border-linea bg-tarjeta text-crema hover:border-brasa-claro'"
          >
            {{ m.nombre }}
            <span aria-hidden="true">→</span>
          </a>
        </div>
      </div>

      <div class="flex flex-col justify-between gap-8 rounded-3xl bg-brasa p-10 text-white">
        <div>
          <h3 class="mb-4 font-display text-[40px] leading-none font-bold uppercase">¡Reserva tu mesa!</h3>
          <p class="text-lg leading-relaxed text-white/90">
            Asegura tu lugar para disfrutar de una experiencia inolvidable con amigos y familia en nuestro restaurante de Madrid.
          </p>
        </div>
        <div class="flex flex-wrap gap-3">
          <NuxtLink to="/reservas" class="rounded-full bg-tinta px-8 py-4.5 text-[17px] font-bold text-white no-underline transition hover:-translate-y-0.5">
            Reservar ahora
          </NuxtLink>
          <a :href="enlaces.promociones" class="rounded-full border-2 border-white/70 px-7 py-4 text-[17px] font-bold text-white no-underline transition hover:bg-white hover:text-brasa">
            Ver promociones
          </a>
        </div>
      </div>
    </div>
  </section>
</template>
