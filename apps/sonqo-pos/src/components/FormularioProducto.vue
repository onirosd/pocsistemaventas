<script setup lang="ts">
import { ref } from 'vue'
import { categorias } from '@/data/catalogo'

export interface BorradorProducto {
  id?: string
  nombre: string
  precio: number
  categoria: string
  disponible: boolean
  foto: string
}

const producto = defineModel<BorradorProducto>({ required: true })
defineProps<{ guardando: boolean; modal?: boolean }>()
defineEmits<{ guardar: []; cancelar: [] }>()
const fotosRotas = ref(new Set<string>())
const campo = 'min-h-12 w-full min-w-0 rounded-xl border border-linea-2 bg-noche px-4 text-base text-crema focus:border-brasa-claro focus:outline-none'
</script>

<template>
  <form class="flex min-h-0 min-w-0 flex-col" :class="modal ? 'max-h-[calc(100dvh-0.75rem)]' : 'gap-4'" @submit.prevent="$emit('guardar')">
    <h2 tabindex="-1" :autofocus="modal" class="shrink-0 font-display text-2xl uppercase outline-none" :class="modal && 'border-b border-linea px-4 py-4'">
      {{ producto.id ? 'Editar producto' : 'Nuevo producto' }}
    </h2>
    <fieldset :disabled="guardando" class="flex min-w-0 flex-col gap-4" :class="modal && 'overflow-y-auto overscroll-contain px-4 py-4'">
      <label class="flex flex-col gap-2 text-sm font-semibold text-texto-3">Nombre del producto
        <input v-model.trim="producto.nombre" required :class="campo">
      </label>
      <label class="flex flex-col gap-2 text-sm font-semibold text-texto-3">Precio (€)
        <input v-model.number="producto.precio" type="number" min="0" step="0.01" required :class="campo">
      </label>
      <label class="flex flex-col gap-2 text-sm font-semibold text-texto-3">Categoría
        <select v-model="producto.categoria" :class="campo"><option v-for="c in categorias" :key="c.id" :value="c.id">{{ c.nombre }}</option></select>
      </label>
      <label class="flex flex-col gap-2 text-sm font-semibold text-texto-3">URL de la imagen
        <input v-model.trim="producto.foto" type="url" pattern="https?://.+" maxlength="2048" placeholder="https://…" :class="campo">
      </label>
      <img v-if="/^https?:\/\//.test(producto.foto) && !fotosRotas.has(producto.foto)" :src="producto.foto"
        alt="Vista previa del producto" class="h-24 w-32 md:h-28 md:w-40 rounded-xl object-cover" @error="fotosRotas.add(producto.foto)">
      <label class="flex cursor-pointer items-center gap-3 text-sm"><input v-model="producto.disponible" type="checkbox" class="size-5 accent-brasa"> Disponible en la carta</label>
    </fieldset>
    <div class="flex shrink-0 gap-2" :class="modal && 'border-t border-linea px-4 pt-3 pb-[max(1rem,env(safe-area-inset-bottom))]'">
      <button type="submit" :disabled="guardando" class="min-h-12 min-w-0 flex-1 rounded-full bg-brasa px-3 font-bold text-white disabled:opacity-50">
        {{ guardando ? 'Guardando…' : 'Guardar producto' }}
      </button>
      <button v-if="modal || producto.id" type="button" :disabled="guardando" class="min-h-12 shrink-0 rounded-full border border-linea-2 px-4 font-semibold" @click="$emit('cancelar')">
        Cancelar
      </button>
    </div>
  </form>
</template>
