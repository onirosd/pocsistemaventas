<script setup lang="ts">
export interface Datos { nombre: string; telefono: string; email: string; observaciones: string; privacidad: boolean }
const datos = defineModel<Datos>({ required: true })
defineProps<{ enviando: boolean }>()

const campo = 'w-full font-normal tracking-normal normal-case rounded-xl border border-linea-2 bg-noche px-4 py-3 text-[15px] text-crema placeholder:text-texto-3 focus:border-brasa-claro focus:outline-none'
const etiqueta = 'flex flex-col gap-2 text-[13px] font-semibold tracking-[1px] text-texto-3 uppercase'
</script>

<template>
  <fieldset class="flex min-w-0 flex-col gap-4" :disabled="enviando">
    <label :class="etiqueta">Tu nombre
      <input v-model.trim="datos.nombre" :class="campo" autocomplete="name" maxlength="120" placeholder="Ej: Juan Pérez" required>
    </label>
    <div class="grid grid-cols-[repeat(auto-fit,minmax(180px,1fr))] gap-4">
      <label :class="etiqueta">Teléfono
        <input v-model.trim="datos.telefono" :class="campo" type="tel" autocomplete="tel" maxlength="24" placeholder="Ej: 624 304 957" required>
      </label>
      <label :class="etiqueta">Email
        <input v-model.trim="datos.email" :class="campo" type="email" autocomplete="email" maxlength="254" placeholder="tuemail@ejemplo.com">
      </label>
    </div>
    <label :class="etiqueta">Observaciones (opcional)
      <textarea v-model.trim="datos.observaciones" :class="campo" rows="3" maxlength="500" placeholder="Ej: Necesitamos una trona para un bebé." />
    </label>
    <label class="flex cursor-pointer items-start gap-3 text-sm text-texto-2">
      <input v-model="datos.privacidad" required type="checkbox" class="mt-0.5 size-5 accent-brasa">
      <span>Acepto usar datos de prueba para registrar esta reserva de demostración.</span>
    </label>
  </fieldset>
</template>
