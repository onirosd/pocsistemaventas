import { defineStore } from 'pinia'
import { computed, ref } from 'vue'
import { categorias, type Producto } from '@/data/catalogo'
import { configurarMoneda, dinero, hora } from '@/lib/formato'
import { avisoReserva } from '@/lib/avisoReserva'
import { rpc, supabase } from '@/services/sync'

export type EstadoMesa = 'libre' | 'seleccion' | 'reservada' | 'ocupada' | 'por_pagar'
export type MetodoPago = 'efectivo' | 'tarjeta' | 'bizum'
export interface Reserva {
  id: string; nombre: string; hora: string; fecha: string; personas: number; telefono?: string
  observaciones?: string; origen: 'web'
}
export type FormaMesa = 'cuadrada' | 'rectangular' | 'redonda'
export interface Mesa {
  numero: number; capacidad: number; zona: string; forma: FormaMesa; activa: boolean; estado: EstadoMesa
  abiertaEn?: number; comensales?: number; reserva?: Reserva; reservaBloquea: boolean
}
export interface ItemPedido { productoId: string; nombre: string; precio: number; cantidad: number; nota?: string }
type MetodoRegistrado = MetodoPago | 'sin_registro'
interface PagoVenta {
  metodo: MetodoRegistrado
  importe: number
  etiqueta?: string
  recibido?: number
  moneda_original?: string
  importe_original?: number
}
export interface Pago extends Omit<PagoVenta, 'metodo' | 'etiqueta'> {
  id: number
  metodo: MetodoPago
  etiqueta: string
  cuota?: number
  unidades?: string[]
}
interface LineaVenta { producto: number; nombre: string; precio: number; cantidad: number; nota?: string }
export interface Venta {
  id: string; mesa: number; total: number; fecha: number; items: number; moneda: string
  pagos: PagoVenta[]; detalle: LineaVenta[]
}
export interface Aviso { id: number; texto: string; tipo: 'info' | 'reserva' | 'ok' | 'alerta' }

interface Pedido {
  id: string; mesa: number; version: number; estado: 'abierto' | 'por_pagar' | 'cerrado'; total: number
  abierto_en: string; comensales: number | null
  lineas: { producto: number; precio: number; cantidad: number; nombre: string; nota: string | null }[]
}
interface Salon {
  vendedor: string; moneda: string
  mesas: (Omit<Mesa, 'estado' | 'reservaBloquea'> & { estado: Exclude<EstadoMesa, 'seleccion'>; vence: string | null })[]
  productos: { id: number; nombre: string; precio: number; categoria: string; activo: boolean; foto: string | null; orden_carta: number | null }[]
  reservas: (Omit<Reserva, 'hora' | 'origen'> & { mesa: number })[]
  ventas: (Omit<Venta, 'fecha' | 'pagos' | 'detalle'> & {
    fecha: string; metodo: MetodoPago | null; pagos?: PagoVenta[] | null; detalle?: LineaVenta[]
  })[]
  historial: { id: number; fecha: string; mesa: number | null; tipo: string }[]
  pedidos: Pedido[]
}

const errores: Record<string, string> = {
  PAGOS_INVALIDOS: 'Revisa los importes y métodos de pago.',
  PAGOS_NO_COINCIDEN: 'El total de los pagos debe coincidir con la cuenta.',
  ACCESO_DENEGADO: 'Esta cuenta no tiene acceso de vendedor.',
  DATOS_INVALIDOS: 'Revisa los datos de la operación.',
  CONFLICTO: 'El estado de la mesa o del pedido cambió. Vuelve a intentarlo.',
  VERSION_ANTIGUA: 'El pedido cambió. Revisa las cantidades y vuelve a intentarlo.',
  PEDIDO_OTRO_VENDEDOR: 'El pedido pertenece a otro vendedor.',
  RESERVA_PROXIMA: 'La mesa tiene una reserva en los próximos 30 minutos.',
  RESERVA_CAMBIO: 'La reserva cambió. Revisa el salón.',
  HORARIO_NO_DISPONIBLE: 'La reserva no se puede atender en este momento.',
  MESA_EN_USO: 'La mesa tiene un pedido o una reserva que impide cambiarla.',
  PRODUCTO_DUPLICADO: 'Ya existe un producto con ese nombre.',
}
const mensaje = (error: unknown) => errores[(error as Error).message] ?? (error as Error).message
const diaMadrid = new Intl.DateTimeFormat('sv-SE', { timeZone: 'Europe/Madrid', dateStyle: 'short' })

