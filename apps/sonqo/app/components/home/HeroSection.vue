<script setup lang="ts">
import { ahoraEnMadrid, enlaces, horarios } from '~/data/carta'

const estado = ref<{ abierto: boolean; texto: string } | null>(null)
onMounted(() => {
  const { dia, hora } = ahoraEnMadrid()
  const h = horarios.find((x) => x.day === dia)!
  const abierto = hora >= h.abre && hora < h.cierra
  estado.value = {
    abierto,
    texto: abierto
      ? `Abierto ahora · hasta las ${h.cierra === 24 ? '00:00' : h.cierra + ':00'}`
      : `Cerrado ahora · abrimos a las ${String(h.abre).padStart(2, '0')}:00`,
  }
})
</script>

<template>
  <section class="relative overflow-hidden">
    <!-- Brillo de brasas detrás de la foto -->
    <div class="pointer-events-none absolute top-1/2 right-[8%] size-[560px] -translate-y-1/2 animate-brasa rounded-full bg-[radial-gradient(circle,rgba(212,42,36,.35)_0%,rgba(212,42,36,0)_65%)] motion-reduce:animate-none" aria-hidden="true" />

    <div class="relative mx-auto flex max-w-[1240px] flex-wrap items-center gap-14 px-6 pt-16 pb-24 md:px-8">
      <div class="min-w-0 flex-[1_1_520px]">
        <div v-if="estado" class="inline-flex items-center gap-2.5 rounded-full border border-linea-2 px-4 py-2 text-[13px] text-nav">
          <span class="size-2 animate-parpadeo rounded-full" :class="estado.abierto ? 'bg-vivo' : 'bg-ocupada-bd'" />
          {{ estado.texto }}
        </div>
        <h1 class="my-6 font-display text-[clamp(52px,7vw,96px)] leading-[.95] font-bold tracking-wide uppercase">
          Pollos a la brasa <span class="text-brasa-claro">Sonqo</span>
        </h1>
        <p class="mb-9 max-w-[540px] text-[19px] leading-relaxed text-texto-2">
          El auténtico sabor del pollo a la brasa peruano en Madrid.
          <em class="font-semibold text-crema not-italic">Tradición y pasión en cada bocado.</em>
        </p>
        <div class="flex flex-wrap gap-3.5">
          <NuxtLink to="/reservas" class="rounded-full bg-brasa px-8 py-4.5 text-[17px] font-bold text-white no-underline transition hover:-translate-y-0.5 hover:bg-brasa-oscuro hover:shadow-[0_12px_32px_rgba(212,42,36,.45)]">
            Reservar ahora
          </NuxtLink>
          <a href="#carta" class="rounded-full border border-linea-2 px-7.5 py-4 text-[17px] font-semibold text-crema no-underline transition-colors hover:border-oro hover:text-oro">
            Ver nuestra carta
          </a>
          <a :href="enlaces.promociones" class="rounded-full px-5 py-4 text-[17px] font-semibold text-oro no-underline underline-offset-4 hover:underline">
            Promociones →
          </a>
        </div>
      </div>

      <div class="relative flex flex-[1_1_420px] justify-center">
        <img
          src="https://www.sonqoventas.com/images/productos/pollo_brasa_completo.png"
          alt="Pollo a la brasa entero con papas fritas y cremas de pollería"
          class="aspect-square w-full max-w-[500px] rounded-full border-[10px] border-tarjeta object-cover shadow-[0_30px_80px_rgba(0,0,0,.6)]"
        >
        <div class="absolute bottom-6 left-2 rounded-2xl border border-linea bg-noche/90 px-5 py-3 backdrop-blur sm:left-8">
          <p class="font-display text-2xl text-oro">30,99 €</p>
          <p class="text-sm text-texto-2">Pollo entero · 1850 g aprox.</p>
        </div>
      </div>
    </div>
  </section>
</template>
