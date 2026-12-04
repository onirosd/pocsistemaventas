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
const movil = ref(false)
const mesaPrevia = ref<number | null>(null)
const paso = ref(1)
const encabezado = ref<HTMLElement | null>(null)
const dialogoSalida = ref<HTMLDialogElement | null>(null)
let resolverSalida: ((salir: boolean) => void) | undefined
const pasos = ['Mesa', 'Día y hora', 'Personas', 'Tus datos']
const turnosMesa = ref<number[]>([])
const consultandoTurnos = ref(false)
let actualizarPantalla: (() => void) | undefined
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
const seleccionada = computed(() => segundos.value && retencion.value?.fecha ? retencion.value.mesa : null)
const cuentaAtras = computed(() => `${Math.floor(segundos.value / 60)}:${String(segundos.value % 60).padStart(2, '0')}`)
const mesaElegida = computed(() => store.mesas.find(m => m.numero === (movil.value ? mesaPrevia.value : seleccionada.value)))
const maxPersonas = computed(() => mesaElegida.value?.capacidad ?? Math.max(2, ...store.mesas.map(mesa => mesa.capacidad)))
const horasParaElegir = computed(() => movil.value && paso.value === 2
  ? horasDisponibles.value.filter(h => turnosMesa.value.includes(Date.parse(instante(dia.value, h))))
  : horasDisponibles.value)
const claveTurnos = computed(() => movil.value && paso.value === 2 && retencion.value
  ? [mesaPrevia.value, dia.value, ...horasDisponibles.value].join('|') : '')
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
  const media = window.matchMedia('(max-width: 1023px)')
  const cambiar = () => {
    movil.value = media.matches
    if (movil.value && seleccionada.value !== null) {
      mesaPrevia.value = seleccionada.value
      paso.value = 4
    }
  }
  cambiar()
  media.addEventListener('change', cambiar)
  actualizarPantalla = () => media.removeEventListener('change', cambiar)
  dia.value = dias.value[0]?.valor ?? ''
  timer = setInterval(() => { reloj.value = Date.now() }, 500)
})
function avisarCierre(evento: BeforeUnloadEvent) {
  evento.preventDefault()
  evento.returnValue = true
}
function liberarAlSalir() {
  const actual = retencion.value
  if (!actual || !segundos.value) return
  retencion.value = null
  mesaPrevia.value = null
  paso.value = 1
  void store.cancelarAlSalir(actual).catch(() => {})
}
watch(() => segundos.value > 0, activa => {
  if (activa) {
    window.addEventListener('beforeunload', avisarCierre)
    window.addEventListener('pagehide', liberarAlSalir)
  } else {
    window.removeEventListener('beforeunload', avisarCierre)
    window.removeEventListener('pagehide', liberarAlSalir)
  }
})
onBeforeUnmount(() => {
  window.removeEventListener('beforeunload', avisarCierre)
  window.removeEventListener('pagehide', liberarAlSalir)
  actualizarPantalla?.()
  if (timer) clearInterval(timer)
  if (retencion.value && segundos.value && !enviando.value) void store.cancelar(retencion.value).catch(() => {})
  store.usarHorario(null)
})
onBeforeRouteLeave(async () => {
  if (!retencion.value || !segundos.value) return true
  if (enviando.value || resolverSalida) return false
  const salir = await new Promise<boolean>(resolve => {
    resolverSalida = resolve
    dialogoSalida.value?.showModal()
  })
  if (!salir) return false
  await cancelarSeleccion()
  return true
})

function responderSalida(salir: boolean) {
  dialogoSalida.value?.close()
  const resolver = resolverSalida
  resolverSalida = undefined
  resolver?.(salir)
}
watch(horasParaElegir, disponibles => {
  if ((!retencion.value || (movil.value && paso.value === 2)) && !disponibles.includes(hora.value)) {
    hora.value = movil.value ? '' : disponibles[0] ?? ''
  }
})
watch([inicio, movil], ([valor, estrecha]) => {
  if (import.meta.client) store.usarHorario(estrecha ? null : valor || null)
})
watch([claveTurnos, () => store.mesas], async ([clave], [anterior], limpiar) => {
  if (clave !== anterior) turnosMesa.value = []
  if (!clave || !retencion.value) {
    consultandoTurnos.value = false
    return
  }
  let vigente = true
  limpiar(() => { vigente = false })
  consultandoTurnos.value = true
  try {
    const turnos = await store.turnos(retencion.value, horasDisponibles.value.map(h => instante(dia.value, h)))
    if (vigente) turnosMesa.value = turnos.map(t => Date.parse(t))
  } catch (e) {
    if (vigente) {
      turnosMesa.value = []
      error.value = (e as Error).message
    }
  } finally { if (vigente) consultandoTurnos.value = false }
})

