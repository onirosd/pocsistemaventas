import { defineStore } from 'pinia'
import { crearServicioSupabase, type Contacto, type Mesa, type Retencion } from '~/services/mesasService'

export const useMesasStore = defineStore('mesas', () => {
  const config = useRuntimeConfig().public
  const mesas = ref<Mesa[]>([])
  const conectado = ref(false)
  const cargando = ref(false)
  const errorPlano = ref('')
  const aviso = ref<string | null>(null)
  const fecha = ref<string | null>(null)
  const desfase = ref(0)
  let servicio: ReturnType<typeof crearServicioSupabase> | null = null
  let cancelarConexion: (() => void) | null = null
  let timer: ReturnType<typeof setInterval> | null = null
  let timerAviso: ReturnType<typeof setTimeout> | null = null
  let revision = 0
  let enVivo = false

  const libres = computed(() => mesas.value.filter(m => m.estado === 'libre').length)

  function obtenerServicio() {
    if (!config.supabaseUrl || !config.supabaseAnonKey) throw new Error('Falta la configuración de Supabase.')
    return servicio ??= crearServicioSupabase(config.supabaseUrl, config.supabaseAnonKey)
  }

  async function actualizar(anunciar = false) {
    const consulta = ++revision
    const inicio = Date.now()
    try {
      const plano = await obtenerServicio().listar(fecha.value)
      if (consulta !== revision) return
      desfase.value = Date.parse(plano.ahora) - (inicio + Date.now()) / 2
      const resultado = plano.mesas.map(mesa => ({
        ...mesa,
        estado: mesa.estado === 'libre' && mesa.vence && Date.parse(mesa.vence) > Date.parse(plano.ahora)
          ? 'en_seleccion' as const : mesa.estado,
      }))
      if (anunciar) {
        const cambio = resultado.find(m => mesas.value.some(a => a.numero === m.numero && a.estado !== m.estado)
          && (m.estado === 'ocupada' || m.estado === 'reservada'))
        if (cambio) {
          aviso.value = `Mesa ${cambio.numero} ${cambio.estado === 'ocupada' ? 'acaba de ocuparse' : 'fue reservada'}`
          if (timerAviso) clearTimeout(timerAviso)
          timerAviso = setTimeout(() => { aviso.value = null }, 3500)
        }
      }
      mesas.value = resultado
      errorPlano.value = ''
      conectado.value = enVivo
    } catch (error) {
      if (consulta !== revision) return
      conectado.value = false
      errorPlano.value = (error as Error).message
    } finally {
      if (consulta === revision) cargando.value = false
    }
  }

  function usarHorario(inicio: string | null) {
    if (fecha.value === inicio) return
    fecha.value = inicio
    mesas.value = []
    aviso.value = null
    cargando.value = true
    void actualizar()
  }

  function conectar() {
    if (cancelarConexion) return
    try {
      cancelarConexion = obtenerServicio().suscribir(() => void actualizar(true), activo => {
        enVivo = activo
        if (activo) void actualizar()
        else conectado.value = false
      })
      timer = setInterval(() => { if (enVivo) void actualizar() }, 10000)
    } catch (error) { errorPlano.value = (error as Error).message }
  }

  function desconectar() {
    revision++
    enVivo = false
    conectado.value = false
    cancelarConexion?.()
    cancelarConexion = null
    if (timer) clearInterval(timer)
    if (timerAviso) clearTimeout(timerAviso)
  }

  return {
    mesas, conectado, cargando, errorPlano, aviso, libres, desfase, fechaConsultada: fecha, conectar, desconectar, usarHorario,
    actualizar,
    turnos: (mesa: Retencion, turnos: string[]) => obtenerServicio().turnos(mesa, turnos),
    retener: (mesa: number, inicio: string | null, previa?: Retencion) => obtenerServicio().retener(mesa, inicio, previa),
    cancelar: (mesa: Retencion) => obtenerServicio().cancelar(mesa),
    cancelarAlSalir: (mesa: Retencion) => obtenerServicio().cancelarAlSalir(mesa),
    reservar: (mesa: Retencion, personas: number, contacto: Contacto, operacion: string) =>
      obtenerServicio().reservar(mesa, personas, contacto, operacion),
  }
})
