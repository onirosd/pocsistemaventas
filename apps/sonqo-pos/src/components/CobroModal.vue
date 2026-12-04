<script setup lang="ts">
import { computed, onMounted, ref, watch } from 'vue'
import { usePos, type Mesa, type MetodoPago, type Pago } from '@/stores/pos'
import { dinero } from '@/lib/formato'
import Icono from './Icono.vue'

type Modo = 'importe' | 'iguales' | 'platos'
const props = defineProps<{ mesa: Mesa; modoInicial: Modo }>()
const emit = defineEmits<{ cerrar: [] }>()
const pos = usePos()

const items = computed(() => pos.pedidos[props.mesa.numero] ?? [])
const total = computed(() => round(pos.totalMesa(props.mesa.numero)))
const round = (n: number) => Math.round(n * 100) / 100

// ── Pagos registrados ───────────────────────────────
const pagos = ref<Pago[]>([])
const pagado = computed(() => round(pagos.value.reduce((s, p) => s + p.importe, 0)))
const pendiente = computed(() => round(Math.max(0, total.value - pagado.value)))
const progreso = computed(() => (total.value ? Math.min(100, (pagado.value / total.value) * 100) : 0))
const completo = computed(() => pendiente.value <= 0.004 && pagos.value.length > 0)
const editor = ref<HTMLDialogElement | null>(null)
const errorCierre = ref('')
const confirmarSalida = ref(false)
onMounted(() => editor.value?.showModal())

function cerrarEditor() {
  if (pos.ocupado) return
  if (pagos.value.length) confirmarSalida.value = true
  else emit('cerrar')
}

const modo = ref<Modo>(props.modoInicial)
const bloqueado = computed(() => pagos.value.length > 0)
const modos: { id: Modo; label: string; ayuda: string }[] = [
  { id: 'importe', label: 'Por importe', ayuda: 'Cada pago con el monto que diga el cliente' },
  { id: 'iguales', label: 'Partes iguales', ayuda: 'Divide el total entre varias personas' },
  { id: 'platos', label: 'Por platos', ayuda: 'Cada uno paga lo que consumió' },
]
const metodos: { id: MetodoPago; label: string; icono: 'tarjeta' | 'efectivo' | 'movil' }[] = [
  { id: 'tarjeta', label: 'Tarjeta', icono: 'tarjeta' },
  { id: 'efectivo', label: 'Efectivo', icono: 'efectivo' },
  { id: 'bizum', label: 'Bizum', icono: 'movil' },
]
const icono = (m: MetodoPago) => metodos.find((x) => x.id === m)!.icono
const nombreMetodo = (m: MetodoPago) => metodos.find((x) => x.id === m)!.label

let contador = 0
function registrar(p: Omit<Pago, 'id' | 'etiqueta'> & { etiqueta?: string }) {
  const n = pagos.value.filter((x) => x.metodo === p.metodo).length + 1
  pagos.value.push({ ...p, id: ++contador, importe: round(p.importe), etiqueta: p.etiqueta ?? `${nombreMetodo(p.metodo)} ${n}` })
}
function anular(id: number) {
  pagos.value = pagos.value.filter((p) => p.id !== id)
}

