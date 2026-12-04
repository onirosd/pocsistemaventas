<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { usePos, type Mesa, type MetodoPago } from '@/stores/pos'
import { ESTADOS } from '@/lib/estados'
import { dinero, transcurrido } from '@/lib/formato'
import Icono from './Icono.vue'
import CobroModal from './CobroModal.vue'

const props = defineProps<{ mesa: Mesa; modoCarta: boolean }>()
const emit = defineEmits<{ cerrar: []; carta: [] }>()
const pos = usePos()

const e = computed(() => ESTADOS[props.mesa.estado])
const items = computed(() => pos.pedidos[props.mesa.numero] ?? [])
const total = computed(() => pos.totalMesa(props.mesa.numero))

// Abrir mesa
const comensales = ref(2)
const confirmacion = ref<'forzar' | 'ausente' | null>(null)

async function confirmarAccion() {
  const exito = confirmacion.value === 'forzar'
    ? await pos.abrirMesa(props.mesa.numero, comensales.value, true)
    : await pos.liberar(props.mesa.numero)
  if (exito) confirmacion.value = null
}

// Notas por línea
const editandoNota = ref<number | null>(null)
const textoNota = ref('')
function editarNota(i: number) {
  editandoNota.value = i
  textoNota.value = items.value[i]?.nota ?? ''
}
async function guardarNota() {
  if (editandoNota.value !== null && await pos.anotar(props.mesa.numero, editandoNota.value, textoNota.value.trim())) editandoNota.value = null
}

// Cobro
const metodo = ref<MetodoPago>('tarjeta')
const dividiendoCuenta = ref(false)
const recibido = ref<number | null>(null)
const cambio = computed(() => (recibido.value ?? 0) - total.value)
const rapidos = computed(() => {
  const t = total.value
  return [...new Set([Math.ceil(t), Math.ceil(t / 10) * 10, Math.ceil(t / 50) * 50, 100].filter((v) => v >= t))].slice(0, 4)
})
const puedeCobrar = computed(() => items.value.length > 0 && (metodo.value !== 'efectivo' || cambio.value >= 0))
const metodos: { id: MetodoPago; label: string; icono: 'tarjeta' | 'efectivo' | 'movil' }[] = [
  { id: 'tarjeta', label: 'Tarjeta', icono: 'tarjeta' },
  { id: 'efectivo', label: 'Efectivo', icono: 'efectivo' },
  { id: 'bizum', label: 'Bizum', icono: 'movil' },
]

// Al cambiar de mesa se reinicia el estado local del panel
watch(() => props.mesa.numero, () => {
  comensales.value = Math.min(2, props.mesa.capacidad)
  metodo.value = 'tarjeta'
  recibido.value = null
  dividiendoCuenta.value = false
  editandoNota.value = null
  confirmacion.value = null
}, { immediate: true })

watch(() => props.mesa.reserva?.id, () => { confirmacion.value = null })

function cobrar() {
  if (!puedeCobrar.value) return
  pos.cobrar(props.mesa.numero, metodo.value)
}
</script>