async function elegirMesa(mesa: number) {
  if (!movil.value) return seleccionar(mesa)
  if (enviando.value || retencion.value) return
  enviando.value = true
  error.value = null
  try {
    retencion.value = await store.retener(mesa, null)
    mesaPrevia.value = mesa
    personas.value = Math.min(personas.value, maxPersonas.value)
    hora.value = ''
    paso.value = 2
  } catch (e) { error.value = (e as Error).message }
  finally { enviando.value = false; void store.actualizar() }
}
watch([segundos, enviando], ([actual, ocupado]) => {
  if (actual === 0 && retencion.value && !ocupado) {
    retencion.value = null
    mesaPrevia.value = null
    paso.value = 1
    error.value = 'Tu selección venció. Elige la mesa nuevamente.'
    void store.actualizar()
  }
})
watch(paso, async () => {
  if (!movil.value) return
  await nextTick()
  encabezado.value?.focus({ preventScroll: true })
  encabezado.value?.scrollIntoView({ block: 'center' })
})

async function fijarTurno() {
  if (!retencion.value || !inicio.value || !horasParaElegir.value.includes(hora.value) || enviando.value) return
  enviando.value = true
  error.value = null
  try {
    retencion.value = await store.retener(retencion.value.mesa, inicio.value, retencion.value)
    paso.value = 3
  } catch (e) {
    error.value = (e as Error).message
    void store.actualizar()
  } finally { enviando.value = false }
}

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
    mesaPrevia.value = null
    paso.value = 1
  } catch (e) { error.value = (e as Error).message }
  finally { enviando.value = false; void store.actualizar() }
}

async function confirmar() {
  if ((movil.value && paso.value !== 4) || falta.value || !retencion.value?.fecha || enviando.value) return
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
  mesaPrevia.value = null
  paso.value = 1
  datos.value = { nombre: '', telefono: '', email: '', observaciones: '', privacidad: false }
}
</script>