// ── Modo: por importe ───────────────────────────────
const metodo = ref<MetodoPago>('tarjeta')
const importe = ref<number | null>(null)
const recibido = ref<number | null>(null)
const monedaOriginal = ref('')
const importeOriginal = ref<number | null>(null)
const monedas = ['EUR', 'USD', 'GBP', 'PEN']
watch(pendiente, (v) => { importe.value = v || null; recibido.value = null }, { immediate: true })
const fracciones = computed(() => [
  { label: 'Todo', v: pendiente.value },
  { label: '½', v: round(pendiente.value / 2) },
  { label: '⅓', v: round(pendiente.value / 3) },
].filter((f) => f.v > 0))
const errorImporte = computed(() => {
  const v = importe.value ?? 0
  if (!Number.isFinite(v) || v <= 0) return 'Indica un importe'
  if (v > pendiente.value + 0.004) return `Máximo ${dinero(pendiente.value)}`
  if (monedaOriginal.value && (!importeOriginal.value || importeOriginal.value <= 0)) return 'Indica el importe en la moneda original'
  if (!monedaOriginal.value && metodo.value === 'efectivo' && recibido.value !== null && recibido.value < v) return 'El efectivo recibido no alcanza'
  return ''
})
watch(metodo, valor => { if (valor === 'bizum') monedaOriginal.value = '' })
const cambio = computed(() => (metodo.value === 'efectivo' && recibido.value !== null ? round(recibido.value - (importe.value ?? 0)) : 0))
const billetes = computed(() => {
  const v = importe.value ?? 0
  return [...new Set([Math.ceil(v), Math.ceil(v / 5) * 5, Math.ceil(v / 10) * 10, Math.ceil(v / 20) * 20, 50])].filter((b) => b >= v).slice(0, 4)
})
function cobrarImporte() {
  if (errorImporte.value) return
  registrar({ metodo: metodo.value, importe: importe.value!, recibido: metodo.value === 'efectivo' && !monedaOriginal.value ? (recibido.value ?? importe.value!) : undefined,
    moneda_original: monedaOriginal.value || undefined,
    importe_original: monedaOriginal.value ? round(importeOriginal.value!) : undefined })
  monedaOriginal.value = ''
  importeOriginal.value = null
}

// ── Modo: partes iguales ────────────────────────────
const maxPersonas = computed(() => Math.min(20, Math.round(total.value * 100)))
const personas = ref(Math.max(2, Math.min(maxPersonas.value, props.mesa.comensales ?? 2)))
const cuotas = computed(() => {
  const centimos = Math.round(total.value * 100)
  const base = Math.floor(centimos / personas.value)
  const resto = centimos % personas.value
  return Array.from({ length: personas.value }, (_, i) => ({ n: i + 1, importe: (base + (i < resto ? 1 : 0)) / 100 }))
})
const metodoCuota = ref<Record<number, MetodoPago>>({})
const cuotaPagada = (n: number) => pagos.value.find((p) => p.cuota === n)
function cobrarCuota(n: number, v: number) {
  if (!v || cuotaPagada(n)) return
  registrar({ metodo: metodoCuota.value[n] ?? 'tarjeta', importe: v, cuota: n, etiqueta: `Persona ${n}` })
}

// ── Modo: por platos ────────────────────────────────
// Cada unidad del pedido es una línea seleccionable (2× Lomo saltado = 2 líneas)
const unidades = computed(() => items.value.flatMap((it, i) => Array.from({ length: it.cantidad }, (_, k) => ({ key: `${i}-${k}`, nombre: it.nombre, precio: it.precio }))))
const pagadas = computed(() => new Set(pagos.value.flatMap((p) => p.unidades ?? [])))
const marcadas = ref<Set<string>>(new Set())
const subtotalMarcado = computed(() => round(unidades.value.filter((u) => marcadas.value.has(u.key)).reduce((s, u) => s + u.precio, 0)))
const metodoPlatos = ref<MetodoPago>('tarjeta')
let persona = 0
function alternar(key: string) {
  if (pagadas.value.has(key)) return
  const s = new Set(marcadas.value)
  s.has(key) ? s.delete(key) : s.add(key)
  marcadas.value = s
}
function cobrarPlatos() {
  if (subtotalMarcado.value <= 0 || subtotalMarcado.value > pendiente.value) return
  registrar({ metodo: metodoPlatos.value, importe: subtotalMarcado.value, unidades: [...marcadas.value], etiqueta: `Persona ${++persona}` })
  marcadas.value = new Set()
}
const quienPago = (key: string) => pagos.value.find((p) => p.unidades?.includes(key))?.etiqueta

// ── Cierre ──────────────────────────────────────────
async function cerrarVenta() {
  if (!completo.value || pos.ocupado) return
  errorCierre.value = ''
  if (await pos.cobrar(props.mesa.numero, pagos.value)) emit('cerrar')
  else errorCierre.value = 'El cobro no se guardó. Revisa la conexión y vuelve a intentar.'
}
</script>