export const usePos = defineStore('pos', () => {
  const sesion = ref<{ nombre: string; email: string; rol: string } | null>(null)
  const salon = ref<Salon | null>(null)
  const seleccion = ref<number | null>(null)
  const avisos = ref<Aviso[]>([])
  const ahora = ref(Date.now())
  const conectado = ref(false)
  const ocupado = ref(false)
  let reloj: ReturnType<typeof setInterval> | undefined
  let cancelarCanal: (() => void) | undefined
  let revision = 0
  let idAviso = 0

  const reservarVista = (r: Salon['reservas'][number]): Reserva & { mesa: number } =>
    ({ ...r, hora: hora(new Date(r.fecha)), origen: 'web' })
  const mesas = computed<Mesa[]>(() => salon.value?.mesas.map(m => {
    const pedido = salon.value?.pedidos.find(p => p.mesa === m.numero)
    const proxima = salon.value?.reservas.find(r => r.mesa === m.numero && avisoReserva(r.fecha, ahora.value).visible)
    return {
      ...m, estado: m.estado === 'libre' && m.vence && Date.parse(m.vence) > ahora.value ? 'seleccion' : m.estado,
      abiertaEn: pedido ? Date.parse(pedido.abierto_en) : undefined, comensales: pedido?.comensales ?? undefined,
      reserva: proxima ? reservarVista(proxima) : undefined,
      reservaBloquea: proxima ? avisoReserva(proxima.fecha, ahora.value).bloquea : false,
    }
  }) ?? [])
  const mesasActivas = computed(() => mesas.value.filter(m => m.activa))
  const productos = computed<Producto[]>(() => salon.value?.productos.filter(p => p.categoria !== 'demo').toSorted((a, b) => (a.orden_carta ?? Infinity) - (b.orden_carta ?? Infinity) || a.nombre.localeCompare(b.nombre, 'es')).map(p => ({
    id: String(p.id), nombre: p.nombre, precio: p.precio / 100, categoria: p.categoria,
    categoriaNombre: categorias.find(c => c.id === p.categoria)?.nombre ?? 'General',
    foto: p.foto ?? undefined, disponible: p.activo,
  })) ?? [])
  const pedidos = computed<Record<number, ItemPedido[]>>(() => Object.fromEntries(
    (salon.value?.pedidos ?? []).map(p => [p.mesa, p.lineas.map(l => ({
      productoId: String(l.producto), nombre: l.nombre, precio: l.precio / 100, cantidad: l.cantidad, nota: l.nota ?? undefined,
    }))]),
  ))
  const ventas = computed<Venta[]>(() => salon.value?.ventas.map(v => ({
    ...v, total: v.total / 100, fecha: Date.parse(v.fecha),
    pagos: (v.pagos ?? [{ metodo: v.metodo ?? 'sin_registro', importe: v.total }]).map(p => ({
      ...p, importe: p.importe / 100,
      recibido: p.recibido === undefined ? undefined : p.recibido / 100,
      importe_original: p.importe_original === undefined ? undefined : p.importe_original / 100,
    })),
    detalle: (v.detalle ?? []).map(l => ({ ...l, precio: l.precio / 100 })),
  })) ?? [])
  const reservasHoy = computed(() => (salon.value?.reservas ?? [])
    .filter(r => diaMadrid.format(new Date(r.fecha)) === diaMadrid.format(ahora.value)).map(reservarVista))
  const mesa = (n: number) => mesas.value.find(m => m.numero === n)
  const pedido = (n: number) => salon.value?.pedidos.find(p => p.mesa === n)
  const puedeEditar = (n: number) => Boolean(pedido(n))
  const totalMesa = (n: number) => (pedido(n)?.total ?? 0) / 100
  const unidadesMesa = (n: number) => (pedidos.value[n] ?? []).reduce((s, i) => s + i.cantidad, 0)
  const libres = computed(() => mesasActivas.value.filter(m => m.estado === 'libre' && !m.reservaBloquea).length)
  const enCurso = computed(() => salon.value?.pedidos.filter(p => p.estado === 'abierto').length ?? 0)
  const porCobrar = computed(() => salon.value?.pedidos.filter(p => p.estado === 'por_pagar').length ?? 0)
  const ventasMonedaActual = computed(() => ventas.value.filter(v => v.moneda === salon.value?.moneda))
  const vendidoHoy = computed(() => ventasMonedaActual.value.reduce((s, v) => s + v.total, 0))
  const historial = computed(() => salon.value?.historial ?? [])

  function avisar(texto: string, tipo: Aviso['tipo'] = 'info') {
    const id = ++idAviso
    avisos.value.push({ id, texto, tipo })
    setTimeout(() => { avisos.value = avisos.value.filter(a => a.id !== id) }, 4400)
  }

  async function actualizar(anunciar = false) {
    const solicitud = ++revision
    const datos = await rpc<Salon>('salon_sonqo')
    if (solicitud !== revision) return
    if (anunciar && salon.value) {
      const cita = datos.reservas.find(r => !salon.value?.reservas.some(a => a.id === r.id))
      if (cita) avisar(`Nueva reserva web · Mesa ${cita.mesa} · ${hora(new Date(cita.fecha))}`, 'reserva')
    }
    configurarMoneda(datos.moneda)
    salon.value = datos
    ahora.value = Date.now()
  }

  async function ejecutar(accion: () => Promise<unknown>, exito?: string) {
    if (ocupado.value) return false
    if (!conectado.value) { avisar('Sin conexión con el salón.', 'alerta'); return false }
    ocupado.value = true
    try {
      await accion()
      if (exito) avisar(exito, 'ok')
      return true
    } catch (error) {
      avisar(mensaje(error), 'alerta')
      return false
    } finally {
      try { await actualizar() } catch { avisar('No se pudo actualizar el salón.', 'alerta') }
      ocupado.value = false
    }
  }

  function operar(comando: string, datos: Record<string, unknown>) {
    return rpc<Pedido>('operar_pos_sonqo', { p_comando: comando, p_operacion: crypto.randomUUID(), p_datos: datos }, true)
  }
  function operarPedido(n: number, comando: string, extra: Record<string, unknown> = {}, exito?: string) {
    const actual = pedido(n)
    if (!actual) { avisar('Esta mesa tiene un pedido de otro vendedor.', 'alerta'); return Promise.resolve(false) }
    return ejecutar(() => operar(comando, { pedido: actual.id, version: actual.version, ...extra }), exito)
  }
  async function abrirMesa(n: number, comensales: number, forzar = false) {
    const actual = mesa(n)
    if (!actual) return false
    const datos: Record<string, unknown> = { mesa: n, comensales }
    if (actual.estado === 'reservada' && actual.reserva) datos.reserva = actual.reserva.id
    if (forzar) {
      if (!actual.reserva || !actual.reservaBloquea) return false
      datos.forzar = actual.reserva.id
    }
    return ejecutar(() => operar('abrir', datos), forzar ? `Reserva cancelada · Mesa ${n} abierta` : `Mesa ${n} abierta`)
  }
  const agregar = (n: number, p: Producto) => operarPedido(n, 'ajustar', {
    producto: Number(p.id), cantidad: (pedidos.value[n]?.find(i => i.productoId === p.id)?.cantidad ?? 0) + 1,
  })
  function cambiarCantidad(n: number, idx: number, delta: number) {
    const item = pedidos.value[n]?.[idx]
    if (item) void operarPedido(n, 'ajustar', { producto: Number(item.productoId), cantidad: Math.max(0, item.cantidad + delta) })
  }
  function anotar(n: number, idx: number, nota: string) {
    const item = pedidos.value[n]?.[idx]
    return item ? operarPedido(n, 'anotar', { producto: Number(item.productoId), nota }) : Promise.resolve(false)
  }
  const pedirCuenta = (n: number) => operarPedido(n, 'pedir', {}, `Cuenta solicitada · Mesa ${n}`)
  const volverAPedido = (n: number) => operarPedido(n, 'volver')
  async function cobrar(n: number, cobro: MetodoPago | Pago[]) {
    const datos = typeof cobro === 'string' ? { metodo: cobro } : {
      pagos: cobro.map(({ metodo, importe, recibido, etiqueta, moneda_original, importe_original }) => ({
        metodo, importe: Math.round(importe * 100), etiqueta,
        recibido: recibido === undefined ? undefined : Math.round(recibido * 100),
        moneda_original, importe_original: importe_original === undefined ? undefined : Math.round(importe_original * 100),
      })),
    }
    const cobrado = await operarPedido(n, 'cerrar', datos, `Venta registrada · Mesa ${n} · ${dinero(totalMesa(n))}`)
    if (cobrado && seleccion.value === n) seleccion.value = null
    return cobrado
  }
  function liberar(n: number) {
    const actual = mesa(n)
    if (actual?.estado === 'reservada' && actual.reserva) {
      return ejecutar(() => rpc('marcar_reserva_ausente_sonqo', { p_mesa: n, p_reserva: actual.reserva!.id,
        p_operacion: crypto.randomUUID() }, true), `Reserva liberada · Mesa ${n}`)
    }
    return operarPedido(n, 'liberar', {}, `Mesa ${n} liberada`)
  }
  const guardarMesa = (m: Pick<Mesa, 'numero' | 'capacidad' | 'zona' | 'activa' | 'forma'>) => ejecutar(() =>
    rpc('guardar_mesa_sonqo', { p_numero: m.numero, p_capacidad: m.capacidad, p_activa: m.activa, p_zona: m.zona, p_forma: m.forma }), 'Mesa guardada')
  const guardarProducto = (p: Omit<Producto, 'id'> & { id?: string }) => ejecutar(() =>
    rpc('guardar_producto_sonqo', { p_id: p.id ? Number(p.id) : null, p_nombre: p.nombre, p_precio: Math.round(p.precio * 100),
      p_activo: p.disponible, p_categoria: p.categoria, p_foto: p.foto || null }), 'Producto guardado')

  function conectar() {
    if (!supabase || cancelarCanal) return
    const canal = supabase.channel('sonqo-pos-' + crypto.randomUUID())
      .on('postgres_changes', { schema: 'public', table: 'mesas', event: '*' }, () => {
        void actualizar(true).catch(() => { conectado.value = false })
      }).subscribe(estado => {
        conectado.value = estado === 'SUBSCRIBED'
        if (conectado.value) void actualizar().catch(() => { conectado.value = false })
      })
    cancelarCanal = () => { void supabase?.removeChannel(canal) }
    reloj = setInterval(() => {
      ahora.value = Date.now()
      void actualizar().catch(() => {})
    }, 10000)
  }
  function desconectar() {
    revision++
    cancelarCanal?.()
    cancelarCanal = undefined
    conectado.value = false
    if (reloj) clearInterval(reloj)
  }
  async function login(email: string, password: string) {
    if (!supabase) throw new Error('Configura el Supabase de la POC.')
    const { error } = await supabase.auth.signInWithPassword({ email, password })
    if (error) throw new Error(error.code === 'invalid_credentials' ? 'Correo o contraseña incorrectos.' : error.message)
    try { await actualizar() }
    catch (error) { await supabase.auth.signOut({ scope: 'local' }); throw new Error(mensaje(error)) }
    sesion.value = { email, nombre: salon.value?.vendedor ?? 'Vendedor', rol: 'Vendedor' }
    conectar()
  }
  async function restaurar() {
    const acceso = (await supabase?.auth.getSession())?.data.session
    if (!acceso?.user.email) return
    try {
      await actualizar()
      sesion.value = { email: acceso.user.email, nombre: salon.value?.vendedor ?? 'Vendedor', rol: 'Vendedor' }
      conectar()
    } catch { await supabase?.auth.signOut({ scope: 'local' }) }
  }
  async function logout() {
    if (ocupado.value) return
    desconectar()
    sesion.value = null
    salon.value = null
    seleccion.value = null
    await supabase?.auth.signOut({ scope: 'local' })
  }

  return {
    sesion, mesas, pedidos, productos, ventas, seleccion, avisos, ahora, conectado, ocupado,
    mesasActivas, mesa, puedeEditar, totalMesa, unidadesMesa, libres, vendidoHoy, ventasMonedaActual, enCurso, porCobrar, reservasHoy, historial,
    moneda: computed(() => salon.value?.moneda ?? 'PEN'),
    abrirMesa, agregar, cambiarCantidad, anotar, pedirCuenta, volverAPedido, cobrar, liberar,
    guardarMesa, guardarProducto, login, logout, restaurar, desconectar, avisar,
  }
})