<template>
  <main class="mx-auto max-w-[1240px] px-4 pt-5 pb-24 md:px-8 md:pt-10">
    <dialog ref="dialogoSalida" aria-labelledby="titulo-salida"
      class="fixed inset-0 m-auto w-[calc(100%-2rem)] max-w-sm rounded-2xl border border-linea bg-tarjeta p-5 text-crema backdrop:bg-black/70"
      @cancel.prevent="responderSalida(false)">
      <h2 id="titulo-salida" class="text-xl font-bold">¿Estás seguro de que deseas salir?</h2>
      <p class="mt-2 text-sm text-texto-2">Tu reserva se cancelará y la mesa volverá a estar disponible.</p>
      <div class="mt-5 flex flex-wrap gap-3">
        <button type="button" class="min-h-11 flex-1 rounded-full border border-linea-2 px-4 font-semibold" autofocus
          @click="responderSalida(false)">Seguir reservando</button>
        <button type="button" class="min-h-11 flex-1 rounded-full bg-brasa px-4 font-semibold text-white"
          @click="responderSalida(true)">Salir y cancelar</button>
      </div>
    </dialog>
    <NuxtLink to="/" class="inline-block py-2 text-[15px] text-nav no-underline hover:text-brasa-claro">← Volver al inicio</NuxtLink>

    <ReservasConfirmacionReserva v-if="confirmada" v-bind="confirmada" @otra="otra" />

    <template v-else>
      <h1 class="mt-4 mb-2 font-display text-[clamp(44px,6vw,68px)] leading-none font-bold uppercase">Reserva tu mesa</h1>
      <p class="mb-5 max-w-[680px] text-base md:mb-10 md:text-lg text-texto-2">
        <span class="lg:hidden">Elige una mesa y consulta sus horarios. </span><span class="hidden lg:inline">Elige fecha, hora y personas, y escoge tu mesa en el plano. </span> Cada reserva dura una hora y requiere al menos una hora de anticipación. Los horarios son de Madrid.
      </p>

      <div v-if="movil" class="sticky top-0 z-30 mb-4 rounded-xl border border-linea bg-noche px-4 py-3">
        <p class="text-sm font-bold text-crema">Paso {{ paso }} de 4 · {{ pasos[paso - 1] }}</p>
        <p v-if="segundos" class="mt-1 text-sm font-semibold text-oro" role="timer">
          Mesa {{ mesaPrevia }} apartada · <span class="tabular-nums">{{ cuentaAtras }}</span> para confirmar
        </p>
        <p v-else class="mt-1 text-xs text-texto-3">El reloj empieza al elegir la mesa.</p>
      </div>
      <h2 v-if="movil" ref="encabezado" tabindex="-1" class="sr-only">{{ pasos[paso - 1] }}</h2>
      <p v-if="movil && (error || store.errorPlano)" role="alert" class="mb-4 rounded-xl bg-ocupada-bg px-4 py-3 text-sm text-ocupada-tx">{{ error || store.errorPlano }}</p>

      <div class="flex flex-wrap items-start gap-4 lg:gap-8">
        <div v-if="!movil || paso === 1" class="w-full min-w-0 lg:sticky lg:top-28 lg:order-last lg:flex-[2_1_560px]">
        <div v-if="!movil && segundos" class="mb-4 flex flex-wrap items-center justify-between gap-2 rounded-2xl border border-linea bg-tarjeta px-4 py-2">
          <p class="text-sm font-semibold text-oro" role="timer">
            Mesa {{ retencion?.mesa }} apartada · <span class="tabular-nums">{{ cuentaAtras }}</span> para confirmar
          </p>
          <button type="button" class="min-h-11 rounded-full border border-linea-2 px-4 text-sm text-texto-2" :disabled="enviando" @click="cancelarSeleccion">Cancelar selección</button>
        </div>
        <p v-if="!movil && (error || store.errorPlano)" role="alert" class="mb-4 rounded-xl bg-ocupada-bg px-4 py-3 text-sm text-ocupada-tx">{{ error || store.errorPlano }}</p>
        <ClientOnly>
          <ReservasPlanoMesas :mesas="store.mesas" :personas="personas" :seleccionada="movil ? mesaPrevia : seleccionada" :explorar="movil" :conectado="store.conectado" :bloqueado="enviando || !store.conectado || (!movil && (store.cargando || !inicio || !horasDisponibles.includes(hora)))" @seleccionar="elegirMesa" />
          <template #fallback>
            <div class="flex min-h-52 lg:min-h-[420px] items-center justify-center rounded-3xl border border-linea bg-noche-2 text-texto-3">
              Cargando el salón…
            </div>
          </template>
        </ClientOnly>
        </div>
        <form v-if="!movil || paso > 1" class="min-w-0 flex flex-[1_1_380px] flex-col gap-5 rounded-3xl border border-linea bg-tarjeta p-4 sm:p-8 lg:gap-8" @submit.prevent="confirmar">
          <ReservasSelectorReserva v-if="!movil || paso < 4" v-model:dia="dia" v-model:hora="hora" v-model:personas="personas"
            :dias="dias" :horas-disponibles="horasParaElegir" :consultando="consultandoTurnos" :max-personas="maxPersonas"
            :seccion="movil ? (paso === 2 ? 'horario' : 'personas') : undefined"
            :bloqueado="enviando || !store.conectado" :horario-bloqueado="!movil && !!seleccionada" :mesa-asignada="!!mesaElegida" />
          <div v-if="movil && paso === 2">
            <button type="button" class="min-h-11 w-full rounded-full bg-brasa px-4 font-bold text-white disabled:opacity-50"
              :disabled="consultandoTurnos || enviando || !segundos || !store.conectado || !horasParaElegir.includes(hora)"
              @click="fijarTurno">
              Continuar a personas
            </button>
          </div>
          <button v-if="movil && paso === 3" type="button" class="min-h-11 w-full rounded-full bg-brasa px-4 font-bold text-white"
            :disabled="!seleccionada || enviando" @click="paso = 4">Continuar a tus datos</button>
          <div v-if="!movil || paso === 4" :class="!movil && 'border-t border-linea pt-6'">
            <ReservasDatosCliente v-model="datos" :enviando="enviando" />
          </div>
          <div v-if="!movil || paso === 4" class="border-t border-linea pt-6">
            <p class="mb-1.5 text-sm text-texto-3">Tu reserva</p>
            <p class="mb-5 text-[17px] leading-normal">{{ resumen }}</p>
            <button
              type="submit"
              class="w-full rounded-full py-4.5 text-[17px] font-bold transition"
              :class="!falta ? 'cursor-pointer bg-brasa text-white hover:-translate-y-0.5 hover:bg-brasa-oscuro hover:shadow-[0_12px_32px_rgba(212,42,36,.45)]' : 'cursor-not-allowed bg-linea text-texto-3'"
              :disabled="!!falta || enviando"
            >
              {{ enviando ? 'Reservando…' : falta ?? 'Confirmar reserva' }}
            </button>
          </div>
          <div v-if="movil" class="flex flex-wrap justify-between gap-2 text-sm text-texto-2">
            <button v-if="paso > 2" type="button" class="min-h-11 px-2" :disabled="enviando" @click="paso--">Atrás</button>
            <button type="button" class="min-h-11 px-2" :disabled="enviando" @click="cancelarSeleccion">Cambiar mesa</button>
          </div>
        </form>


      </div>
    </template>
  </main>
</template>