<template>
  <dialog ref="editor" class="fixed inset-0 m-0 h-dvh max-h-none w-full max-w-none bg-transparent p-0 text-crema backdrop:bg-black/70"
    :aria-label="`Cobro de la mesa ${mesa.numero}`" @cancel.prevent="cerrarEditor">
    <div class="flex h-full items-stretch justify-center md:items-center md:p-6">
    <div class="flex w-full max-w-[1100px] animate-entrar flex-col overflow-hidden bg-noche-2 md:max-h-[94dvh] md:rounded-[28px] md:border md:border-linea">
      <header class="flex items-center justify-between gap-4 border-b border-linea px-6 py-4">
        <div>
          <p class="text-xs font-semibold tracking-[2px] text-pagar-tx uppercase">Cobro · {{ mesa.comensales ?? '—' }} comensales</p>
          <h2 class="font-display text-3xl leading-none font-bold uppercase">Mesa {{ mesa.numero }}</h2>
        </div>
        <button type="button" class="flex size-11 cursor-pointer items-center justify-center rounded-full border border-linea text-texto-2 hover:text-crema" aria-label="Cerrar cobro"  :disabled="pos.ocupado" @click="cerrarEditor"><Icono nombre="cerrar" :size="18" /></button>
      </header>

      <div class="grid min-h-0 flex-1 overflow-y-auto md:grid-cols-[1fr_380px] md:overflow-hidden" :inert="pos.ocupado">
        <!-- Columna izquierda: cómo se divide -->
        <section class="scroll-fino p-6 md:min-h-0 md:overflow-y-auto">
          <div class="mb-1 grid grid-cols-3 gap-1 rounded-2xl border border-linea bg-tarjeta p-1" role="tablist" aria-label="Forma de dividir">
            <button
              v-for="m in modos" :key="m.id" type="button" role="tab"
              class="min-h-12 cursor-pointer rounded-xl px-2 text-sm font-semibold transition-colors disabled:cursor-not-allowed"
              :class="modo === m.id ? 'bg-crema text-tinta' : 'text-texto-2 enabled:hover:text-crema disabled:opacity-40'"
              :aria-selected="modo === m.id" :disabled="pos.ocupado || (bloqueado && modo !== m.id) || (m.id === 'iguales' && maxPersonas < 2)" @click="modo = m.id"
            >{{ m.label }}</button>
          </div>
          <p class="mb-6 px-1 text-xs text-texto-3">{{ bloqueado ? 'Para cambiar la forma de dividir, anula los pagos registrados.' : modos.find((m) => m.id === modo)!.ayuda }}</p>

          <!-- POR IMPORTE -->
          <div v-if="modo === 'importe'" class="flex flex-col gap-5">
            <div>
              <p class="mb-2 text-[13px] font-semibold tracking-[2px] text-texto-3 uppercase">Método</p>
              <div class="grid grid-cols-3 gap-2">
                <button
                  v-for="m in metodos" :key="m.id" type="button"
                  class="flex min-h-16 cursor-pointer flex-col items-center justify-center gap-1 rounded-2xl border text-sm font-semibold transition-colors"
                  :class="metodo === m.id ? 'border-pagar-bd bg-pagar-bg text-pagar-tx' : 'border-linea-2 text-crema hover:border-pagar-bd'"
                  :aria-pressed="metodo === m.id" :disabled="completo" @click="metodo = m.id"
                ><Icono :nombre="m.icono" />{{ m.label }}</button>
              </div>
            </div>
            <div>
              <p class="mb-2 text-[13px] font-semibold tracking-[2px] text-texto-3 uppercase">Importe a cobrar</p>
              <div class="flex flex-wrap items-center gap-2">
                <label class="relative flex items-center">
                  <span class="sr-only">Importe</span>
                  <input v-model.number="importe" type="number" min="0" step="0.01" inputmode="decimal" :disabled="completo" class="h-16 w-44 rounded-2xl border border-linea-2 bg-noche pr-16 pl-4 font-display text-3xl text-crema focus:border-pagar-bd focus:outline-none">
                  <span class="pointer-events-none absolute right-3 font-display text-lg text-texto-3">{{ pos.moneda }}</span>
                </label>
                <button v-for="f in fracciones" :key="f.label" type="button" :disabled="completo" class="min-h-12 cursor-pointer rounded-xl border px-4 text-sm font-semibold" :class="importe === f.v ? 'border-crema bg-crema text-tinta' : 'border-linea-2'" @click="importe = f.v">
                  {{ f.label }} <span class="font-normal opacity-80">{{ dinero(f.v) }}</span>
                </button>
              </div>
            </div>
            <label v-if="metodo !== 'bizum'" class="flex flex-col gap-2 text-sm text-texto-2">
              Moneda recibida
              <select v-model="monedaOriginal" class="min-h-11 rounded-xl border border-linea-2 bg-noche px-3 text-crema">
                <option value="">{{ pos.moneda }} · moneda de la cuenta</option>
                <option v-for="moneda in monedas.filter(m => m !== pos.moneda)" :key="moneda" :value="moneda">{{ moneda }}</option>
              </select>
            </label>
            <label v-if="monedaOriginal" class="flex flex-col gap-2 text-sm text-texto-2">
              Importe recibido en {{ monedaOriginal }}
              <input v-model.number="importeOriginal" type="number" min="0.01" step="0.01" inputmode="decimal"
                class="min-h-11 rounded-xl border border-linea-2 bg-noche px-3 text-crema">
              <span class="text-xs text-texto-3">Usa «Importe a cobrar» para ingresar el equivalente en {{ pos.moneda }}.</span>
            </label>
            <div v-if="metodo === 'efectivo' && !monedaOriginal" class="rounded-2xl border border-linea bg-tarjeta p-4">
              <p class="mb-2 text-sm text-texto-3">Entrega el cliente</p>
              <div class="flex flex-wrap gap-2">
                <button v-for="b in billetes" :key="b" type="button" class="min-h-11 cursor-pointer rounded-xl border px-4 font-semibold" :class="recibido === b ? 'border-crema bg-crema text-tinta' : 'border-linea-2'" @click="recibido = b">{{ dinero(b) }}</button>
              </div>
              <p v-if="recibido !== null && cambio >= 0" class="mt-3 font-display text-2xl text-libre-tx">Cambio: {{ dinero(cambio) }}</p>
            </div>
            <p v-if="errorImporte && importe !== null && !completo" class="text-sm text-ocupada-tx">{{ errorImporte }}</p>
            <button type="button" class="min-h-14 cursor-pointer rounded-full bg-pagar-bd text-lg font-bold text-tinta transition hover:brightness-110 disabled:cursor-not-allowed disabled:opacity-40" :disabled="!!errorImporte || completo" @click="cobrarImporte">
              Registrar pago {{ importe ? dinero(importe) : '' }} · {{ nombreMetodo(metodo) }}
            </button>
          </div>

          <!-- PARTES IGUALES -->
          <div v-else-if="modo === 'iguales'" class="flex flex-col gap-5">
            <div class="flex flex-wrap items-center justify-between gap-3 rounded-2xl border border-linea bg-tarjeta p-4">
              <span class="font-semibold">Dividir entre</span>
              <div class="flex items-center gap-3">
                <button type="button" aria-label="Menos personas" class="flex size-11 cursor-pointer items-center justify-center rounded-full border border-linea-2 disabled:opacity-40" :disabled="bloqueado || personas <= 2" @click="personas--"><Icono nombre="menos" :size="16" /></button>
                <span class="min-w-0 text-center font-display text-2xl whitespace-nowrap">{{ personas }} personas</span>
                <button type="button" aria-label="Más personas" class="flex size-11 cursor-pointer items-center justify-center rounded-full border border-linea-2 disabled:opacity-40" :disabled="bloqueado || personas >= maxPersonas" @click="personas++"><Icono nombre="mas" :size="16" /></button>
              </div>
            </div>
            <ul class="flex flex-col gap-2">
              <li v-for="c in cuotas" :key="c.n" class="flex flex-wrap items-center gap-3 rounded-2xl border p-3 pl-4" :class="cuotaPagada(c.n) ? 'border-libre-bd/50 bg-libre-bg' : 'border-linea bg-tarjeta'">
                <div class="min-w-28 flex-1">
                  <p class="font-semibold">Persona {{ c.n }}</p>
                  <p class="font-display text-2xl" :class="cuotaPagada(c.n) ? 'text-libre-tx' : 'text-oro'">{{ dinero(c.importe) }}</p>
                </div>
                <template v-if="cuotaPagada(c.n)">
                  <span class="flex items-center gap-2 rounded-full bg-libre-bd/20 px-3 py-2 text-sm font-semibold text-libre-tx"><Icono :nombre="icono(cuotaPagada(c.n)!.metodo)" :size="16" />Pagado · {{ nombreMetodo(cuotaPagada(c.n)!.metodo) }}</span>
                </template>
                <template v-else>
                  <div class="flex gap-1" role="group" :aria-label="`Método de la persona ${c.n}`">
                    <button
                      v-for="m in metodos" :key="m.id" type="button"
                      class="flex size-12 cursor-pointer items-center justify-center rounded-xl border"
                      :class="(metodoCuota[c.n] ?? 'tarjeta') === m.id ? 'border-pagar-bd bg-pagar-bg text-pagar-tx' : 'border-linea-2 text-texto-2'"
                      :aria-label="m.label" :aria-pressed="(metodoCuota[c.n] ?? 'tarjeta') === m.id" @click="metodoCuota[c.n] = m.id"
                    ><Icono :nombre="m.icono" :size="18" /></button>
                  </div>
                  <button type="button" class="min-h-12 cursor-pointer rounded-full bg-pagar-bd px-5 font-bold text-tinta hover:brightness-110" @click="cobrarCuota(c.n, c.importe)">Cobrar</button>
                </template>
              </li>
            </ul>
          </div>

          <!-- POR PLATOS -->
          <div v-else class="flex flex-col gap-4">
            <p class="text-sm text-texto-2">Marca lo que paga esta persona y elige cómo paga.</p>
            <ul class="flex flex-col gap-2">
              <li v-for="u in unidades" :key="u.key">
                <button
                  type="button"
                  class="flex min-h-14 w-full cursor-pointer items-center gap-3 rounded-2xl border px-4 text-left transition-colors disabled:cursor-default"
                  :class="pagadas.has(u.key) ? 'border-libre-bd/40 bg-libre-bg/60 text-libre-tx' : marcadas.has(u.key) ? 'border-pagar-bd bg-pagar-bg' : 'border-linea bg-tarjeta hover:border-linea-2'"
                  :disabled="pagadas.has(u.key)" :aria-pressed="marcadas.has(u.key)" @click="alternar(u.key)"
                >
                  <span class="flex size-6 shrink-0 items-center justify-center rounded-md border-2" :class="pagadas.has(u.key) ? 'border-libre-bd bg-libre-bd text-tinta' : marcadas.has(u.key) ? 'border-pagar-bd bg-pagar-bd text-tinta' : 'border-linea-2'">
                    <Icono v-if="pagadas.has(u.key) || marcadas.has(u.key)" nombre="check" :size="14" />
                  </span>
                  <span class="flex-1 font-semibold">{{ u.nombre }}</span>
                  <span v-if="pagadas.has(u.key)" class="text-xs">{{ quienPago(u.key) }}</span>
                  <span class="font-semibold">{{ dinero(u.precio) }}</span>
                </button>
              </li>
            </ul>
            <div class="sticky bottom-0 flex flex-wrap items-center gap-3 rounded-2xl border border-linea bg-tarjeta p-3">
              <div class="flex gap-1" role="group" aria-label="Método">
                <button v-for="m in metodos" :key="m.id" type="button" class="flex size-12 cursor-pointer items-center justify-center rounded-xl border" :class="metodoPlatos === m.id ? 'border-pagar-bd bg-pagar-bg text-pagar-tx' : 'border-linea-2 text-texto-2'" :aria-label="m.label" :aria-pressed="metodoPlatos === m.id" @click="metodoPlatos = m.id"><Icono :nombre="m.icono" :size="18" /></button>
              </div>
              <button type="button" class="min-h-12 flex-1 cursor-pointer rounded-full bg-pagar-bd px-5 font-bold text-tinta hover:brightness-110 disabled:cursor-not-allowed disabled:opacity-40" :disabled="subtotalMarcado <= 0 || pos.ocupado" @click="cobrarPlatos">
                {{ marcadas.size ? `Cobrar ${marcadas.size} ${marcadas.size === 1 ? 'plato' : 'platos'} · ${dinero(subtotalMarcado)}` : 'Marca los platos a cobrar' }}
              </button>
            </div>
          </div>
        </section>

        <!-- Columna derecha: estado del cobro -->
        <aside class="flex flex-col border-t border-linea bg-noche md:min-h-0 md:border-t-0 md:border-l">
          <div class="p-6 pb-4">
            <div class="flex items-baseline justify-between"><span class="text-sm text-texto-3">Total de la cuenta</span><span class="font-display text-2xl">{{ dinero(total) }}</span></div>
            <div class="my-3 h-3 overflow-hidden rounded-full bg-linea" role="progressbar" :aria-valuenow="Math.round(progreso)" aria-valuemin="0" aria-valuemax="100" aria-label="Pagado">
              <div class="h-full rounded-full bg-vivo transition-[width] duration-500" :style="{ width: `${progreso}%` }" />
            </div>
            <div class="grid grid-cols-2 gap-3">
              <div class="rounded-2xl bg-libre-bg p-3"><p class="text-xs text-libre-tx">Pagado</p><p class="font-display text-2xl text-libre-tx">{{ dinero(pagado) }}</p></div>
              <div class="rounded-2xl p-3" :class="completo ? 'bg-libre-bg' : 'bg-pagar-bg'"><p class="text-xs" :class="completo ? 'text-libre-tx' : 'text-pagar-tx'">Pendiente</p><p class="font-display text-2xl" :class="completo ? 'text-libre-tx' : 'text-pagar-tx'">{{ dinero(pendiente) }}</p></div>
            </div>
          </div>

          <div class="scroll-fino px-6 md:min-h-0 md:flex-1 md:overflow-y-auto">
            <p class="mb-2 text-[13px] font-semibold tracking-[2px] text-texto-3 uppercase">Pagos registrados</p>
            <p v-if="!pagos.length" class="rounded-2xl border border-dashed border-linea-2 px-4 py-6 text-center text-sm text-texto-3">Aún no hay pagos. Puedes combinar tarjeta, efectivo y Bizum hasta completar el total.</p>
            <ul class="flex flex-col gap-2">
              <li v-for="p in pagos" :key="p.id" class="flex animate-entrar items-center gap-3 rounded-2xl border border-linea bg-tarjeta p-3">
                <span class="flex size-10 shrink-0 items-center justify-center rounded-xl bg-tarjeta-2 text-pagar-tx"><Icono :nombre="icono(p.metodo)" :size="18" /></span>
                <div class="min-w-0 flex-1">
                  <p class="font-semibold">{{ p.etiqueta }}</p>
                  <p class="text-xs text-texto-3">{{ nombreMetodo(p.metodo) }}<template v-if="p.moneda_original && p.importe_original"> · {{ dinero(p.importe_original, p.moneda_original) }} recibido</template><template v-if="p.recibido && p.recibido > p.importe"> · entrega {{ dinero(p.recibido) }}, cambio {{ dinero(p.recibido - p.importe) }}</template></p>
                </div>
                <span class="font-display text-xl">{{ dinero(p.importe) }}</span>
                <button type="button" class="flex size-9 cursor-pointer items-center justify-center rounded-full text-texto-3 hover:bg-ocupada-bg hover:text-ocupada-tx" :aria-label="`Anular ${p.etiqueta}`" @click="anular(p.id)"><Icono nombre="cerrar" :size="14" /></button>
              </li>
            </ul>
          </div>

        </aside>
      </div>
          <div class="shrink-0 border-t border-linea bg-noche px-4 pt-3 pb-[max(0.75rem,env(safe-area-inset-bottom))] md:px-6">
            <p v-if="errorCierre" role="alert" class="mb-2 text-sm text-ocupada-tx">{{ errorCierre }}</p>
            <div v-if="confirmarSalida" class="mb-3 rounded-xl border border-linea-2 p-3 text-sm">
              <p>Al salir se perderá el desglose que aún no guardaste.</p>
              <div class="mt-2 flex gap-3">
                <button type="button" class="min-h-11 font-bold" @click="confirmarSalida = false">Seguir cobrando</button>
                <button type="button" class="min-h-11 text-brasa-claro" @click="emit('cerrar')">Descartar desglose</button>
              </div>
            </div>
            <button type="button" class="min-h-14 w-full cursor-pointer rounded-full bg-brasa text-lg font-bold text-white transition hover:bg-brasa-oscuro disabled:cursor-not-allowed disabled:bg-linea disabled:text-texto-3" :disabled="!completo || pos.ocupado" @click="cerrarVenta">
              {{ completo ? `Cerrar venta · ${dinero(total)}` : `Faltan ${dinero(pendiente)}` }}
            </button>
          </div>
    </div>
    </div>
  </dialog>
</template>
