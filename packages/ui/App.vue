<script lang="ts">
import { defineComponent, markRaw } from 'vue'
import { credencial, rpc, supabase, type Mesa, type Plano, type RealtimeChannel, type Resultado } from '@restaurante/api'

interface Producto { id: number; nombre: string; precio: number; activo: boolean }
interface Linea { producto: number; cantidad: number }
interface Pedido {
  id: string; mesa: number; estado: 'abierto' | 'por_pagar' | 'cerrado'; version: number
  total: number; venta: string | null; lineas: Linea[]
}
interface ReservaDia { id: string; mesa: number; nombre: string; fecha: string; personas: number; estado: string }
type Vista = 'Resumen' | 'Pedidos' | 'Mesas' | 'Productos'
interface MesaMaestra { numero: number; capacidad: number; activa: boolean; estado: Mesa['estado'] }
interface ReservaProxima { id: string; fecha: string }
interface PanelVendedor {
  vendedor: string
  disponibles: number
  total_hoy: number
  pedidos: Array<{ id: string; mesa: number; estado: 'abierto' | 'por_pagar'; total: number }>
  proximas: Record<number, ReservaProxima>
  mesas: MesaMaestra[]
  productos: Producto[]
  historial: Array<{ id: string; fecha: string; mesa: number | null; tipo: string; detalle: {
    total?: number; nombre?: string; horario?: string; producto?: number; cantidad?: number
  } }>
}

const estadoTexto = { libre: 'Libre', seleccion: 'En selección', reservada: 'Reservada', ocupada: 'Ocupada', por_pagar: 'Por pagar' }
const errores: Record<string, string> = {
  CONFLICTO: 'Otra sesión seleccionó la mesa. Elige otra mesa o espera a que se libere.',
  VERSION_ANTIGUA: 'El estado de la mesa cambió. Vuelve a seleccionarla.',
  RETENCION_VENCIDA: 'La selección venció. Puedes volver a seleccionar la mesa.',
  DATOS_INVALIDOS: 'Revisa la fecha, los datos de contacto y la capacidad.',
  ACCESO_DENEGADO: 'La cuenta no tiene acceso de personal.',
  HORARIO_NO_DISPONIBLE: 'La mesa ya no está disponible en ese horario. Elige otra mesa u otro horario.',
  RESERVA_PROXIMA: 'Hay una reserva próxima. Revisa el horario antes de abrir la mesa.',
  RESERVA_CAMBIO: 'La reserva cambió. Revisa la mesa y vuelve a intentarlo.',
  PEDIDO_OTRO_VENDEDOR: 'Esta mesa está asignada a otro vendedor.',
  PRODUCTO_DUPLICADO: 'Ya existe un producto con ese nombre.',
  MESA_EN_USO: 'La mesa tiene un pedido, una reserva o una selección incompatible con el cambio.',
}
const movimientoTexto: Record<string, string> = {
  abrir: 'Pedido abierto', ajustar: 'Pedido actualizado', pedir: 'Cuenta solicitada',
  cerrar: 'Venta cerrada', apertura_forzada: 'Reserva cancelada por apertura forzada',
  mesa: 'Mesa actualizada', producto: 'Producto actualizado',
}
const productoNuevo = () => ({ id: null as number | null, nombre: '', precio: '', activo: true })
const mesaNueva = () => ({ numero: null as number | null, capacidad: 2, activa: true })

function respuestaDefinitiva(error: unknown) {
  const { status, message } = error as Error & { status?: number }
  return Boolean(errores[message] || message === 'OPERACION_REUTILIZADA' || (status && status < 500))
}

function proximoHorario() {
  const intervalo = 15 * 60 * 1000
  const siguiente = new Date((Math.floor(Date.now() / intervalo) + 1) * intervalo)
  return new Intl.DateTimeFormat('sv-SE', {
    timeZone: 'America/Lima', dateStyle: 'short', timeStyle: 'short',
  }).format(siguiente).replace(' ', 'T')
}

