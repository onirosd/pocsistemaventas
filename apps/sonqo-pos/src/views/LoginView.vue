<script setup lang="ts">
import { ref } from 'vue'
import { usePos } from '@/stores/pos'

const pos = usePos()
const email = ref('personal@restaurante.test')
const password = ref('')
const cargando = ref(false)
const error = ref('')

async function entrar() {
  error.value = ''
  if (!email.value || !password.value) {
    error.value = 'Escribe tu correo y contraseña.'
    return
  }
  cargando.value = true
  try { await pos.login(email.value, password.value) }
  catch (e) { error.value = e instanceof Error ? e.message : 'No se pudo iniciar sesión.' }
  finally { cargando.value = false }
}
</script>

<template>
  <main class="relative flex min-h-dvh items-center justify-center overflow-hidden px-4 py-4 md:px-5 md:py-10">
    <div class="pointer-events-none absolute -top-40 -right-40 size-[620px] rounded-full bg-[radial-gradient(circle,rgba(212,42,36,.28)_0%,rgba(212,42,36,0)_65%)]" aria-hidden="true" />
    <div class="relative grid w-full max-w-[960px] overflow-hidden rounded-[28px] border border-linea bg-tarjeta shadow-[0_40px_120px_rgba(0,0,0,.55)] md:grid-cols-2">
      <section class="flex flex-col justify-between gap-4 bg-noche-2 p-5 md:gap-10 md:p-10">
        <img src="/logo-sonqo-fondo-oscuro.png" alt="Sonqo Grilled Chickens" class="h-14 w-auto self-start md:h-24">
        <div>
          <p class="mb-3 text-[13px] font-semibold tracking-[3px] text-brasa-claro uppercase">Punto de venta</p>
          <h1 class="font-display text-3xl leading-none font-bold uppercase md:text-5xl">Acceso del personal</h1>
          <p class="mt-4 hidden max-w-sm leading-relaxed text-texto-2 md:block">Gestiona el salón, los pedidos y el cierre de cuentas. Las reservas de la web llegan aquí en tiempo real.</p>
        </div>
      </section>
      <form class="flex min-w-0 flex-col justify-center gap-4 p-5 md:gap-5 md:p-10" @submit.prevent="entrar">
        <h2 class="font-display text-2xl font-semibold uppercase md:text-3xl">Iniciar sesión</h2>
        <p v-if="error" class="rounded-xl bg-ocupada-bg px-4 py-3 text-sm text-ocupada-tx" role="alert">{{ error }}</p>
        <label class="flex flex-col gap-2 text-[13px] font-semibold tracking-wider text-texto-3 uppercase">Correo
          <input v-model.trim="email" type="email" autocomplete="username" class="rounded-xl border border-linea-2 bg-noche px-4 py-3.5 text-base font-normal tracking-normal text-crema normal-case focus:border-brasa-claro focus:outline-none">
        </label>
        <label class="flex flex-col gap-2 text-[13px] font-semibold tracking-wider text-texto-3 uppercase">Contraseña
          <input v-model="password" type="password" autocomplete="current-password" class="rounded-xl border border-linea-2 bg-noche px-4 py-3.5 text-base font-normal tracking-normal text-crema normal-case focus:border-brasa-claro focus:outline-none">
        </label>
        <button type="submit" :disabled="cargando" class="mt-2 min-h-14 cursor-pointer rounded-full bg-brasa text-lg font-bold text-white transition hover:bg-brasa-oscuro disabled:opacity-60">
          {{ cargando ? 'Entrando…' : 'Entrar' }}
        </button>
      </form>
    </div>
  </main>
</template>
