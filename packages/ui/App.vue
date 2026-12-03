<script lang="ts">
import { defineComponent, markRaw } from 'vue'
import { credencial, rpc, supabase, type Mesa, type Plano, type RealtimeChannel, type Resultado } from '@restaurante/api'

interface Producto { id: number; nombre: string; precio: number }
interface Linea { producto: number; cantidad: number }
interface Pedido {
  id: string; mesa: number; estado: 'abierto' | 'por_pagar' | 'cerrado'; version: number
  total: number; venta: string | null; lineas: Linea[]
}
interface ReservaDia { id: string; mesa: number; nombre: string; fecha: string; personas: number; estado: string }

const estadoTexto = { libre: 'Libre', seleccion: 'En selección', reservada: 'Reservada', ocupada: 'Ocupada', por_pagar: 'Por pagar' }
const estadoClase = { libre: 'bg-emerald-100', seleccion: 'bg-sky-100', reservada: 'bg-yellow-100', ocupada: 'bg-rose-100', por_pagar: 'bg-orange-100' }
const errores: Record<string, string> = {
  CONFLICTO: 'Otra sesión seleccionó la mesa. Elige otra mesa o espera a que se libere.',
  VERSION_ANTIGUA: 'El estado de la mesa cambió. Vuelve a seleccionarla.',
  RETENCION_VENCIDA: 'La selección venció. Puedes volver a seleccionar la mesa.',
  DATOS_INVALIDOS: 'Revisa la fecha, los datos de contacto y la capacidad.',
  ACCESO_DENEGADO: 'La cuenta no tiene acceso de personal.',
}