export default defineComponent({
  props: { staffMode: Boolean },
  data() {
    return {
      mesas: {} as Record<number, Mesa>, elegida: 0, reloj: Date.now(), desfase: 0,
      conectado: false, generacion: 0, canal: null as RealtimeChannel | null, timer: 0,
      revisionPlano: 0, actualizandoHorario: false, consultaPeriodica: 0,
      ocupado: false, error: '', confirmacion: '', estadoTexto,
      retencion: null as { mesa: number; clave: string; vence: string } | null,
      pendiente: null as { comando: string; parametros: Record<string, unknown> } | null,
      nombre: '', telefono: '', fecha: proximoHorario(), personas: 1,
      email: '', clavePersonal: '', personal: false, planoPublico: false,
      pedido: null as Pedido | null, cantidades: {} as Record<number, number | string>,
      vista: 'Resumen' as Vista,
      vistas: ['Resumen', 'Pedidos', 'Mesas', 'Productos'] as Vista[],
      panel: null as PanelVendedor | null, revisionPanel: 0, movimientoTexto,
      edicionProducto: productoNuevo(), edicionMesa: mesaNueva(), editandoMesa: false,
      confirmarFuerza: null as (ReservaProxima & { mesa: number }) | null,
      aviso: '',
      dia: new Intl.DateTimeFormat('sv-SE', { timeZone: 'America/Lima', dateStyle: 'short' }).format(new Date()),
      reservasDia: null as ReservaDia[] | null,
      pendienteVenta: null as { comando: string; parametros: Record<string, unknown> } | null,
    }
  },
  watch: {
    'mesa.version'() { if (this.personal && !this.ocupado) void this.cargarPedido() },
    personal(activo: boolean) { if (activo) void this.cargarPanel() },
    pedido(actual: Pedido | null, anterior: Pedido | null) {
      if (actual?.id === anterior?.id && actual?.version === anterior?.version) return
      this.cantidades = Object.fromEntries(actual?.lineas.map(linea => [linea.producto, linea.cantidad]) ?? [])
    },
  },
  computed: {
    requiereAcceso() { return this.staffMode && !this.personal && !this.planoPublico },
    mesa() { return this.mesas[this.elegida] },
    reservaProxima(): ReservaProxima | undefined { return this.panel?.proximas[this.elegida] },
    productos(): Producto[] { return this.panel?.productos ?? [] },
    productosPedido(): Producto[] {
      return this.productos.filter(p => p.activo || this.pedido?.lineas.some(l => l.producto === p.id))
    },
    pendientesCierre(): number { return this.panel?.pedidos.filter(p => p.estado === 'por_pagar').length ?? 0 },
    mesasLibres() { return this.panel?.disponibles ?? Object.values(this.mesas).filter(mesa => this.estado(mesa) === 'libre').length },
    inicioReserva() {
      const inicio = new Date(`${this.fecha}:00-05:00`)
      return Number.isFinite(inicio.getTime()) ? inicio.toISOString() : null
    },
    horarioValido(): boolean {
      return this.staffMode || Boolean(this.inicioReserva && Date.parse(this.inicioReserva) > this.reloj + this.desfase)
    },
    intervaloReserva(): string {
      if (!this.inicioReserva) return ''
      const fin = new Date(Date.parse(this.inicioReserva) + 3600000).toISOString()
      return `${this.horaReserva(this.inicioReserva)}–${this.horaReserva(fin)}`
    },
    fechaReservaTexto(): string {
      return this.inicioReserva
        ? new Intl.DateTimeFormat('es-PE', { timeZone: 'America/Lima', dateStyle: 'long' }).format(new Date(this.inicioReserva))
        : ''
    },
    segundos() {
      if (!this.retencion) return 0
      return Math.max(0, Math.ceil((Date.parse(this.retencion.vence) - this.reloj - this.desfase) / 1000))
    },
    seleccionVigente() { return Boolean(this.retencion?.mesa === this.elegida && this.segundos > 0) },
  },
  async mounted() {
    this.timer = window.setInterval(() => { this.reloj = Date.now() }, 250)
    this.consultaPeriodica = window.setInterval(() => {
      if (this.conectado) void this.sincronizarPlano()
    }, 15000)
    window.addEventListener('offline', this.desconectar)
    window.addEventListener('online', this.conectar)
    if (this.staffMode && supabase) this.personal = Boolean((await supabase.auth.getSession()).data.session)
    this.conectar()
  },
  beforeUnmount() {
    window.clearInterval(this.timer)
    window.clearInterval(this.consultaPeriodica)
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
    desconectar() { this.generacion++; this.conectado = false },
    async sincronizarPlano() {
      const revision = ++this.revisionPlano
      const generacion = this.generacion
      const inicio = Date.now()
      try {
        const plano = await rpc<Plano>('obtener_plano_horario', { p_fecha: this.staffMode ? null : this.inicioReserva })
        if (generacion !== this.generacion || revision !== this.revisionPlano) return
        this.desfase = Date.parse(plano.ahora) - (inicio + Date.now()) / 2
        this.mesas = Object.fromEntries(plano.mesas.map(mesa => [mesa.numero, mesa]))
        this.conectado = true
        this.actualizandoHorario = false
        if (this.personal) void this.cargarPanel()
      } catch (error) {
        if (generacion !== this.generacion || revision !== this.revisionPlano) return
        this.error = String(error)
      }
    },
    cambiarHorario() {
      this.actualizandoHorario = true
      this.mesas = {}
      this.elegida = 0
      this.confirmacion = ''
      this.error = ''
      if (this.conectado) void this.sincronizarPlano()
    },
    conectar() {
      if (!supabase) { this.error = 'Configura la URL y la clave publicable de Supabase.'; return }
      if (this.canal) void supabase.removeChannel(this.canal)
      this.desconectar()
      const canal = markRaw(supabase.channel(`plano-${crypto.randomUUID()}`))
      this.canal = canal
      canal.on('postgres_changes', { event: '*', schema: 'public', table: 'mesas' }, () => {
        if (this.canal === canal) void this.sincronizarPlano()
      }).subscribe((estado) => {
        if (this.canal !== canal) return
        this.desconectar()
        if (estado === 'SUBSCRIBED') void this.sincronizarPlano()
      })
    },
    elegir(mesa: Mesa) {
      this.elegida = mesa.numero
      this.confirmacion = ''
      this.error = ''
      this.pedido = null
      if (this.personal) void this.cargarPedido()
    },
    async cargarPanel() {
      const revision = ++this.revisionPanel
      try {
        const panel = await rpc<PanelVendedor>('panel_vendedor')
        if (revision === this.revisionPanel) this.panel = panel
      } catch (error) {
        if (revision === this.revisionPanel) this.error = errores[(error as Error).message] ?? (error as Error).message
      }
    },
    abrirDesdeLista(numero: number) {
      if (!this.mesas[numero]) return
      this.vista = 'Pedidos'
      this.elegir(this.mesas[numero])
    },
    editarProducto(producto: Producto) {
      this.edicionProducto = { ...producto, precio: (producto.precio / 100).toFixed(2) }
    },
    nuevoProducto() { this.edicionProducto = productoNuevo() },
    editarMesa(mesa: MesaMaestra) {
      this.edicionMesa = { numero: mesa.numero, capacidad: mesa.capacidad, activa: mesa.activa }
      this.editandoMesa = true
    },
    nuevaMesa() { this.edicionMesa = mesaNueva(); this.editandoMesa = false },
    async guardarMaestro(tipo: 'producto' | 'mesa') {
      if (this.ocupado || !this.conectado) return
      this.ocupado = true
      this.error = ''
      this.aviso = ''
      try {
        if (tipo === 'producto') {
          const producto = this.edicionProducto
          await rpc('guardar_producto', { p_id: producto.id, p_nombre: producto.nombre,
            p_precio: Math.round(Number(producto.precio) * 100), p_activo: producto.activo })
          this.edicionProducto = productoNuevo()
          this.aviso = 'Producto guardado.'
        } else {
          const mesa = this.edicionMesa
          await rpc('guardar_mesa', { p_numero: mesa.numero, p_capacidad: mesa.capacidad, p_activa: mesa.activa })
          this.nuevaMesa()
          this.aviso = 'Mesa guardada.'
        }
        await this.sincronizarPlano()
      } catch (error) { this.error = errores[(error as Error).message] ?? (error as Error).message }
      finally { this.ocupado = false }
    },
    async consultarReservas() {
      try { this.reservasDia = await rpc<ReservaDia[]>('listar_reservas_dia', { p_dia: this.dia }) }
      catch (error) { this.error = errores[(error as Error).message] ?? (error as Error).message }
    },
    horaReserva(fecha: string) {
      return new Intl.DateTimeFormat('es-PE', { timeZone: 'America/Lima', timeStyle: 'short', hourCycle: 'h23' }).format(new Date(fecha))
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
        if (this.elegida !== mesa.numero || this.mesa?.version !== mesa.version) return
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
        if (pedido.estado === 'cerrado') this.aviso = 'Mesa liberada. Puedes abrir otro pedido.'
      } catch (error) {
        const mensaje = (error as Error).message
        if (respuestaDefinitiva(error)) this.pendienteVenta = null
        this.error = errores[mensaje] ?? mensaje
        if (mensaje === 'VERSION_ANTIGUA') await this.cargarPedido()
      } finally {
        this.ocupado = false
        void this.sincronizarPlano()
      }
    },
    async abrir() {
      const mesa = this.mesa
      if (!mesa || !this.conectado || this.ocupado || this.pendienteVenta) return
      const reserva = this.reservaProxima
      if (mesa.estado === 'reservada') {
        try {
          const id = reserva?.id ?? await rpc<string | null>('reserva_vigente', { p_mesa: mesa.numero })
          if (id && this.elegida === mesa.numero) await this.venta('abrir_pedido', { p_mesa: mesa.numero, p_atender: id })
        } catch (error) { this.error = errores[(error as Error).message] ?? (error as Error).message }
      } else if (reserva) {
        this.confirmarFuerza = { ...reserva, mesa: mesa.numero }
        await this.$nextTick()
        ;(this.$refs.modalReserva as HTMLDialogElement).showModal()
      } else {
        this.aviso = ''
        await this.venta('abrir_pedido', { p_mesa: mesa.numero })
      }
    },
    cerrarModal() { (this.$refs.modalReserva as HTMLDialogElement).close() },
    forzarMesa() {
      if (!this.confirmarFuerza) return
      const { mesa, id } = this.confirmarFuerza
      this.cerrarModal()
      void this.venta('abrir_pedido', { p_mesa: mesa, p_forzar: id })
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
        if (intento.comando.startsWith('retener_mesa') && resultado.vence) {
          this.retencion = { mesa: resultado.mesa.numero, clave: String(intento.parametros.p_credencial), vence: resultado.vence }
        } else {
          this.retencion = null
          this.confirmacion = resultado.reserva ?? ''
        }
        this.pendiente = null
        void this.sincronizarPlano()
      } catch (error) {
        const mensaje = (error as Error).message
        if (respuestaDefinitiva(error)) this.pendiente = null
        this.error = errores[mensaje] ?? mensaje
      } finally { this.ocupado = false }
    },
    retener() {
      if (!this.mesa || !this.horarioValido || this.actualizandoHorario || this.ocupado) return
      const datos = { p_mesa: this.elegida, p_credencial: credencial() }
      void this.ejecutar('retener_mesa_horario', { ...datos, p_fecha: this.inicioReserva })
    },
    finalizar(confirmar: boolean) {
      if (!this.retencion || !this.seleccionVigente) return
      const parametros = { p_mesa: this.elegida, p_credencial: this.retencion.clave }
      if (!confirmar) { void this.ejecutar('cancelar_retencion', parametros); return }
      if (!this.horarioValido) { this.error = errores.DATOS_INVALIDOS; return }
      void this.ejecutar('confirmar_reserva', {
        ...parametros, p_nombre: this.nombre, p_telefono: this.telefono, p_fecha: this.inicioReserva, p_personas: this.personas,
      })
    },
  },
})
</script>

