<script setup lang="ts">
import type { Datos } from '~/components/reservas/DatosCliente.vue'
import { horarios } from '~/data/carta'
import type { Retencion } from '~/services/mesasService'

useSeoMeta({ title: 'Reserva tu mesa · Sonqo Madrid', description: 'Elige fecha, hora y tu mesa en el plano del salón en tiempo real.' })

const store = useMesasStore()
const zona = 'Europe/Madrid'
const fechaMadrid = new Intl.DateTimeFormat('sv-SE', { timeZone: zona, dateStyle: 'short' })
const diaMadrid = new Intl.DateTimeFormat('es-ES', { timeZone: zona, weekday: 'short', day: 'numeric' })
const resumenMadrid = new Intl.DateTimeFormat('es-ES', { timeZone: zona, dateStyle: 'long' })
const offsetMadrid = new Intl.DateTimeFormat('en-GB', { timeZone: zona, timeZoneName: 'longOffset' })
const reloj = ref(Date.now())
const ahora = computed(() => reloj.value + store.desfase)
const hoy = computed(() => fechaMadrid.format(ahora.value))
const dias = computed(() => Array.from({ length: 7 }, (_, i) => {
  const fecha = Date.parse(hoy.value + 'T12:00:00Z') + i * 86400000
  const partes = diaMadrid.formatToParts(fecha)
  const nombre = partes.find(p => p.type === 'weekday')?.value ?? ''
  return { valor: fechaMadrid.format(fecha), titulo: i === 0 ? 'Hoy' : i === 1 ? 'Mañana' : nombre, sub: partes.find(p => p.type === 'day')?.value ?? '' }
}))
const dia = ref('')
const hora = ref('')
const personas = ref(2)
const datos = ref<Datos>({ nombre: '', telefono: '', email: '', observaciones: '', privacidad: false })
const retencion = ref<Retencion | null>(null)
const confirmada = ref<{ mesa: number; codigo: string; resumen: string; nombre: string } | null>(null)
const enviando = ref(false)
const error = ref<string | null>(null)
let timer: ReturnType<typeof setInterval> | undefined
let intento: { clave: string; id: string } | null = null

function instante(fecha: string, horaLocal: string) {
  // Las horas ofrecidas son de tarde/noche, fuera de la hora ambigua del cambio estacional.
  const valorUtc = Date.parse(`${fecha}T${horaLocal}:00Z`)
  const offset = offsetMadrid.formatToParts(valorUtc).find(p => p.type === 'timeZoneName')?.value.replace('GMT', '') || '+00:00'
  return new Date(`${fecha}T${horaLocal}:00${offset}`).toISOString()
}

const horasDisponibles = computed(() => {
  if (!dia.value) return []
  const diaSemana = new Date(dia.value + 'T12:00:00Z').getUTCDay()
  const horario = horarios.find(d => d.day === diaSemana)!
  // La reserva dura una hora y debe terminar antes del cierre.
  const ultima = (horario.cierra - 1) * 60
  const primera = Math.max(13, horario.abre) * 60
  return Array.from({ length: (ultima - primera) / 30 + 1 }, (_, i) => {
    const minutos = primera + i * 30
    return `${Math.floor(minutos / 60)}:${minutos % 60 === 0 ? '00' : '30'}`
  }).filter(h => Date.parse(instante(dia.value, h)) >= ahora.value + 3600000)
})
const inicio = computed(() => dia.value && hora.value ? instante(dia.value, hora.value) : '')

const segundos = computed(() => retencion.value
  ? Math.max(0, Math.ceil((Date.parse(retencion.value.vence) - ahora.value) / 1000)) : 0)
const seleccionada = computed(() => segundos.value ? retencion.value?.mesa ?? null : null)
const maxPersonas = computed(() => Math.max(2, ...store.mesas.map(mesa => mesa.capacidad)))
const resumen = computed(() => inicio.value
  ? `${resumenMadrid.format(new Date(inicio.value))} · ${hora.value} · ${personas.value} ${personas.value === 1 ? 'persona' : 'personas'}`
    + (seleccionada.value ? ` · Mesa ${seleccionada.value}` : '')
  : '')
const falta = computed(() => {
  if (!horasDisponibles.value.includes(hora.value)) return 'Elige un turno con una hora de anticipación'
  if (!store.conectado || store.cargando) return 'Consultando disponibilidad'
  if (!seleccionada.value) return 'Elige una mesa en el plano'
  if (!datos.value.nombre) return 'Escribe tu nombre'
  if (datos.value.telefono.replace(/\D/g, '').length < 9) return 'Escribe un teléfono válido'
  if (!datos.value.privacidad) return 'Acepta el uso de los datos para esta demo'
  return null
})

onMounted(() => {
  dia.value = dias.value[0]?.valor ?? ''
  timer = setInterval(() => { reloj.value = Date.now() }, 500)
})
onBeforeUnmount(() => {
  if (timer) clearInterval(timer)
  if (retencion.value && segundos.value && !enviando.value) void store.cancelar(retencion.value).catch(() => {})
  store.usarHorario(null)
})
watch(horasDisponibles, disponibles => {
  if (!retencion.value && !disponibles.includes(hora.value)) hora.value = disponibles[0] ?? ''
})
watch(inicio, valor => { if (import.meta.client) store.usarHorario(valor || null) })
watch(segundos, (actual, anterior) => {
  if (actual === 0 && anterior > 0 && retencion.value && !enviando.value) {
    retencion.value = null
    error.value = 'Tu selección venció. Elige la mesa nuevamente.'
    void store.actualizar()
  }
})

