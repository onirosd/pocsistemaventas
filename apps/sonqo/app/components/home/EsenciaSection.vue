<script setup lang="ts">
const pilares = [
  { n: '01', titulo: 'Receta ancestral', texto: 'Marinado a la perfección con especias peruanas, como se hace en casa.' },
  { n: '02', titulo: 'Asado lento a la brasa', texto: 'Fuego de carbón y paciencia para un dorado y un sabor inigualables.' },
  { n: '03', titulo: 'Elige tu mesa', texto: 'Al reservar ves el salón en vivo y escoges dónde sentarte.' },
]
</script>

<template>
  <section id="esencia" class="mx-auto max-w-[1240px] scroll-mt-24 px-6 py-24 md:px-8">
    <div class="grid grid-cols-[repeat(auto-fit,minmax(min(420px,100%),1fr))] items-end gap-12">
      <div>
        <p class="mb-3 text-[13px] font-semibold tracking-[3px] text-brasa-claro uppercase">Nuestra esencia</p>
        <h2 class="font-display text-[clamp(40px,5vw,60px)] leading-none font-bold uppercase">Sabor peruano genuino</h2>
      </div>
      <p class="text-lg leading-relaxed text-texto-2">
        En Pollos a la Brasa Sonqo, cada plato es un viaje directo al corazón del Perú. Preparamos nuestro pollo con una
        receta ancestral, marinado a la perfección y asado lentamente a la brasa, para ofrecerte un sabor inigualable y una
        experiencia culinaria auténtica en Madrid. Ven y descubre por qué somos tu destino favorito.
      </p>
    </div>
    <div class="mt-16 grid grid-cols-[repeat(auto-fit,minmax(min(300px,100%),1fr))] gap-10">
      <div v-for="p in pilares" :key="p.n" class="border-t border-linea pt-6">
        <p class="font-display text-5xl text-oro">{{ p.n }}</p>
        <h3 class="mt-2 mb-2 text-[21px] font-semibold">{{ p.titulo }}</h3>
        <p class="leading-relaxed text-texto-3">{{ p.texto }}</p>
      </div>
    </div>
  </section>
</template>