<template>
  <div class="shell" :class="{ 'shell--ventas': staffMode }">
    <header class="topbar">
      <div class="layout topbar-inner">
        <div class="brand"><span class="brand-mark" aria-hidden="true"><i></i><i></i><i></i><i></i></span>Restaurante</div>
        <div v-if="!requiereAcceso" class="topbar-actions">
          <p class="connection" :class="{ 'connection--online': conectado }" role="status">{{ conectado ? 'Plano conectado' : 'Plano sin conexión' }}</p>
          <button v-if="staffMode && !personal" class="topbar-login" @click="planoPublico = false; error = ''">Iniciar sesión</button>
        </div>
      </div>
    </header>
    <main v-if="requiereAcceso" class="layout auth-layout">
      <section class="auth-card">
        <div class="auth-intro">
          <span class="auth-label">Ventas</span>
          <h1>Acceso del personal</h1>
          <p>Entra para gestionar las mesas, los pedidos y el cierre de cuentas del restaurante.</p>
        </div>
        <form class="auth-form" @submit.prevent="iniciarSesion">
          <h2>Iniciar sesión</h2>
          <p v-if="error" class="auth-error" role="alert">{{ error }}</p>
          <label for="correo-personal">Correo</label>
          <input id="correo-personal" v-model="email" required type="email" autocomplete="username">
          <label for="clave-personal">Contraseña</label>
          <input id="clave-personal" v-model="clavePersonal" required type="password" autocomplete="current-password">
          <button class="action action--primary" :disabled="ocupado">{{ ocupado ? 'Iniciando sesión…' : 'Iniciar sesión' }}</button>
          <button type="button" class="auth-link" @click="planoPublico = true; error = ''">Ver plano</button>
        </form>
      </section>
    </main>
    <main v-else class="layout workspace">
    <section v-if="!staffMode" class="restaurant-hero">
      <img :src="'/salon.jpg'" alt="" fetchpriority="high">
      <div>
        <h1>Una mesa para compartir</h1>
        <p>Planea tu visita y elige una mesa del salón en el horario que prefieras.</p>
        <a href="#reservar" class="hero-cta">Reservar una mesa <span aria-hidden="true">↓</span></a>
      </div>
    </section>
    <div id="reservar" class="workspace-heading">
      <h1>{{ staffMode ? 'Punto de venta' : 'Reserva tu mesa' }}</h1>
      <p>{{ staffMode ? (panel ? 'Sesión de ' + panel.vendedor : 'Consulta el salón y gestiona los pedidos por mesa.') : 'Elige la fecha y hora para ver las mesas disponibles.' }}</p>
    </div>
    <nav v-if="personal" class="views" aria-label="Secciones de Ventas">
      <button v-for="seccion in vistas" :key="seccion" :aria-current="vista === seccion ? 'page' : undefined"
        @click="vista = seccion; error = ''; aviso = ''">{{ seccion }}</button>
    </nav>
    <p v-if="error" class="mb-4 rounded-lg bg-rose-50 p-4 text-rose-900" role="alert">{{ error }}</p>
    <p v-if="aviso" class="feedback" role="status">{{ aviso }}</p>
    <button v-if="pendiente" :disabled="!conectado || ocupado" class="mb-4 rounded bg-stone-900 px-4 py-2 text-white disabled:opacity-50" @click="ejecutar(pendiente.comando, pendiente.parametros)">Reintentar operación</button>
    <button v-if="pendienteVenta" :disabled="!conectado || ocupado" class="mb-4 rounded bg-stone-900 px-4 py-2 text-white disabled:opacity-50" @click="venta(pendienteVenta.comando, pendienteVenta.parametros)">Reintentar operación de venta</button>
    <div v-if="!staffMode" class="panel horario">
      <label>Fecha y hora en Lima
        <input v-model="fecha" type="datetime-local" required :disabled="segundos > 0 || ocupado || !!pendiente" @change="cambiarHorario">
      </label>
      <p v-if="!horarioValido">Elige una fecha y hora futura.</p>
      <p v-else-if="actualizandoHorario">Consultando disponibilidad…</p>
      <p v-else>Reserva de una hora · {{ intervaloReserva }} · {{ fechaReservaTexto }}</p>
    </div>
    <section v-if="personal && vista === 'Resumen'" class="overview" aria-label="Resumen del vendedor">
      <div class="metrics">
        <article class="panel metric"><p>Mesas disponibles</p><strong>{{ panel?.disponibles ?? '—' }}</strong></article>
        <article class="panel metric"><p>Vendido hoy</p><strong>{{ panel ? formato(panel.total_hoy) : '—' }}</strong></article>
        <article class="panel metric"><p>Mis pedidos en curso</p><strong>{{ panel?.pedidos.length ?? '—' }}</strong></article>
        <article class="panel metric"><p>Mis cuentas por cerrar</p><strong>{{ panel ? pendientesCierre : '—' }}</strong></article>
      </div>
      <section class="panel activity">
        <h2>Historial de movimientos</h2>
        <p v-if="panel && !panel.historial.length" class="capacity">Todavía no hay movimientos de este vendedor.</p>
        <ol v-else class="record-list">
          <li v-for="movimiento in panel?.historial" :key="movimiento.id">
            <div><strong>{{ movimientoTexto[movimiento.tipo] ?? movimiento.tipo }}</strong>
              <span v-if="movimiento.mesa"> · Mesa {{ movimiento.mesa }}</span>
              <span v-if="movimiento.detalle.nombre"> · {{ movimiento.detalle.nombre }}</span>
              <span v-if="movimiento.detalle.producto"> · {{ productos.find(p => p.id === movimiento.detalle.producto)?.nombre ?? 'Producto' }} × {{ movimiento.detalle.cantidad }}</span>
              <span v-if="movimiento.detalle.horario"> · Reserva de las {{ horaReserva(movimiento.detalle.horario) }}</span>
            </div>
            <small>{{ new Date(movimiento.fecha).toLocaleDateString('es-PE', { timeZone: 'America/Lima' }) }} · {{ horaReserva(movimiento.fecha) }}<template v-if="movimiento.tipo === 'cerrar' && movimiento.detalle.total != null"> · {{ formato(movimiento.detalle.total) }}</template></small>
          </li>
        </ol>
      </section>
    </section>
    <section v-if="personal && vista === 'Productos'" class="work-grid">
      <section class="panel">
        <h2>Carta de productos</h2>
        <ul class="record-list">
          <li v-for="producto in productos" :key="producto.id">
            <div><strong>{{ producto.nombre }}</strong><small>{{ formato(producto.precio) }} · {{ producto.activo ? 'Disponible' : 'Inactivo' }}</small></div>
            <button type="button" class="action action--secondary" :aria-label="'Editar ' + producto.nombre" @click="editarProducto(producto)">Editar</button>
          </li>
        </ul>
      </section>
      <form class="panel master-form" @submit.prevent="guardarMaestro('producto')">
        <h2>{{ edicionProducto.id ? 'Editar producto' : 'Nuevo producto' }}</h2>
        <label>Nombre del producto <input v-model="edicionProducto.nombre" required maxlength="120"></label>
        <label>Precio en soles <input v-model="edicionProducto.precio" type="number" min="0" max="21474836.47" step="0.01" required></label>
        <label class="checkbox"><input v-model="edicionProducto.activo" type="checkbox"> Disponible en la carta</label>
        <button class="action action--primary" :disabled="!conectado || ocupado">Guardar producto</button>
        <button v-if="edicionProducto.id" type="button" class="action action--secondary" @click="nuevoProducto">Cancelar edición</button>
      </form>
    </section>
    <section v-if="personal && vista === 'Mesas'" class="work-grid">
      <section class="panel">
        <h2>Maestro de mesas</h2>
        <ul class="record-list">
          <li v-for="registro in panel?.mesas" :key="registro.numero">
            <div><strong>Mesa {{ registro.numero }}</strong>
              <small>{{ registro.capacidad }} asientos · {{ registro.activa ? estadoTexto[registro.estado] : 'Inactiva' }}</small>
              <small v-if="panel?.proximas[registro.numero]" class="booking-note">Reserva a las {{ horaReserva(panel.proximas[registro.numero].fecha) }}</small>
            </div>
            <button type="button" class="action action--secondary" :aria-label="'Editar mesa ' + registro.numero" @click="editarMesa(registro)">Editar</button>
          </li>
        </ul>
      </section>
      <form class="panel master-form" @submit.prevent="guardarMaestro('mesa')">
        <h2>{{ editandoMesa ? 'Editar mesa' : 'Nueva mesa' }}</h2>
        <label>Número de mesa <input v-model.number="edicionMesa.numero" type="number" min="1" max="2147483647" required :disabled="editandoMesa"></label>
        <label>Asientos <input v-model.number="edicionMesa.capacidad" type="number" min="1" max="2147483647" required></label>
        <label class="checkbox"><input v-model="edicionMesa.activa" type="checkbox"> Mesa activa</label>
        <button class="action action--primary" :disabled="!conectado || ocupado">Guardar mesa</button>
        <button v-if="editandoMesa" type="button" class="action action--secondary" @click="nuevaMesa()">Cancelar edición</button>
      </form>
    </section>
    <section v-if="personal && vista === 'Pedidos' && panel?.pedidos.length" class="panel own-orders">
      <h2>Mis pedidos abiertos</h2>
      <div><button v-for="orden in panel.pedidos" :key="orden.id" class="action action--secondary" @click="abrirDesdeLista(orden.mesa)">
        Mesa {{ orden.mesa }} · {{ orden.estado === 'por_pagar' ? 'Por pagar' : 'En curso' }} · {{ formato(orden.total) }}
      </button></div>
    </section>
    <div v-if="!personal || vista === 'Pedidos'" class="work-grid">
      <section class="panel plan" aria-label="Plano del restaurante">
        <div class="panel-heading">
          <h2>Plano del salón</h2>
          <span v-if="conectado" class="availability">{{ mesasLibres }} {{ mesasLibres === 1 ? 'mesa libre' : 'mesas libres' }}</span>
        </div>
        <div class="floor">
          <button v-for="m in mesas" :key="m.numero" class="table-card" :data-state="estado(m)"
            :style="{ gridColumn: m.x, gridRow: m.y }" :aria-pressed="elegida === m.numero" @click="elegir(m)">
            <strong>Mesa {{ m.numero }}</strong>
            <span class="capacity">{{ m.capacidad }} personas</span>
            <span class="status-chip" :data-state="estado(m)">{{ estadoTexto[estado(m)] }}</span>
            <small v-if="personal && panel?.proximas[m.numero]" class="booking-note">Reserva {{ horaReserva(panel.proximas[m.numero].fecha) }}</small>
          </button>
        </div>
        <div class="legend">
          <span v-for="(label, estado) in estadoTexto" :key="estado" :data-state="estado">{{ label }}</span>
        </div>
      </section>
      <section v-if="mesa" class="panel detail">
        <div class="panel-heading">
          <h2>Mesa {{ mesa.numero }}</h2>
          <span class="status-chip" :data-state="estado(mesa)">{{ estadoTexto[estado(mesa)] }}</span>
        </div>
        <p class="capacity">Hasta {{ mesa.capacidad }} personas</p>
        <p v-if="confirmacion" class="mt-4 break-all text-emerald-900" role="status">Reserva confirmada. Código {{ confirmacion }}</p>
        <button v-if="!staffMode && estado(mesa) === 'libre'" class="mt-4 rounded bg-emerald-900 px-4 py-2 text-white disabled:opacity-50"
          :disabled="!conectado || !horarioValido || actualizandoHorario || ocupado || !!pendiente || (segundos > 0 && !seleccionVigente)" @click="retener">Seleccionar mesa</button>
        <form v-if="!staffMode && retencion?.mesa === mesa.numero" class="mt-5 grid gap-3" @submit.prevent="finalizar(true)">
          <p v-if="seleccionVigente" class="timer">Tiempo restante {{ segundos }} s</p>
          <p v-else>Selección vencida. Tus datos siguen en el formulario.</p>
          <label>Nombre <input v-model="nombre" required maxlength="120" class="w-full rounded border p-2"></label>
          <label>Teléfono <input v-model="telefono" required type="tel" class="w-full rounded border p-2"></label>
          <label>Personas <input v-model.number="personas" required type="number" min="1" :max="mesa.capacidad" class="w-full rounded border p-2"></label>
          <p class="text-sm text-stone-600">La mesa se reserva durante una hora a partir del horario elegido.</p>
          <div class="flex flex-wrap gap-2">
            <button :disabled="!conectado || ocupado || !!pendiente || !seleccionVigente" class="rounded bg-emerald-900 px-4 py-2 text-white disabled:opacity-50">Confirmar reserva</button>
            <button type="button" :disabled="!conectado || ocupado || !!pendiente || !seleccionVigente" class="rounded border px-4 py-2 disabled:opacity-50" @click="finalizar(false)">Cancelar selección</button>
          </div>
        </form>
        <div v-if="personal" class="mt-5 grid gap-3">
          <p v-if="reservaProxima" class="booking-note">Reserva a las {{ horaReserva(reservaProxima.fecha) }}.</p>
          <div v-if="estado(mesa) === 'libre' || mesa.estado === 'reservada'" class="flex flex-wrap gap-2">
            <button :disabled="!conectado || ocupado || !!pendiente || !!pendienteVenta" class="rounded bg-emerald-900 px-4 py-2 text-white disabled:opacity-50" @click="abrir">
              {{ mesa.estado === 'reservada' ? 'Atender reserva' : reservaProxima ? 'Revisar apertura forzada' : 'Abrir mesa' }}
            </button>
          </div>
          <p v-if="!pedido && (mesa.estado === 'ocupada' || mesa.estado === 'por_pagar')" class="capacity">La mesa tiene un pedido activo. Solo su vendedor puede gestionarlo.</p>
          <template v-if="pedido">
            <h3 class="order-heading">Pedido</h3>
            <div v-if="pedido.estado === 'abierto'" class="product-list">
              <form v-for="producto in productosPedido" :key="producto.id" class="product-row"
                @submit.prevent="guardarCantidad($event, producto.id)">
                <label :for="'cantidad-' + producto.id"><strong>{{ producto.nombre }}</strong><small>{{ formato(producto.precio) }}</small></label>
                <input :id="'cantidad-' + producto.id" name="cantidad" :value="cantidades[producto.id] ?? 0"
                  @input="cantidades[producto.id] = ($event.target as HTMLInputElement).value"
                  type="number" min="0" max="2147483647" required class="w-16 rounded border p-1">
                <button :disabled="!conectado || ocupado || !!pendienteVenta" class="rounded border px-2 py-1 disabled:opacity-50">Guardar</button>
              </form>
            </div>
            <ul v-else class="grid gap-1">
              <li v-for="linea in pedido.lineas" :key="linea.producto">{{ linea.cantidad }} × {{ productos.find(p => p.id === linea.producto)?.nombre ?? linea.producto }}</li>
            </ul>
            <p class="order-total"><span>Total</span> <strong>{{ formato(pedido.total) }}</strong></p>
            <button v-if="pedido.estado === 'abierto'" :disabled="!conectado || ocupado || !!pendienteVenta" class="rounded bg-stone-900 px-4 py-2 text-white disabled:opacity-50" @click="comandar('pedir_cuenta')">Pedir cuenta</button>
            <button v-if="pedido.estado === 'por_pagar'" :disabled="!conectado || ocupado || !!pendienteVenta" class="rounded bg-emerald-900 px-4 py-2 text-white disabled:opacity-50" @click="comandar('cerrar_cuenta')">Cerrar cuenta</button>
            <p v-if="pedido.venta" class="break-all text-emerald-900" role="status">Venta registrada. Código {{ pedido.venta }}</p>
          </template>
        </div>
      </section>
      <section v-else class="panel detail detail-empty">
        <span class="empty-mark" aria-hidden="true"></span>
        <h2>{{ staffMode ? 'Detalle de mesa' : 'Tu reserva' }}</h2>
        <p>{{ staffMode ? 'Selecciona una mesa del plano para ver su estado.' : 'Selecciona una mesa del plano para ver su capacidad y disponibilidad.' }}</p>
      </section>
    </div>
    <section v-if="personal && vista === 'Resumen'" class="panel day">
      <h2 class="mb-4">Reservas del día</h2>
      <form class="flex flex-wrap items-end gap-3" @submit.prevent="consultarReservas">
        <label>Fecha en Lima <input v-model="dia" required type="date" class="block rounded border p-2" @change="reservasDia = null"></label>
        <button :disabled="!conectado" class="rounded bg-stone-900 px-4 py-2 text-white disabled:opacity-50">Consultar</button>
      </form>
      <p v-if="reservasDia?.length === 0" class="mt-3">No hay reservas para esta fecha.</p>
      <ul v-if="reservasDia?.length" class="mt-3 divide-y divide-stone-200">
        <li v-for="reserva in reservasDia" :key="reserva.id" class="py-2">
          {{ horaReserva(reserva.fecha) }}–{{ horaReserva(new Date(Date.parse(reserva.fecha) + 3600000).toISOString()) }} · Mesa {{ reserva.mesa }} · {{ reserva.nombre }} · {{ reserva.personas }} personas · {{ reserva.estado }}
        </li>
      </ul>
    </section>
    <dialog v-if="personal" ref="modalReserva" class="force-dialog" aria-labelledby="titulo-forzar"
      @close="confirmarFuerza = null">
      <h2 id="titulo-forzar">¿Cancelar la reserva y abrir la mesa?</h2>
      <p v-if="confirmarFuerza">La mesa {{ confirmarFuerza.mesa }} tiene una reserva a las {{ horaReserva(confirmarFuerza.fecha) }}. Si continúas, se cancelará y el movimiento quedará registrado a tu nombre.</p>
      <div>
        <button type="button" class="action action--secondary" autofocus @click="cerrarModal">Volver</button>
        <button type="button" class="action action--danger" :disabled="!conectado || ocupado" @click="forzarMesa">Cancelar reserva y abrir</button>
      </div>
    </dialog>
    </main>
  </div>
