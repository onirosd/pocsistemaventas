<script setup lang="ts">
import { computed, ref } from 'vue'
import { usePos } from '@/stores/pos'
import { categorias, type Producto } from '@/data/catalogo'
import { dinero } from '@/lib/formato'
import Icono from './Icono.vue'

const props = defineProps<{ mesa: number }>()
const pos = usePos()
const busqueda = ref('')
const cat = ref<string>('todas')
const recien = ref<string | null>(null)
const fotosRotas = ref(new Set<string>())

const norm = (s: string) => s.normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase()
const lista = computed(() =>
  pos.productos.filter((p) =>
    p.disponible
    && (cat.value === 'todas' || p.categoria === cat.value)
    && (!busqueda.value || norm(p.nombre).includes(norm(busqueda.value))),
  ),
)
const enPedido = (id: string) => (pos.pedidos[props.mesa] ?? []).filter((i) => i.productoId === id).reduce((s, i) => s + i.cantidad, 0)

async function agregar(p: Producto) {
  if (!await pos.agregar(props.mesa, p)) return
  recien.value = p.id
  setTimeout(() => { if (recien.value === p.id) recien.value = null }, 600)
}
</script>

<template>
  <div>
    <div class="mb-4 flex flex-wrap items-center justify-between gap-3">
      <h2 class="font-display text-3xl font-bold uppercase">Agregar a mesa {{ mesa }}</h2>
      <label class="relative flex w-full max-w-xs items-center">
        <span class="sr-only">Buscar producto</span>
        <Icono nombre="buscar" :size="18" class="pointer-events-none absolute left-4 text-texto-3" />
        <input v-model="busqueda" type="search" placeholder="Buscar plato…" class="min-h-12 w-full rounded-full border border-linea-2 bg-tarjeta pr-4 pl-11 text-[15px] text-crema placeholder:text-texto-3 focus:border-brasa-claro focus:outline-none">
      </label>
    </div>

    <div class="scroll-fino mb-5 flex gap-2 overflow-x-auto pb-2" role="tablist" aria-label="Categorías">
      <button
        v-for="c in [{ id: 'todas', nombre: 'Todas' }, ...categorias.filter(categoria => pos.productos.some(p => p.disponible && p.categoria === categoria.id))]" :key="c.id" type="button" role="tab"
        class="min-h-11 shrink-0 cursor-pointer rounded-full border px-4 text-sm font-semibold whitespace-nowrap transition-colors"
        :class="cat === c.id ? 'border-brasa bg-brasa text-white' : 'border-linea-2 text-crema hover:border-brasa-claro'"
        :aria-selected="cat === c.id" @click="cat = c.id"
      >{{ c.nombre }}</button>
    </div>

    <div class="grid grid-cols-[repeat(auto-fill,minmax(160px,1fr))] gap-3">
      <button
        v-for="p in lista" :key="p.id" type="button"
        class="group relative flex cursor-pointer flex-col overflow-hidden rounded-2xl border bg-tarjeta text-left transition-[transform,border-color] duration-200 active:scale-[.97]"
        :class="recien === p.id ? 'border-vivo' : 'border-linea hover:border-brasa-claro'"
        :aria-label="`Agregar ${p.nombre}, ${dinero(p.precio)}`"
        :disabled="pos.ocupado || !pos.conectado"
        @click="agregar(p)"
      >
        <div class="relative aspect-[4/3] bg-tarjeta-2">
          <img v-if="p.foto && !fotosRotas.has(p.foto)" :src="p.foto" alt="" loading="lazy" class="size-full object-cover" @error="fotosRotas.add(p.foto!)">
          <div v-else class="flex size-full items-center justify-center font-display text-3xl text-linea-2 uppercase">{{ p.nombre.slice(0, 2) }}</div>
          <span v-if="enPedido(p.id)" class="absolute top-2 left-2 flex size-8 items-center justify-center rounded-full bg-brasa text-sm font-bold text-white">{{ enPedido(p.id) }}</span>
          <span class="absolute right-2 bottom-2 flex size-9 items-center justify-center rounded-full bg-crema text-tinta shadow-lg transition group-hover:scale-110"><Icono nombre="mas" :size="18" /></span>
        </div>
        <div class="flex flex-1 flex-col gap-1 p-3">
          <p class="line-clamp-2 text-sm leading-tight font-semibold">{{ p.nombre }}</p>
          <p class="mt-auto font-display text-lg text-oro">{{ dinero(p.precio) }}</p>
        </div>
      </button>
    </div>
    <p v-if="!lista.length" class="mt-8 text-center text-texto-3">Sin resultados para «{{ busqueda }}».</p>
  </div>
</template>