export default defineComponent({
  props: { staffMode: Boolean },
  data() {
    return {
      mesas: {} as Record<number, Mesa>, elegida: 0, reloj: Date.now(), desfase: 0,
      conectado: false, generacion: 0, canal: null as RealtimeChannel | null, timer: 0,
      ocupado: false, error: '', confirmacion: '', estadoTexto, estadoClase,
      retencion: null as { mesa: number; clave: string; vence: string } | null,
      pendiente: null as { comando: string; parametros: Record<string, unknown> } | null,
      nombre: '', telefono: '', fecha: '', personas: 1,
      email: '', clavePersonal: '', personal: false,
      pedido: null as Pedido | null, productos: [] as Producto[],
      dia: new Intl.DateTimeFormat('sv-SE', { timeZone: 'America/Lima', dateStyle: 'short' }).format(new Date()),
      reservasDia: null as ReservaDia[] | null,
      pendienteVenta: null as { comando: string; parametros: Record<string, unknown> } | null,
    }
  },
  watch: {
    'mesa.version'() { if (this.personal && !this.ocupado) void this.cargarPedido() },
    personal(activo: boolean) { if (activo) void this.cargarCatalogo() },
  },
  computed: {
    mesa() { return this.mesas[this.elegida] },
    segundos() {
      if (!this.retencion) return 0
      return Math.max(0, Math.ceil((Date.parse(this.retencion.vence) - this.reloj - this.desfase) / 1000))
    },
    seleccionVigente() { return Boolean(this.retencion?.mesa === this.elegida && this.segundos > 0) },
  },
  async mounted() {
    this.timer = window.setInterval(() => { this.reloj = Date.now() }, 250)
    window.addEventListener('offline', this.desconectar)
    window.addEventListener('online', this.conectar)
    if (this.staffMode && supabase) this.personal = Boolean((await supabase.auth.getSession()).data.session)
    this.conectar()
  },
  beforeUnmount() {
    window.clearInterval(this.timer)
    window.removeEventListener('offline', this.desconectar)
    window.removeEventListener('online', this.conectar)
    this.desconectar()
    if (this.canal) void supabase?.removeChannel(this.canal)
  },
  methods: {
    estado(mesa: Mesa) {
      return mesa.estado === 'libre' && mesa.vence && Date.parse(mesa.vence) > this.reloj + this.desfase
        ? 'seleccion' : mesa.estado
    },
    aplicar(mesa: Mesa) {
      if ((this.mesas[mesa.numero]?.version ?? -1) < mesa.version) this.mesas[mesa.numero] = mesa
    },
    desconectar() { this.generacion++; this.conectado = false },
    conectar() {
      if (!supabase) { this.error = 'Configura la URL y la clave publicable de Supabase.'; return }
      if (this.canal) void supabase.removeChannel(this.canal)
      this.desconectar()
      const canal = markRaw(supabase.channel(`plano-${crypto.randomUUID()}`))
      this.canal = canal
      let cola: Mesa[] = []
      canal.on('postgres_changes', { event: 'UPDATE', schema: 'public', table: 'mesas' }, ({ new: mesa }) => {
        if (this.canal !== canal) return
        if (this.conectado) this.aplicar(mesa as Mesa)
        else cola.push(mesa as Mesa)
      }).subscribe(async (estado) => {
        if (this.canal !== canal) return
        this.desconectar()
        if (estado !== 'SUBSCRIBED') return
        const generacion = this.generacion
        const inicio = Date.now()
        try {
          const plano = await rpc<Plano>('obtener_plano')
          if (generacion !== this.generacion) return
          this.desfase = Date.parse(plano.ahora) - (inicio + Date.now()) / 2
          plano.mesas.forEach(this.aplicar)
          cola.forEach(this.aplicar)
          cola = []
          this.conectado = true
        } catch (error) {
          if (generacion === this.generacion) this.error = String(error)
        }
      })
    },
    elegir(mesa: Mesa) {
      this.elegida = mesa.numero
      this.confirmacion = ''
      this.error = ''
      this.pedido = null
      if (this.personal) void this.cargarPedido()
    },
    async cargarCatalogo() {
      try { this.productos = await rpc<Producto[]>('catalogo_productos') }
      catch (error) { this.error = errores[(error as Error).message] ?? (error as Error).message }
    },
    async consultarReservas() {
      try { this.reservasDia = await rpc<ReservaDia[]>('listar_reservas_dia', { p_dia: this.dia }) }
      catch (error) { this.error = errores[(error as Error).message] ?? (error as Error).message }
    },
    horaReserva(fecha: string) {
      return new Intl.DateTimeFormat('es-PE', { timeZone: 'America/Lima', timeStyle: 'short' }).format(new Date(fecha))
    },
    async cargarPedido() {
      const mesa = this.mesa
      if (!mesa) return
      if (mesa.estado !== 'ocupada' && mesa.estado !== 'por_pagar') {
        if (this.pedido?.estado !== 'cerrado') this.pedido = null
        return
      }
      try {
        const pedido = await rpc<Pedido | null>('consultar_pedido', { p_mesa: mesa.numero })
        if (this.elegida !== mesa.numero || this.mesa.version !== mesa.version) return
        if (!this.pedido || !pedido || this.pedido.id !== pedido.id || pedido.version >= this.pedido.version) this.pedido = pedido
      } catch (error) { this.error = errores[(error as Error).message] ?? (error as Error).message }
    },
    formato(centimos: number) {
      return new Intl.NumberFormat('es-PE', { style: 'currency', currency: 'PEN' }).format(centimos / 100)
    },
    async venta(comando: string, parametros: Record<string, unknown>) {
      if (!this.conectado || this.ocupado || !this.personal) return
      const intento = this.pendienteVenta ?? { comando, parametros: { ...parametros, p_operacion: crypto.randomUUID() } }
      this.pendienteVenta = intento
      this.ocupado = true
      this.error = ''
      try {
        const pedido = await rpc<Pedido>(intento.comando, intento.parametros, true)
        this.pendienteVenta = null
        if (this.elegida === pedido.mesa) this.pedido = pedido
        if (intento.comando === 'abrir_mesa') this.retencion = null
      } catch (error) {
        const mensaje = (error as Error).message
        if (errores[mensaje] || mensaje === 'OPERACION_REUTILIZADA') this.pendienteVenta = null
        this.error = errores[mensaje] ?? mensaje
        if (mensaje === 'VERSION_ANTIGUA') await this.cargarPedido()
      } finally { this.ocupado = false }
    },
    async abrir() {
      const mesa = this.mesa
      if (!mesa || !this.conectado || this.ocupado || this.pendienteVenta) return
      try {
        const reserva = mesa.estado === 'reservada'
          ? await rpc<string | null>('reserva_vigente', { p_mesa: mesa.numero }) : null
        if (this.elegida !== mesa.numero) return
        await this.venta('abrir_mesa', {
          p_mesa: mesa.numero, p_version: mesa.version, p_reserva: reserva,
          p_credencial: this.seleccionVigente ? this.retencion?.clave : null,
        })
      } catch (error) { this.error = errores[(error as Error).message] ?? (error as Error).message }
    },
    comandar(comando: string, parametros: Record<string, unknown> = {}) {
      if (this.pedido && !this.pendienteVenta) void this.venta(comando, {
        p_pedido: this.pedido.id, p_version: this.pedido.version, ...parametros,
      })
    },
    guardarCantidad(evento: SubmitEvent, producto: number) {
      const datos = new FormData(evento.currentTarget as HTMLFormElement)
      this.comandar('ajustar_linea', { p_producto: producto, p_cantidad: Number(datos.get('cantidad')) })
    },
    async iniciarSesion() {
      if (!supabase) return
      this.ocupado = true
      try {
        const { error } = await supabase.auth.signInWithPassword({ email: this.email, password: this.clavePersonal })
        if (error) throw error
        this.personal = true
        this.clavePersonal = ''
        this.error = ''
        this.conectar()
      } catch (error) { this.error = (error as Error).message }
      finally { this.ocupado = false }
    },
    async ejecutar(comando: string, parametros: Record<string, unknown>) {
      if (!this.conectado || this.ocupado) return
      const intento = this.pendiente ?? { comando, parametros: { ...parametros, p_operacion: crypto.randomUUID() } }
      this.pendiente = intento
      this.ocupado = true
      this.error = ''
      try {
        const resultado = await rpc<Resultado>(intento.comando, intento.parametros, true)
        this.aplicar(resultado.mesa)
        if (intento.comando === 'retener_mesa' && resultado.mesa.vence) {
          this.retencion = { mesa: resultado.mesa.numero, clave: String(intento.parametros.p_credencial), vence: resultado.mesa.vence }
        } else {
          this.retencion = null
          this.confirmacion = resultado.reserva ?? ''
        }
        this.pendiente = null
      } catch (error) {
        const mensaje = (error as Error).message
        if (errores[mensaje] || mensaje === 'OPERACION_REUTILIZADA') this.pendiente = null
        this.error = errores[mensaje] ?? mensaje
      } finally { this.ocupado = false }
    },
    retener() {
      if (this.mesa) void this.ejecutar('retener_mesa', {
        p_mesa: this.elegida, p_version: this.mesa.version, p_credencial: credencial(),
      })
    },
    finalizar(confirmar: boolean) {
      if (!this.retencion || !this.seleccionVigente) return
      const parametros = { p_mesa: this.elegida, p_credencial: this.retencion.clave }
      if (!confirmar) { void this.ejecutar('cancelar_retencion', parametros); return }
      const fecha = new Date(`${this.fecha}:00-05:00`)
      if (!Number.isFinite(fecha.getTime())) { this.error = errores.DATOS_INVALIDOS; return }
      void this.ejecutar('confirmar_reserva', {
        ...parametros, p_nombre: this.nombre, p_telefono: this.telefono, p_fecha: fecha.toISOString(), p_personas: this.personas,
      })
    },
  },
})
</script>

