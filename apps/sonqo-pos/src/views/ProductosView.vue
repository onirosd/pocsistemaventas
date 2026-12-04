<script setup lang="ts">
import { computed, nextTick, ref } from 'vue'
import { usePos } from '@/stores/pos'
import { categorias, type Producto } from '@/data/catalogo'
import { dinero } from '@/lib/formato'
import Icono from '@/components/Icono.vue'
import FormularioProducto, { type BorradorProducto } from '@/components/FormularioProducto.vue'

const pos = usePos()
const busqueda = ref('')
const vacio = (): BorradorProducto => ({ nombre: '', precio: 0, categoria: 'brasa', disponible: true, foto: '' })
const form = ref(vacio())
const editor = ref<HTMLDialogElement | null>(null)
const editorAbierto = ref(false)
const fotosRotas = ref(new Set<string>())

const norm = (s: string) => s.normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase()
const grupos = computed(() =>
  categorias
    .filter(c => c.id !== 'general' || pos.productos.some(p => p.categoria === c.id && p.disponible))
    .map((c) => ({ ...c, productos: pos.productos.filter((p) => p.categoria === c.id && (!busqueda.value || norm(p.nombre).includes(norm(busqueda.value)))) }))
    .filter((g) => g.productos.length),
)

async function abrirEditor() {
  if (window.matchMedia('(min-width: 1024px)').matches) return
  editorAbierto.value = true
  await nextTick()
  editor.value?.showModal()
}
function cerrar() {
  if (pos.ocupado) return
  editor.value?.close()
  editorAbierto.value = false
  form.value = vacio()
}
function editar(p: Producto) {
  form.value = { id: p.id, nombre: p.nombre, precio: p.precio, categoria: p.categoria, disponible: p.disponible, foto: p.foto ?? '' }
  void abrirEditor()
}
async function guardar() {
  const cat = categorias.find((c) => c.id === form.value.categoria)!
  if (await pos.guardarProducto({ ...form.value, categoriaNombre: cat.nombre })) cerrar()
}
function alternar(p: Producto) {
  pos.guardarProducto({ ...p, disponible: !p.disponible })
}
</script>

<template>
  <section class="mx-auto grid w-full max-w-[1200px] gap-6 px-3 py-4 md:px-8 md:py-6 lg:grid-cols-[minmax(0,1.5fr)_minmax(0,1fr)]">
    <div class="min-w-0 rounded-3xl border border-linea bg-tarjeta p-3 sm:p-6">
      <div class="mb-4 flex flex-wrap items-center justify-between gap-3">
        <h2 class="font-display text-xl uppercase sm:text-2xl">Carta · {{ pos.productos.length }} productos</h2>
        <button type="button" class="min-h-11 rounded-full bg-brasa px-3 text-sm font-bold text-white lg:hidden" @click="form = vacio(); abrirEditor()">Nuevo producto</button>
        <label class="relative flex w-full min-w-0 items-center sm:max-w-60">
          <span class="sr-only">Buscar</span>
          <Icono nombre="buscar" :size="16" class="pointer-events-none absolute left-3 text-texto-3" />
          <input v-model="busqueda" type="search" placeholder="Buscar…" class="min-h-10 w-full rounded-full border border-linea-2 bg-noche pr-3 pl-9 text-sm text-crema focus:outline-none">
        </label>
      </div>
      <div v-for="g in grupos" :key="g.id" class="mb-5">
        <p class="mb-2 text-xs font-bold tracking-[2px] text-brasa-claro uppercase">{{ g.nombre }}</p>
        <ul class="divide-y divide-linea">
          <li v-for="p in g.productos" :key="p.id" class="flex min-w-0 items-center gap-2 py-2.5 sm:gap-3" :class="!p.disponible && 'opacity-50'">
            <div class="size-10 shrink-0 sm:size-12 overflow-hidden rounded-xl bg-tarjeta-2">
              <img v-if="p.foto && !fotosRotas.has(p.foto)" :src="p.foto" alt="" loading="lazy" class="size-full object-cover" @error="fotosRotas.add(p.foto!)">
            </div>
            <div class="min-w-0 flex-1">
              <p class="break-words text-sm font-semibold sm:text-base">{{ p.nombre }}</p>
              <p class="text-sm text-texto-3">{{ dinero(p.precio) }} · {{ p.disponible ? 'Disponible' : 'Agotado' }}</p>
            </div>
            <button type="button" class="hidden min-h-10 cursor-pointer rounded-full border px-3 text-xs font-semibold xl:block" :class="p.disponible ? 'border-linea-2 text-texto-2' : 'border-vivo text-vivo-texto'" @click="alternar(p)">{{ p.disponible ? 'Marcar agotado' : 'Reactivar' }}</button>
            <button type="button" class="min-h-11 shrink-0 cursor-pointer rounded-full border border-linea-2 px-3 text-sm font-semibold hover:border-brasa-claro"  :aria-label="`Editar ${p.nombre}`" @click="editar(p)">Editar</button>
          </li>
        </ul>
      </div>
    </div>

    <div class="hidden h-fit min-w-0 rounded-3xl border border-linea bg-tarjeta p-6 lg:sticky lg:top-24 lg:block">
      <FormularioProducto v-model="form" :guardando="pos.ocupado" @guardar="guardar" @cancelar="cerrar" />
    </div>

    <Teleport to="body">
      <dialog ref="editor" aria-label="Editor de producto"
        class="fixed inset-x-0 top-auto bottom-0 m-0 max-h-[calc(100dvh-0.75rem)] w-full max-w-none rounded-t-3xl border border-linea bg-tarjeta p-0 text-crema backdrop:bg-black/65"
        @cancel.prevent="cerrar">
        <FormularioProducto v-if="editorAbierto" v-model="form" :guardando="pos.ocupado" modal @guardar="guardar" @cancelar="cerrar" />
      </dialog>
    </Teleport>
  </section>
</template>
