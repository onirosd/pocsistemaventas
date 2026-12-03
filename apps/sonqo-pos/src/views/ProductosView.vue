<script setup lang="ts">
import { computed, ref } from 'vue'
import { usePos } from '@/stores/pos'
import { categorias, type Producto } from '@/data/catalogo'
import { dinero } from '@/lib/formato'
import Icono from '@/components/Icono.vue'

const pos = usePos()
const busqueda = ref('')
const vacio = () => ({ id: undefined as string | undefined, nombre: '', precio: 0, categoria: 'brasa', disponible: true, foto: '' })
const form = ref(vacio())
const fotosRotas = ref(new Set<string>())

const norm = (s: string) => s.normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase()
const grupos = computed(() =>
  categorias
    .filter(c => c.id !== 'general' || pos.productos.some(p => p.categoria === c.id && p.disponible))
    .map((c) => ({ ...c, productos: pos.productos.filter((p) => p.categoria === c.id && (!busqueda.value || norm(p.nombre).includes(norm(busqueda.value)))) }))
    .filter((g) => g.productos.length),
)

function editar(p: Producto) {
  form.value = { id: p.id, nombre: p.nombre, precio: p.precio, categoria: p.categoria, disponible: p.disponible, foto: p.foto ?? '' }
}
async function guardar() {
  const cat = categorias.find((c) => c.id === form.value.categoria)!
  if (await pos.guardarProducto({ ...form.value, categoriaNombre: cat.nombre })) form.value = vacio()
}
function alternar(p: Producto) {
  pos.guardarProducto({ ...p, disponible: !p.disponible })
}
const campo = 'min-h-12 rounded-xl border border-linea-2 bg-noche px-4 text-base text-crema focus:border-brasa-claro focus:outline-none'
</script>

<template>
  <section class="mx-auto grid w-full max-w-[1200px] gap-6 px-5 py-6 md:px-8 lg:grid-cols-[1.5fr_1fr]">
    <div class="rounded-3xl border border-linea bg-tarjeta p-6">
      <div class="mb-4 flex flex-wrap items-center justify-between gap-3">
        <h2 class="font-display text-2xl uppercase">Carta · {{ pos.productos.length }} productos</h2>
        <label class="relative flex w-full max-w-60 items-center">
          <span class="sr-only">Buscar</span>
          <Icono nombre="buscar" :size="16" class="pointer-events-none absolute left-3 text-texto-3" />
          <input v-model="busqueda" type="search" placeholder="Buscar…" class="min-h-10 w-full rounded-full border border-linea-2 bg-noche pr-3 pl-9 text-sm text-crema focus:outline-none">
        </label>
      </div>
      <div v-for="g in grupos" :key="g.id" class="mb-5">
        <p class="mb-2 text-xs font-bold tracking-[2px] text-brasa-claro uppercase">{{ g.nombre }}</p>
        <ul class="divide-y divide-linea">
          <li v-for="p in g.productos" :key="p.id" class="flex items-center gap-3 py-2.5" :class="!p.disponible && 'opacity-50'">
            <div class="size-12 shrink-0 overflow-hidden rounded-xl bg-tarjeta-2">
              <img v-if="p.foto && !fotosRotas.has(p.foto)" :src="p.foto" alt="" loading="lazy" class="size-full object-cover" @error="fotosRotas.add(p.foto!)">
            </div>
            <div class="min-w-0 flex-1">
              <p class="truncate font-semibold">{{ p.nombre }}</p>
              <p class="text-sm text-texto-3">{{ dinero(p.precio) }} · {{ p.disponible ? 'Disponible' : 'Agotado' }}</p>
            </div>
            <button type="button" class="min-h-10 cursor-pointer rounded-full border px-3 text-xs font-semibold" :class="p.disponible ? 'border-linea-2 text-texto-2' : 'border-vivo text-vivo-texto'" @click="alternar(p)">{{ p.disponible ? 'Marcar agotado' : 'Reactivar' }}</button>
            <button type="button" class="min-h-10 cursor-pointer rounded-full border border-linea-2 px-4 text-sm font-semibold hover:border-brasa-claro" @click="editar(p)">Editar</button>
          </li>
        </ul>
      </div>
    </div>

    <form class="flex h-fit flex-col gap-4 rounded-3xl border border-linea bg-tarjeta p-6 lg:sticky lg:top-24" @submit.prevent="guardar">
      <h2 class="font-display text-2xl uppercase">{{ form.id ? 'Editar producto' : 'Nuevo producto' }}</h2>
      <label class="flex flex-col gap-2 text-sm font-semibold text-texto-3">Nombre del producto
        <input v-model.trim="form.nombre" required :class="campo">
      </label>
      <label class="flex flex-col gap-2 text-sm font-semibold text-texto-3">Precio (€)
        <input v-model.number="form.precio" type="number" min="0" step="0.01" required :class="campo">
      </label>
      <label class="flex flex-col gap-2 text-sm font-semibold text-texto-3">Categoría
        <select v-model="form.categoria" :class="campo"><option v-for="c in categorias" :key="c.id" :value="c.id">{{ c.nombre }}</option></select>
      </label>
      <label class="flex flex-col gap-2 text-sm font-semibold text-texto-3">URL de la imagen
        <input v-model.trim="form.foto" type="url" pattern="https?://.+" maxlength="2048" placeholder="https://…" :class="campo">
      </label>
      <img v-if="/^https?:\/\//.test(form.foto) && !fotosRotas.has(form.foto)" :src="form.foto"
        alt="Vista previa del producto" class="h-28 w-40 rounded-xl object-cover" @error="fotosRotas.add(form.foto)">
      <label class="flex cursor-pointer items-center gap-3 text-sm"><input v-model="form.disponible" type="checkbox" class="size-5 accent-brasa"> Disponible en la carta</label>
      <div class="flex gap-2">
        <button type="submit" class="min-h-12 flex-1 cursor-pointer rounded-full bg-brasa font-bold text-white hover:bg-brasa-oscuro">Guardar producto</button>
        <button v-if="form.id" type="button" class="min-h-12 cursor-pointer rounded-full border border-linea-2 px-5 font-semibold" @click="form = vacio()">Cancelar</button>
      </div>
    </form>
  </section>
</template>
