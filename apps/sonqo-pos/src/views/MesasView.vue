<script setup lang="ts">
import { ref } from 'vue'
import { usePos, type Mesa, type FormaMesa } from '@/stores/pos'
import { ESTADOS } from '@/lib/estados'

const pos = usePos()
const vacia = () => ({ numero: (Math.max(0, ...pos.mesas.map((m) => m.numero)) + 1), capacidad: 4, zona: 'Salón', forma: 'cuadrada' as FormaMesa, activa: true })
const form = ref(vacia())
const editando = ref(false)
const error = ref('')

function editar(m: Mesa) {
  form.value = { numero: m.numero, capacidad: m.capacidad, zona: m.zona, forma: m.forma, activa: m.activa }
  editando.value = true
  error.value = ''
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
  if (await pos.guardarMesa({ ...form.value })) nueva()
}
const campo = 'min-h-12 rounded-xl border border-linea-2 bg-noche px-4 text-base text-crema focus:border-brasa-claro focus:outline-none'
</script>

<template>
  <section class="mx-auto grid w-full max-w-[1200px] gap-6 px-5 py-6 md:px-8 lg:grid-cols-[1.5fr_1fr]">
    <div class="rounded-3xl border border-linea bg-tarjeta p-6">
      <h2 class="mb-4 font-display text-2xl uppercase">Mesas del salón</h2>
      <ul class="divide-y divide-linea">
        <li v-for="m in pos.mesas" :key="m.numero" class="flex items-center gap-4 py-3" :class="!m.activa && 'opacity-50'">
          <span class="flex size-12 items-center justify-center border-2 font-display text-xl" :class="[ESTADOS[m.estado].tarjeta, m.forma === 'redonda' ? 'rounded-full' : m.forma === 'rectangular' ? 'w-16 rounded-lg' : 'rounded-lg']">{{ m.numero }}</span>
          <div class="flex-1">
            <p class="font-semibold">Mesa {{ m.numero }} <span class="font-normal text-texto-3">· {{ m.zona }}</span></p>
            <p class="text-sm text-texto-3">{{ m.capacidad }} asientos · {{ m.forma }} · {{ m.activa ? ESTADOS[m.estado].label : 'Inactiva' }}</p>
          </div>
          <button type="button" class="min-h-10 cursor-pointer rounded-full border border-linea-2 px-4 text-sm font-semibold hover:border-brasa-claro" @click="editar(m)">Editar</button>
        </li>
      </ul>
    </div>

    <form class="flex h-fit flex-col gap-4 rounded-3xl border border-linea bg-tarjeta p-6 lg:sticky lg:top-24" @submit.prevent="guardar">
      <h2 class="font-display text-2xl uppercase">{{ editando ? `Editar mesa ${form.numero}` : 'Nueva mesa' }}</h2>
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
        <button type="submit" class="min-h-12 flex-1 cursor-pointer rounded-full bg-brasa font-bold text-white hover:bg-brasa-oscuro">Guardar mesa</button>
        <button v-if="editando" type="button" class="min-h-12 cursor-pointer rounded-full border border-linea-2 px-5 font-semibold" @click="nueva">Cancelar</button>
      </div>
    </form>
  </section>
</template>