<template>
  <main class="mx-auto max-w-5xl px-5 py-10 text-stone-900 sm:py-16">
    <header class="mb-9 border-b border-stone-200 pb-6">
      <p class="mb-2 text-sm font-semibold text-emerald-800">Restaurante</p>
      <h1 class="font-serif text-5xl">{{ staffMode ? 'Ventas' : 'Reserva tu mesa' }}</h1>
      <p class="mt-4 text-sm text-stone-600" role="status">{{ conectado ? 'Plano conectado' : 'Plano sin conexión' }}</p>
    </header>
    <p v-if="error" class="mb-4 rounded-lg bg-rose-50 p-4 text-rose-900" role="alert">{{ error }}</p>
    <button v-if="pendiente" :disabled="!conectado || ocupado" class="mb-4 rounded bg-stone-900 px-4 py-2 text-white disabled:opacity-50" @click="ejecutar(pendiente.comando, pendiente.parametros)">Reintentar operación</button>
    <button v-if="pendienteVenta" :disabled="!conectado || ocupado" class="mb-4 rounded bg-stone-900 px-4 py-2 text-white disabled:opacity-50" @click="venta(pendienteVenta.comando, pendienteVenta.parametros)">Reintentar operación de venta</button>
    <form v-if="staffMode && !personal" class="mb-6 grid max-w-sm gap-3" @submit.prevent="iniciarSesion">
      <label>Correo <input v-model="email" required type="email" autocomplete="username" class="w-full rounded border p-2"></label>
      <label>Contraseña <input v-model="clavePersonal" required type="password" autocomplete="current-password" class="w-full rounded border p-2"></label>
      <button class="rounded bg-emerald-900 p-2 text-white" :disabled="ocupado">Iniciar sesión</button>
    </form>
    <div class="grid gap-8 md:grid-cols-2">
      <section aria-label="Plano del restaurante">
        <div class="mb-4 flex flex-wrap gap-2 text-sm">
          <span v-for="(label, estado) in estadoTexto" :key="estado" class="rounded-full px-3 py-1" :class="estadoClase[estado]">{{ label }}</span>
        </div>
        <div class="grid gap-3 rounded-2xl bg-stone-100 p-4">
          <button v-for="m in mesas" :key="m.numero" class="min-h-24 rounded-xl p-3 text-left" :class="[estadoClase[estado(m)], elegida === m.numero && 'ring-2 ring-stone-900']"
            :style="{ gridColumn: m.x, gridRow: m.y }" :aria-pressed="elegida === m.numero" @click="elegir(m)">
            <strong class="block text-lg">Mesa {{ m.numero }}</strong>
            <span class="block text-sm">{{ m.capacidad }} personas · {{ estadoTexto[estado(m)] }}</span>
          </button>
        </div>
      </section>
      <section v-if="mesa" class="rounded-2xl border border-stone-200 p-5">
        <h2 class="mb-2 font-serif text-3xl">Mesa {{ mesa.numero }}</h2>
        <p>{{ estadoTexto[estado(mesa)] }} · Hasta {{ mesa.capacidad }} personas</p>
        <p v-if="confirmacion" class="mt-4 break-all text-emerald-900" role="status">Reserva confirmada. Código {{ confirmacion }}</p>
        <button v-if="(!staffMode || personal) && estado(mesa) === 'libre'" class="mt-4 rounded bg-emerald-900 px-4 py-2 text-white disabled:opacity-50"
          :disabled="!conectado || ocupado || !!pendiente || (segundos > 0 && !seleccionVigente)" @click="retener">Seleccionar mesa</button>
        <form v-if="!staffMode && retencion?.mesa === mesa.numero" class="mt-5 grid gap-3" @submit.prevent="finalizar(true)">
          <p v-if="seleccionVigente">Tiempo restante {{ segundos }} s</p>
          <p v-else>Selección vencida. Tus datos siguen en el formulario.</p>
          <label>Nombre <input v-model="nombre" required maxlength="120" class="w-full rounded border p-2"></label>
          <label>Teléfono <input v-model="telefono" required type="tel" class="w-full rounded border p-2"></label>
          <label>Fecha y hora en Lima <input v-model="fecha" required type="datetime-local" class="w-full rounded border p-2"></label>
          <label>Personas <input v-model.number="personas" required type="number" min="1" :max="mesa.capacidad" class="w-full rounded border p-2"></label>
          <p class="text-sm text-stone-600">Al confirmar, la mesa quedará reservada de inmediato, incluso para una fecha posterior.</p>
          <div class="flex flex-wrap gap-2">
            <button :disabled="!conectado || ocupado || !!pendiente || !seleccionVigente" class="rounded bg-emerald-900 px-4 py-2 text-white disabled:opacity-50">Confirmar reserva</button>
            <button type="button" :disabled="!conectado || ocupado || !!pendiente || !seleccionVigente" class="rounded border px-4 py-2 disabled:opacity-50" @click="finalizar(false)">Cancelar selección</button>
          </div>
        </form>
        <div v-if="personal" class="mt-5 grid gap-3">
          <p v-if="seleccionVigente">Tiempo restante {{ segundos }} s</p>
          <div v-if="seleccionVigente || mesa.estado === 'reservada'" class="flex flex-wrap gap-2">
            <button :disabled="!conectado || ocupado || !!pendiente || !!pendienteVenta" class="rounded bg-emerald-900 px-4 py-2 text-white disabled:opacity-50" @click="abrir">
              {{ mesa.estado === 'reservada' ? 'Abrir reserva' : 'Abrir mesa' }}
            </button>
            <button v-if="seleccionVigente" :disabled="!conectado || ocupado || !!pendiente || !!pendienteVenta" class="rounded border px-4 py-2 disabled:opacity-50" @click="finalizar(false)">Cancelar selección</button>
          </div>
          <template v-if="pedido">
            <div v-if="pedido.estado === 'abierto'" class="grid gap-2">
              <form v-for="producto in productos" :key="producto.id + ':' + pedido.version" class="grid grid-cols-[1fr_auto_auto] items-center gap-2"
                @submit.prevent="guardarCantidad($event, producto.id)">
                <label :for="'cantidad-' + producto.id">{{ producto.nombre }} · {{ formato(producto.precio) }}</label>
                <input :id="'cantidad-' + producto.id" name="cantidad" :value="pedido.lineas.find(l => l.producto === producto.id)?.cantidad ?? 0"
                  type="number" min="0" max="2147483647" required class="w-16 rounded border p-1">
                <button :disabled="!conectado || ocupado || !!pendienteVenta" class="rounded border px-2 py-1 disabled:opacity-50">Guardar</button>
              </form>
            </div>
            <ul v-else class="grid gap-1">
              <li v-for="linea in pedido.lineas" :key="linea.producto">{{ linea.cantidad }} × {{ productos.find(p => p.id === linea.producto)?.nombre ?? linea.producto }}</li>
            </ul>
            <p class="font-semibold">Total {{ formato(pedido.total) }}</p>
            <button v-if="pedido.estado === 'abierto'" :disabled="!conectado || ocupado || !!pendienteVenta" class="rounded bg-stone-900 px-4 py-2 text-white disabled:opacity-50" @click="comandar('pedir_cuenta')">Pedir cuenta</button>
            <button v-if="pedido.estado === 'por_pagar'" :disabled="!conectado || ocupado || !!pendienteVenta" class="rounded bg-emerald-900 px-4 py-2 text-white disabled:opacity-50" @click="comandar('cerrar_cuenta')">Cerrar cuenta</button>
            <p v-if="pedido.venta" class="break-all text-emerald-900" role="status">Venta registrada. Código {{ pedido.venta }}</p>
          </template>
        </div>
      </section>
    </div>
    <section v-if="personal" class="mt-8 rounded-2xl border border-stone-200 p-5">
      <h2 class="mb-3 font-serif text-3xl">Reservas del día</h2>
      <form class="flex flex-wrap items-end gap-3" @submit.prevent="consultarReservas">
        <label>Fecha en Lima <input v-model="dia" required type="date" class="block rounded border p-2" @change="reservasDia = null"></label>
        <button :disabled="!conectado" class="rounded bg-stone-900 px-4 py-2 text-white disabled:opacity-50">Consultar</button>
      </form>
      <p v-if="reservasDia?.length === 0" class="mt-3">No hay reservas para esta fecha.</p>
      <ul v-if="reservasDia?.length" class="mt-3 divide-y divide-stone-200">
        <li v-for="reserva in reservasDia" :key="reserva.id" class="py-2">
          {{ horaReserva(reserva.fecha) }} · Mesa {{ reserva.mesa }} · {{ reserva.nombre }} · {{ reserva.personas }} personas · {{ reserva.estado }}
        </li>
      </ul>
    </section>
  </main>
</template>