</template>

<style scoped>
.shell {
  --surface: #fffdfa;
  --canvas: #f4f1ea;
  --ink: #252b25;
  --muted: #59645d;
  --line: #dedfd6;
  --accent: #245846;
  --focus: #26765e;
  min-height: 100dvh;
  background: var(--canvas);
  color: var(--ink);
  font-family: system-ui, sans-serif;
}

.shell--ventas {
  --surface: #ffffff;
  --canvas: #f2f5f4;
  --ink: #152b27;
  --muted: #506460;
  --line: #dce5e1;
  --accent: #145748;
}

.layout {
  width: min(100% - 2rem, 75rem);
  margin-inline: auto;
}

.topbar { background: var(--surface); border-bottom: 1px solid var(--line); }
.shell--ventas .topbar { background: #112e29; color: #fff; border-color: #112e29; }
.topbar-inner { display: flex; align-items: center; justify-content: space-between; min-height: 4.25rem; gap: .75rem; }
.topbar-actions { display: flex; align-items: center; justify-content: end; flex-wrap: wrap; gap: .4rem .8rem; }
.topbar-login { font-size: .79rem; font-weight: 650; color: #e7f4df; text-decoration: underline; text-underline-offset: .2em; }
.brand { display: flex; align-items: center; gap: .65rem; font-size: 1rem; font-weight: 720; }
.brand-mark { display: grid; grid-template-columns: repeat(2, 1fr); gap: 3px; background: var(--accent); padding: 7px; border-radius: 9px; }
.brand-mark i { width: 5px; height: 5px; border-radius: 1px; background: #e7f4df; }
.brand-mark i:last-child { background: #a7cfb6; }
.connection { display: flex; align-items: center; gap: .45rem; border-radius: 999px; padding: .3rem .6rem; font-size: .75rem; font-weight: 650; color: #805125; background: #f9ebd9; white-space: nowrap; }
.connection--online { color: #196047; background: #e3f3e8; }
.connection::before,
.status-chip::before,
.legend span::before { content: ''; width: .43rem; height: .43rem; flex: 0 0 .43rem; border-radius: 50%; background: currentColor; }

.workspace { padding-block: clamp(1.75rem, 4vw, 3.5rem); }
.workspace-heading { margin-bottom: 1.65rem; }
.workspace-heading h1 { font-family: Georgia, serif; font-size: clamp(2.4rem, 6vw, 4.25rem); letter-spacing: -.05em; font-weight: 500; line-height: 1.06; }
.shell--ventas .workspace-heading h1 { font-family: inherit; font-size: clamp(2rem, 4.5vw, 3.3rem); font-weight: 750; }
.workspace-heading p { margin-top: .6rem; color: var(--muted); line-height: 1.55; }

.panel { min-width: 0; border: 1px solid var(--line); border-radius: 18px; padding: clamp(1rem, 2.8vw, 1.65rem); background: var(--surface); box-shadow: 0 3px 14px #18342a08; }
.panel h2 { font-size: 1.15rem; font-weight: 740; line-height: 1.25; letter-spacing: -.025em; }
.panel-heading { display: flex; align-items: center; justify-content: space-between; flex-wrap: wrap; gap: .5rem; }
.work-grid { display: grid; align-items: start; gap: 1rem; }
.action { border-radius: 9px; min-height: 2.65rem; padding: .55rem .85rem; font-weight: 680; }
.action--primary { color: #fff; background: var(--accent); }
.action:disabled { opacity: .5; }
.action--secondary { border: 1px solid var(--line); background: var(--surface); color: var(--accent); }
.action--danger { background: #972e32; color: white; }
.views { display: flex; flex-wrap: wrap; gap: .35rem; padding: .35rem; margin-bottom: 1rem; border: 1px solid var(--line); border-radius: 12px; background: var(--surface); }
.views button { min-height: 2.7rem; border-radius: 8px; padding: .45rem .8rem; color: var(--muted); font-weight: 680; }
.views button[aria-current] { background: var(--accent); color: #fff; }
.feedback { background: #e7f5eb; color: #216044; border-radius: 8px; margin-bottom: 1rem; padding: .65rem .85rem; }
.metrics { display: grid; grid-template-columns: repeat(auto-fit, minmax(min(100%, 11rem), 1fr)); gap: .75rem; }
.metric p { color: var(--muted); font-size: .85rem; }
.metric strong { display: block; margin-top: .35rem; font-size: clamp(1.4rem, 3vw, 2rem); font-variant-numeric: tabular-nums; }
.activity { margin-top: 1rem; }
.activity > .capacity { margin-top: .75rem; }
.record-list { margin-top: .65rem; }
.record-list li { display: flex; align-items: center; justify-content: space-between; flex-wrap: wrap; gap: .3rem .6rem; padding-block: .65rem; border-bottom: 1px solid var(--line); font-size: .9rem; }
.record-list li:last-child { border-bottom: 0; }
.record-list small { display: block; color: var(--muted); font-size: .77rem; }
.master-form { display: grid; gap: .7rem; }
.master-form label { display: grid; gap: .3rem; font-size: .86rem; font-weight: 650; }
.master-form input:not([type='checkbox']) { width: 100%; padding: .5rem; border: 1px solid var(--line); }
.master-form .checkbox { display: flex; align-items: center; gap: .45rem; }
.own-orders { margin-bottom: .9rem; }
.own-orders div { display: flex; flex-wrap: wrap; gap: .45rem; margin-top: .7rem; }
.booking-note, .record-list .booking-note { color: #78501b; font-size: .79rem; font-weight: 650; }
.force-dialog { margin: auto; width: min(100% - 2rem, 29rem); padding: 1.4rem; border-radius: 14px; background: var(--surface); color: var(--ink); }
.force-dialog::backdrop { background: #101e19a8; }
.force-dialog h2 { font-size: 1.2rem; font-weight: 750; }
.force-dialog p { margin-block: .7rem 1rem; color: var(--muted); }
.force-dialog div { display: flex; flex-wrap: wrap; gap: .5rem; }
.restaurant-hero { position: relative; isolation: isolate; overflow: hidden; min-height: clamp(19rem, 42vw, 31rem); display: grid; align-items: end; border-radius: 21px; margin-bottom: clamp(1.8rem, 4vw, 3rem); color: #fff; background: #152b25; }
.restaurant-hero img { position: absolute; z-index: -2; inset: 0; width: 100%; height: 100%; object-fit: cover; object-position: center 54%; }
.restaurant-hero::before { content: ''; position: absolute; z-index: -1; inset: 0; background: linear-gradient(90deg, #10211fea, #10211fa0 50%, #10211f15), linear-gradient(0deg,#10211fb5,transparent 65%); }
.restaurant-hero div { width: min(100%, 39rem); padding: clamp(1.45rem, 6vw, 4rem); }
.restaurant-hero h1 { font-family: Georgia, serif; font-size: clamp(2.5rem, 7vw, 5rem); letter-spacing: -.05em; line-height: 1.01; }
.restaurant-hero p { margin-top: .8rem; color: #f3eadc; line-height: 1.5; }
.hero-cta { display: inline-flex; gap: .7rem; padding: .8rem 1rem; margin-top: 1.2rem; border-radius: 9px; background: #f8edda; color: #18382c; font-weight: 720; }
#reservar { scroll-margin-block-start: 1rem; }

.auth-layout { min-height: calc(100dvh - 4.25rem); display: grid; place-items: center; padding-block: 1.5rem; }
.auth-card {
  display: grid;
  width: min(100%, 53rem);
  overflow: hidden;
  border: 1px solid var(--line);
  border-radius: 20px;
  background: var(--surface);
  box-shadow: 0 17px 45px #16392f16;
}
.auth-intro {
  padding: clamp(1.5rem, 5vw, 2.8rem);
  background: radial-gradient(ellipse at 100% 100%, #2c6151, transparent 70%), #153a32;
  color: #fff;
}
.auth-label { color: #c3e1cf; font-weight: 650; font-size: .83rem; }
.auth-intro h1 { margin-top: .55rem; font-size: clamp(1.85rem, 5vw, 2.95rem); font-weight: 730; letter-spacing: -.05em; line-height: 1.1; }
.auth-intro p { margin-top: .85rem; max-width: 30ch; color: #d7ecdf; font-size: .92rem; line-height: 1.55; }
.auth-form { display: grid; gap: .45rem; align-content: center; padding: clamp(1.45rem, 5vw, 2.8rem); }
.auth-form h2 { margin-bottom: .6rem; font-size: 1.25rem; font-weight: 730; letter-spacing: -.025em; }
.auth-form label { margin-top: .22rem; font-size: .85rem; font-weight: 620; }
.auth-form input { width: 100%; min-width: 0; min-height: 2.85rem; border: 1px solid #c8d5d0; border-radius: 9px; padding: .55rem .7rem; }
.auth-form .action { min-height: 2.85rem; margin-top: .6rem; }
.auth-link { justify-self: center; min-height: 2.7rem; color: var(--accent); font-size: .84rem; font-weight: 680; text-decoration: underline; text-underline-offset: .2em; }
.auth-error { border-radius: 8px; padding: .55rem .65rem; background: #fcebed; color: #8d3641; font-size: .85rem; }

.availability { font-size: .79rem; font-weight: 670; color: var(--muted); }
.floor {
  display: grid;
  grid-auto-columns: minmax(0, 1fr);
  gap: .65rem;
  margin-top: .9rem;
  padding: clamp(.55rem, 2vw, 1.2rem);
  border: 1px solid var(--line);
  border-radius: 13px;
  background-color: var(--canvas);
  background-image: radial-gradient(#8a9b8e4a .75px, transparent .75px);
  background-size: 13px 13px;
}
.floor:empty { min-height: 6rem; }
.table-card {
  display: grid;
  justify-items: start;
  align-content: center;
  min-width: 0;
  min-height: 7.5rem;
  gap: .18rem;
  padding: clamp(.6rem, 2vw, 1rem);
  text-align: left;
  border: 1px solid var(--state-border);
  border-radius: 12px;
  background: var(--surface);
}
.table-card[aria-pressed='true'] { box-shadow: 0 0 0 2px var(--accent); }
.table-card:hover { background: var(--state-soft); }
.table-card strong { font-size: clamp(1rem, 2vw, 1.23rem); line-height: 1.2; }
.capacity { color: var(--muted); font-size: .83rem; }
.status-chip {
  display: inline-flex;
  align-items: center;
  gap: .35rem;
  background: var(--state-soft);
  color: var(--state-text);
  border-radius: 7px;
  font-size: .72rem;
  font-weight: 680;
  padding: .14rem .4rem;
}
.table-card .status-chip { margin-top: .35rem; }
.legend { display: flex; flex-wrap: wrap; gap: .45rem .85rem; margin-top: .95rem; }
.legend span { display: inline-flex; align-items: center; gap: .35rem; color: var(--state-text); font-size: .75rem; }
[data-state='libre'] { --state-border: #b6d8c6; --state-soft: #e7f5eb; --state-text: #216044; }
[data-state='seleccion'] { --state-border: #bad5e7; --state-soft: #e7f2fa; --state-text: #24597b; }
[data-state='reservada'] { --state-border: #e5d39a; --state-soft: #faf2d6; --state-text: #725619; }
[data-state='ocupada'] { --state-border: #e7bec1; --state-soft: #fcebed; --state-text: #8d3641; }
[data-state='por_pagar'] { --state-border: #ebc7aa; --state-soft: #fbeee3; --state-text: #8a4c23; }

.detail > .capacity { margin-top: .35rem; }
.detail-empty { min-height: 16rem; display: grid; align-content: center; justify-items: center; gap: .65rem; text-align: center; }
.detail-empty p { max-width: 24ch; color: var(--muted); font-size: .88rem; line-height: 1.5; }
.empty-mark { background: color-mix(in srgb, var(--accent), white 90%); border: 1px solid var(--line); border-radius: 10px; height: 2.6rem; width: 2.6rem; display: grid; place-items: center; }
.empty-mark::before { content: ''; width: 1rem; height: .8rem; border: 2px solid var(--accent); border-radius: 3px; box-shadow: -3px 0 0 -1px var(--accent), 3px 0 0 -1px var(--accent); }
.timer { color: #24597b; background: #edf5fa; padding: .55rem .7rem; border-radius: 8px; font-size: .82rem; font-weight: 670; font-variant-numeric: tabular-nums; }
.order-heading { font-size: .94rem; font-weight: 740; }
.product-list { border-block: 1px solid var(--line); }
.product-row { display: grid; grid-template-columns: minmax(0, 1fr) 3.5rem auto; align-items: center; gap: .4rem; padding-block: .65rem; }
.product-row + .product-row { border-top: 1px solid var(--line); }
.product-row label { display: grid; font-size: .82rem; }
.product-row small { color: var(--muted); font-size: .74rem; }
.product-row input { width: 100%; }
.order-total { display: flex; align-items: center; justify-content: space-between; padding: .75rem; border-radius: 9px; background: var(--canvas); font-size: .9rem; font-weight: 660; }
.order-total strong { font-size: 1.2rem; font-variant-numeric: tabular-nums; }
.day { margin-top: 1rem; }
.horario { margin-bottom: 1rem; display: flex; flex-wrap: wrap; align-items: end; gap: .75rem; }
.horario label { display: grid; gap: .3rem; font-size: .86rem; font-weight: 680; }
.horario input { border: 1px solid var(--line); padding: .5rem .65rem; }
.horario p { padding-bottom: .5rem; color: var(--muted); font-size: .85rem; }
.panel input { min-width: 0; max-width: 100%; border-color: var(--line); border-radius: 8px; }
.panel button:not(.table-card) { min-height: 2.55rem; }
.shell :is(button, input):focus-visible { outline: 2px solid var(--focus); outline-offset: 3px; }

@media (min-width: 48rem) {
  .work-grid { grid-template-columns: minmax(0, 1.3fr) minmax(0, 1fr); gap: 1.25rem; }
  .auth-card { grid-template-columns: minmax(0, .95fr) minmax(0, 1.05fr); }
  .auth-intro { display: grid; align-content: center; }
}
</style>