<template>
  <div class="flex h-full max-h-[inherit] flex-col">
    <!-- Cabecera -->
    <div class="flex items-start justify-between gap-3 border-b border-linea px-6 py-5">
      <div>
        <div class="flex items-center gap-3">
          <h2 class="font-display text-4xl leading-none font-bold uppercase">Mesa {{ mesa.numero }}</h2>
          <span class="rounded-full px-3 py-1 text-xs font-bold tracking-wider uppercase" :class="e.chip">{{ e.label }}</span>
        </div>
        <p class="mt-2 flex flex-wrap items-center gap-x-3 gap-y-1 text-sm text-texto-3">
          <span>{{ mesa.zona }}</span>
          <span class="flex items-center gap-1"><Icono nombre="personas" :size="14" />{{ mesa.comensales ? `${mesa.comensales} de ` : 'Hasta ' }}{{ mesa.capacidad }}</span>
          <span v-if="mesa.abiertaEn" class="flex items-center gap-1"><Icono nombre="reloj" :size="14" />{{ transcurrido(mesa.abiertaEn, pos.ahora) }}</span>
        </p>
      </div>
      <button type="button" class="flex size-11 shrink-0 cursor-pointer items-center justify-center rounded-full border border-linea text-texto-2 hover:text-crema" aria-label="Cerrar detalle" @click="emit('cerrar')">
        <Icono nombre="cerrar" :size="18" />
      </button>
    </div>

    <div class="scroll-fino flex-1 overflow-y-auto px-6 py-5">
      <section v-if="confirmacion" class="mb-5 rounded-2xl border border-ocupada-bd bg-ocupada-bg px-4 py-4" aria-label="Confirmación de cancelación">
        <p class="text-sm text-ocupada-tx">{{ confirmacion === 'forzar'
          ? `La reserva de las ${mesa.reserva?.hora} se cancelará y la apertura quedará registrada a tu nombre.`
          : 'La reserva se marcará como ausente y la mesa volverá a estar disponible.' }}</p>
        <div class="mt-3 flex flex-wrap gap-2">
          <button type="button" class="min-h-11 rounded-full border border-linea-2 px-4" @click="confirmacion = null">Volver</button>
          <button type="button" class="min-h-11 rounded-full bg-brasa px-4 font-bold text-white" :disabled="pos.ocupado" @click="confirmarAccion">
            {{ confirmacion === 'forzar' ? 'Cancelar reserva y abrir' : 'Confirmar ausencia' }}
          </button>
        </div>
      </section>
      <!-- LIBRE / EN SELECCIÓN -->
      <div v-if="mesa.estado === 'libre' || mesa.estado === 'seleccion'" class="flex flex-col gap-6 animate-entrar">
        <p v-if="mesa.estado === 'seleccion'" class="rounded-2xl border border-seleccion-bd bg-seleccion-bg px-4 py-3 text-sm text-seleccion-tx">
          Un cliente está eligiendo esta mesa. Espera a que termine la selección.
        </p>
        <p v-if="mesa.estado === 'libre' && mesa.reserva" class="rounded-2xl border border-reservada-bd bg-reservada-bg px-4 py-3 text-sm text-reservada-tx">
          Reserva a las {{ mesa.reserva.hora }}.
          {{ mesa.reservaBloquea ? 'La mesa está protegida para esa reserva.' : 'Puedes abrir la mesa. Ten en cuenta la hora de la reserva.' }}
        </p>
        <div>
          <p class="mb-3 text-[13px] font-semibold tracking-[2px] text-texto-3 uppercase">Comensales</p>
          <div class="grid grid-cols-4 gap-2">
            <button
              v-for="n in mesa.capacidad" :key="n" type="button"
              class="min-h-14 cursor-pointer rounded-2xl border font-display text-2xl transition-colors"
              :class="comensales === n ? 'border-brasa bg-brasa text-white' : 'border-linea-2 text-crema hover:border-brasa-claro'"
              :aria-pressed="comensales === n" @click="comensales = n"
            >{{ n }}</button>
          </div>
        </div>
      </div>

      <!-- RESERVADA -->
      <div v-else-if="mesa.estado === 'reservada' && mesa.reserva" class="flex flex-col gap-4 animate-entrar">
        <div class="rounded-2xl border border-reservada-bd bg-reservada-bg p-5 text-reservada-tx">
          <p class="flex items-center gap-2 text-xs font-bold tracking-[2px] uppercase"><Icono nombre="calendario" :size="14" />Reserva {{ mesa.reserva.origen === 'web' ? 'desde la web' : 'por teléfono' }}</p>
          <p class="mt-3 font-display text-3xl text-crema">{{ mesa.reserva.nombre }}</p>
          <p class="mt-1 text-lg">{{ mesa.reserva.hora }} · {{ mesa.reserva.personas }} personas</p>
          <p v-if="mesa.reserva.telefono" class="mt-1 text-sm opacity-90">{{ mesa.reserva.telefono }}</p>
          <p v-if="mesa.reserva.observaciones" class="mt-2 text-sm">{{ mesa.reserva.observaciones }}</p>
        </div>
        <p class="text-sm text-texto-3">Cuando lleguen, siéntalos para abrir la mesa con {{ mesa.reserva.personas }} comensales.</p>
      </div>

      <!-- OCUPADA / POR PAGAR: ticket -->
      <p v-else-if="!pos.puedeEditar(mesa.numero)" class="text-sm text-texto-2">Esta mesa tiene un pedido de otro vendedor.</p>
      <div v-else class="animate-entrar">
        <div v-if="!items.length" class="rounded-2xl border border-dashed border-linea-2 px-5 py-10 text-center text-texto-3">
          <p class="mb-1 font-semibold text-crema">Pedido vacío</p>
          <p class="text-sm">Agrega los primeros platos de la mesa.</p>
        </div>

        <ul v-else class="flex flex-col divide-y divide-linea">
          <li v-for="(it, i) in items" :key="it.productoId + i" class="py-3">
            <div class="flex items-center gap-3">
              <div v-if="mesa.estado === 'ocupada'" class="flex items-center rounded-full border border-linea-2">
                <button type="button" class="flex size-10 cursor-pointer items-center justify-center text-texto-2 hover:text-crema" :aria-label="`Quitar uno de ${it.nombre}`" @click="pos.cambiarCantidad(mesa.numero, i, -1)"><Icono nombre="menos" :size="16" /></button>
                <span class="w-6 text-center font-bold">{{ it.cantidad }}</span>
                <button type="button" class="flex size-10 cursor-pointer items-center justify-center text-texto-2 hover:text-crema" :aria-label="`Añadir uno de ${it.nombre}`" @click="pos.cambiarCantidad(mesa.numero, i, 1)"><Icono nombre="mas" :size="16" /></button>
              </div>
              <span v-else class="w-8 text-center font-bold text-texto-2">{{ it.cantidad }}×</span>
              <div class="min-w-0 flex-1">
                <p class="text-[15px] leading-tight font-semibold">{{ it.nombre }}</p>
                <button v-if="mesa.estado === 'ocupada' && editandoNota !== i" type="button" class="mt-1 flex cursor-pointer items-center gap-1 text-xs" :class="it.nota ? 'text-oro' : 'text-texto-3 hover:text-crema'" @click="editarNota(i)">
                  <Icono nombre="nota" :size="12" />{{ it.nota || 'Añadir nota' }}
                </button>
                <p v-else-if="it.nota && editandoNota !== i" class="mt-1 text-xs text-oro">{{ it.nota }}</p>
                <form v-if="editandoNota === i" class="mt-2 flex gap-2" @submit.prevent="guardarNota">
                  <input v-model="textoNota" maxlength="200" class="min-w-0 flex-1 rounded-lg border border-linea-2 bg-noche px-3 py-2 text-sm text-crema focus:border-brasa-claro focus:outline-none" placeholder="Ej: sin cebolla" aria-label="Nota del plato" autofocus>
                  <button type="submit" class="cursor-pointer rounded-lg bg-crema px-3 text-sm font-semibold text-tinta">OK</button>
                </form>
              </div>
              <span class="font-semibold whitespace-nowrap">{{ dinero(it.precio * it.cantidad) }}</span>
            </div>
          </li>
        </ul>

        <!-- Cobro -->
        <div v-if="mesa.estado === 'por_pagar'" class="mt-6 flex flex-col gap-4">
          <p class="text-[13px] font-semibold tracking-[2px] text-texto-3 uppercase">Método de pago</p>
          <div class="grid grid-cols-3 gap-2">
            <button
              v-for="m in metodos" :key="m.id" type="button"
              class="flex min-h-16 cursor-pointer flex-col items-center justify-center gap-1 rounded-2xl border text-sm font-semibold transition-colors"
              :class="metodo === m.id ? 'border-pagar-bd bg-pagar-bg text-pagar-tx' : 'border-linea-2 text-crema hover:border-pagar-bd'"
              :aria-pressed="metodo === m.id" @click="metodo = m.id"
            ><Icono :nombre="m.icono" />{{ m.label }}</button>
          </div>
          <div v-if="metodo === 'efectivo'" class="rounded-2xl border border-linea bg-tarjeta p-4">
            <p class="mb-2 text-sm text-texto-3">Recibido</p>
            <div class="mb-3 flex flex-wrap gap-2">
              <button v-for="r in rapidos" :key="r" type="button" class="min-h-11 cursor-pointer rounded-xl border px-4 font-semibold" :class="recibido === r ? 'border-crema bg-crema text-tinta' : 'border-linea-2'" @click="recibido = r">{{ dinero(r) }}</button>
            </div>
            <label class="flex items-center gap-2 text-sm text-texto-3">Otro importe
              <input v-model.number="recibido" type="number" min="0" step="0.5" inputmode="decimal" class="w-28 rounded-lg border border-linea-2 bg-noche px-3 py-2 text-crema focus:outline-none">
            </label>
            <p v-if="recibido !== null" class="mt-3 font-display text-2xl" :class="cambio >= 0 ? 'text-libre-tx' : 'text-ocupada-tx'">
              {{ cambio >= 0 ? `Cambio: ${dinero(cambio)}` : `Faltan ${dinero(-cambio)}` }}
            </p>
          </div>
        </div>
      </div>
    </div>

    <!-- Pie con totales y acción principal -->
    <div class="border-t border-linea px-6 py-5">
      <template v-if="pos.puedeEditar(mesa.numero) && (mesa.estado === 'ocupada' || mesa.estado === 'por_pagar')">
        <div class="mb-1 flex justify-between text-sm text-texto-3"><span>{{ pos.unidadesMesa(mesa.numero) }} productos</span></div>
        <div class="mb-4 flex items-baseline justify-between">
          <span class="font-display text-xl uppercase">Total</span>
          <span class="font-display text-4xl text-oro">{{ dinero(total) }}</span>
        </div>
      </template>

      <fieldset class="flex min-w-0 flex-col gap-2 disabled:opacity-60" :disabled="pos.ocupado || !pos.conectado || !!confirmacion">
        <template v-if="mesa.estado === 'libre'">
          <button type="button" class="min-h-14 cursor-pointer rounded-full bg-brasa text-lg font-bold text-white transition hover:bg-brasa-oscuro" @click="mesa.reservaBloquea ? confirmacion = 'forzar' : pos.abrirMesa(mesa.numero, comensales)">
            {{ mesa.reservaBloquea ? 'Revisar apertura forzada' : `Abrir mesa · ${comensales} ${comensales === 1 ? 'comensal' : 'comensales'}` }}
          </button>
        </template>

        <template v-else-if="mesa.estado === 'reservada' && mesa.reserva">
          <button type="button" class="min-h-14 cursor-pointer rounded-full bg-brasa text-lg font-bold text-white transition hover:bg-brasa-oscuro" @click="pos.abrirMesa(mesa.numero, Math.min(mesa.reserva.personas, mesa.capacidad))">
            Sentar a {{ mesa.reserva.nombre.split(' ')[0] }}
          </button>
          <button type="button" class="min-h-12 cursor-pointer rounded-full border border-linea-2 font-semibold text-texto-2 hover:text-crema" @click="confirmacion = 'ausente'">
            No se presentó · liberar mesa
          </button>
        </template>

        <template v-else-if="mesa.estado === 'ocupada' && pos.puedeEditar(mesa.numero)">
          <button type="button" class="flex min-h-14 cursor-pointer items-center justify-center gap-2 rounded-full border-2 border-crema text-lg font-bold text-crema transition hover:bg-crema hover:text-tinta" @click="emit('carta')">
            <Icono :nombre="modoCarta ? 'check' : 'mas'" />{{ modoCarta ? 'Listo, cerrar carta' : 'Agregar productos' }}
          </button>
          <button type="button" class="min-h-14 cursor-pointer rounded-full bg-pagar-bd text-lg font-bold text-tinta transition hover:brightness-110 disabled:cursor-not-allowed disabled:opacity-40" :disabled="!items.length" @click="pos.pedirCuenta(mesa.numero)">
            Pedir la cuenta
          </button>
          <button v-if="!items.length" type="button" class="min-h-11 cursor-pointer text-sm text-texto-3 hover:text-crema" @click="pos.liberar(mesa.numero)">
            Cancelar y liberar mesa
          </button>
        </template>

        <template v-else-if="mesa.estado === 'por_pagar' && pos.puedeEditar(mesa.numero)">
          <button type="button" class="min-h-14 cursor-pointer rounded-full bg-brasa text-lg font-bold text-white transition hover:bg-brasa-oscuro disabled:cursor-not-allowed disabled:opacity-40" :disabled="!puedeCobrar" @click="cobrar">
            Cobrar {{ dinero(total) }} y cerrar
          </button>
          <button type="button" class="min-h-12 cursor-pointer rounded-full border border-pagar-bd bg-pagar-bg font-semibold text-pagar-tx"
            :disabled="total <= 0" @click="dividiendoCuenta = true">Dividir cuenta</button>
          <button type="button" class="min-h-12 cursor-pointer rounded-full border border-linea-2 font-semibold text-texto-2 hover:text-crema" @click="pos.volverAPedido(mesa.numero)">
            Volver al pedido
          </button>
        </template>
      </fieldset>
    </div>
  </div>
  <Teleport to="body">
    <CobroModal v-if="dividiendoCuenta && mesa.estado === 'por_pagar'" :mesa="mesa" modo-inicial="importe" @cerrar="dividiendoCuenta = false" />
  </Teleport>
</template>