async function seleccionar(mesa: number) {
  if (!inicio.value || !horasDisponibles.value.includes(hora.value) || enviando.value || !store.conectado || store.cargando || seleccionada.value === mesa) return
  enviando.value = true
  error.value = null
  try {
    if (retencion.value) await store.cancelar(retencion.value)
    retencion.value = null
    intento = null
    retencion.value = await store.retener(mesa, inicio.value)
  } catch (e) { error.value = (e as Error).message }
  finally { enviando.value = false; void store.actualizar() }
}

async function cancelarSeleccion() {
  if (!retencion.value || enviando.value) return
  enviando.value = true
  try {
    await store.cancelar(retencion.value)
    retencion.value = null
    intento = null
    error.value = null
  } catch (e) { error.value = (e as Error).message }
  finally { enviando.value = false; void store.actualizar() }
}

async function confirmar() {
  if (falta.value || !retencion.value || enviando.value) return
  enviando.value = true
  error.value = null
  const mesa = retencion.value
  const detalle = resumen.value
  const { nombre, telefono, email: correo, observaciones } = datos.value
  const contacto = { nombre, telefono, correo, observaciones }
  const clave = JSON.stringify([mesa, personas.value, contacto])
  if (intento?.clave !== clave) intento = { clave, id: crypto.randomUUID() }
  try {
    const codigo = await store.reservar(mesa, personas.value, contacto, intento.id)
    confirmada.value = { mesa: mesa.mesa, codigo, resumen: detalle, nombre }
    retencion.value = null
    intento = null
  } catch (e) { error.value = (e as Error).message }
  finally { enviando.value = false; void store.actualizar() }
}

function otra() {
  confirmada.value = null
  datos.value = { nombre: '', telefono: '', email: '', observaciones: '', privacidad: false }
}
</script>

<template>
  <main class="mx-auto max-w-[1240px] px-6 pt-10 pb-24 md:px-8">
    <NuxtLink to="/" class="inline-block py-2 text-[15px] text-nav no-underline hover:text-brasa-claro">← Volver al inicio</NuxtLink>

    <ReservasConfirmacionReserva v-if="confirmada" v-bind="confirmada" @otra="otra" />

    <template v-else>
      <h1 class="mt-4 mb-2 font-display text-[clamp(44px,6vw,68px)] leading-none font-bold uppercase">Reserva tu mesa</h1>
      <p class="mb-10 max-w-[680px] text-lg text-texto-2">
        Elige fecha, hora y personas, y escoge tu mesa en el plano. Cada reserva dura una hora y requiere al menos una hora de anticipación. Los horarios son de Madrid.
      </p>

      <div class="flex flex-wrap items-start gap-8">
        <form class="min-w-0 flex flex-[1_1_380px] flex-col gap-8 rounded-3xl border border-linea bg-tarjeta p-6 sm:p-8" @submit.prevent="confirmar">
          <ReservasSelectorReserva v-model:dia="dia" v-model:hora="hora" v-model:personas="personas" :dias="dias" :horas-disponibles="horasDisponibles" :max-personas="maxPersonas" :bloqueado="enviando || !!seleccionada || !store.conectado" />
          <div class="border-t border-linea pt-6">
            <ReservasDatosCliente v-model="datos" :enviando="enviando" />
          </div>
          <div class="border-t border-linea pt-6">
            <p class="mb-1.5 text-sm text-texto-3">Tu reserva</p>
            <p class="mb-5 text-[17px] leading-normal">{{ resumen }}</p>
            <p v-if="segundos" class="mb-3 text-sm text-oro">Tiempo para confirmar {{ segundos }} s</p>
            <p v-if="error || store.errorPlano" class="mb-4 rounded-xl bg-ocupada-bg px-4 py-3 text-sm text-ocupada-tx" role="alert">{{ error || store.errorPlano }}</p>
            <button
              type="submit"
              class="w-full rounded-full py-4.5 text-[17px] font-bold transition"
              :class="!falta ? 'cursor-pointer bg-brasa text-white hover:-translate-y-0.5 hover:bg-brasa-oscuro hover:shadow-[0_12px_32px_rgba(212,42,36,.45)]' : 'cursor-not-allowed bg-linea text-texto-3'"
              :disabled="!!falta || enviando"
            >
              {{ enviando ? 'Reservando…' : falta ?? 'Confirmar reserva' }}
            </button>
            <button v-if="seleccionada" type="button" class="mt-3 min-h-11 w-full rounded-full border border-linea-2 text-sm text-texto-2" :disabled="enviando" @click="cancelarSeleccion">Cancelar selección</button>
          </div>
        </form>

        <ClientOnly>
          <ReservasPlanoMesas :mesas="store.mesas" :personas="personas" :seleccionada="seleccionada" :conectado="store.conectado" :bloqueado="enviando || store.cargando || !inicio || !horasDisponibles.includes(hora) || !store.conectado" @seleccionar="seleccionar" />
          <template #fallback>
            <div class="flex min-h-[420px] flex-[2_1_560px] items-center justify-center rounded-3xl border border-linea bg-noche-2 text-texto-3">
              Cargando el salón…
            </div>
          </template>
        </ClientOnly>
      </div>
    </template>
  </main>
</template>
