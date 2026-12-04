<script setup lang="ts">
import { nextTick, onBeforeUnmount, onMounted, ref } from 'vue'
import { usePos, type Mesa, type FormaMesa } from '@/stores/pos'
import { ESTADOS } from '@/lib/estados'

const pos = usePos()
const vacia = () => ({ numero: (Math.max(0, ...pos.mesas.map((m) => m.numero)) + 1), capacidad: 4, zona: 'Salón', forma: 'cuadrada' as FormaMesa, activa: true })
const form = ref(vacia())
const editando = ref(false)
const error = ref('')
const movil = ref(false)
const editor = ref<HTMLElement | null>(null)
let pantalla: MediaQueryList | undefined

function ajustarPantalla() {
  movil.value = !!pantalla?.matches
}
onMounted(() => {
  pantalla = window.matchMedia('(max-width: 1023px)')
  ajustarPantalla()
  pantalla.addEventListener('change', ajustarPantalla)
})
onBeforeUnmount(() => pantalla?.removeEventListener('change', ajustarPantalla))

async function abrirEditor() {
  if (!movil.value) return
  await nextTick()
  if (editor.value instanceof HTMLDialogElement) editor.value.showModal()
}

function editar(m: Mesa) {
  form.value = { numero: m.numero, capacidad: m.capacidad, zona: m.zona, forma: m.forma, activa: m.activa }
  editando.value = true
  error.value = ''
  void abrirEditor()
}
function cerrar() {
  if (pos.ocupado) return
  if (editor.value instanceof HTMLDialogElement) editor.value.close()
  nueva()
}
function nueva() {
  form.value = vacia()
  editando.value = false
  error.value = ''
}
async function guardar() {
  if (!editando.value && pos.mesa(form.value.numero)) {
    error.value = `Ya existe la mesa ${form.value.numero}.`
    return
  }
  if (await pos.guardarMesa({ ...form.value })) cerrar()
}
const campo = 'min-h-12 rounded-xl border border-linea-2 bg-noche px-4 text-base text-crema focus:border-brasa-claro focus:outline-none'
</script>

<template>
  <section class="mx-auto grid w-full max-w-[1200px] gap-6 px-3 py-4 md:px-8 md:py-6 lg:grid-cols-[minmax(0,1.5fr)_minmax(0,1fr)]">
    <div class="min-w-0 rounded-3xl border border-linea bg-tarjeta p-3 sm:p-6">
      <div class="mb-4 flex flex-wrap items-center justify-between gap-3">
        <h2 class="font-display text-xl uppercase sm:text-2xl">Mesas del salón</h2>
        <button type="button" class="min-h-11 rounded-full bg-brasa px-4 text-sm font-bold text-white lg:hidden" @click="nueva(); abrirEditor()">Crear nueva mesa</button>
      </div>
      <ul class="divide-y divide-linea">
        <li v-for="m in pos.mesas" :key="m.numero" class="flex min-w-0 items-center gap-2 py-3 sm:gap-4" :class="!m.activa && 'opacity-50'">
          <span class="flex size-12 shrink-0 items-center justify-center border-2 font-display text-xl" :class="[ESTADOS[m.estado].tarjeta, m.forma === 'redonda' ? 'rounded-full' : m.forma === 'rectangular' ? 'sm:w-16 rounded-lg' : 'rounded-lg']">{{ m.numero }}</span>
          <div class="min-w-0 flex-1 break-words">
            <p class="font-semibold">Mesa {{ m.numero }} <span class="font-normal text-texto-3">· {{ m.zona }}</span></p>
            <p class="text-sm text-texto-3">{{ m.capacidad }} asientos · {{ m.forma }} · {{ m.activa ? ESTADOS[m.estado].label : 'Inactiva' }}</p>
          </div>
          <button type="button" class="min-h-11 shrink-0 cursor-pointer rounded-full border border-linea-2 px-3 text-sm font-semibold hover:border-brasa-claro" :aria-label="`Editar mesa ${m.numero}`" @click="editar(m)">Editar</button>
        </li>
      </ul>
    </div>

    <component :is="movil ? 'dialog' : 'div'" ref="editor" class="border border-linea bg-tarjeta text-crema"
      :class="movil ? 'fixed inset-x-0 top-auto bottom-0 m-0 max-h-[calc(100dvh-0.75rem)] w-full max-w-none overflow-y-auto rounded-t-3xl p-0 pb-[env(safe-area-inset-bottom)] backdrop:bg-black/65' : 'hidden h-fit min-w-0 rounded-3xl lg:sticky lg:top-24 lg:block'"
      aria-labelledby="titulo-editor-mesa" @cancel.prevent="cerrar">
    <form class="flex min-w-0 flex-col gap-4 p-4 sm:p-6" @submit.prevent="guardar">
      <h2 id="titulo-editor-mesa" class="font-display text-2xl uppercase">{{ editando ? `Editar mesa ${form.numero}` : 'Nueva mesa' }}</h2>
      <p v-if="error" class="rounded-xl bg-ocupada-bg px-4 py-3 text-sm text-ocupada-tx" role="alert">{{ error }}</p>
      <label class="flex flex-col gap-2 text-sm font-semibold text-texto-3">Número de mesa
        <input v-model.number="form.numero" type="number" min="1" required :disabled="editando" :class="campo">
      </label>
      <label class="flex flex-col gap-2 text-sm font-semibold text-texto-3">Asientos
        <input v-model.number="form.capacidad" type="number" min="1" max="20" required :class="campo">
      </label>
      <label class="flex flex-col gap-2 text-sm font-semibold text-texto-3">Zona
        <select v-model="form.zona" :class="campo"><option>Ventanal</option><option>Salón</option><option>Terraza</option><option>Barra</option></select>
      </label>
      <label class="flex flex-col gap-2 text-sm font-semibold text-texto-3">Forma
        <select v-model="form.forma" :class="campo">
          <option value="cuadrada">Cuadrada</option>
          <option value="rectangular">Rectangular</option>
          <option value="redonda">Redonda</option>
        </select>
      </label>
      <label class="flex cursor-pointer items-center gap-3 text-sm"><input v-model="form.activa" type="checkbox" class="size-5 accent-brasa"> Mesa activa (visible en el plano y en la web)</label>
      <div class="flex gap-2">
        <button type="submit" :disabled="pos.ocupado" class="min-h-12 flex-1 cursor-pointer rounded-full bg-brasa font-bold text-white hover:bg-brasa-oscuro disabled:opacity-50">Guardar mesa</button>
        <button v-if="editando || movil" type="button" :disabled="pos.ocupado" class="min-h-12 cursor-pointer rounded-full border border-linea-2 px-5 font-semibold" @click="cerrar">Cancelar</button>
      </div>
    </form>
    </component>
  </section>
</template>
