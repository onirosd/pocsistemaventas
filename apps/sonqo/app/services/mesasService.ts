import { createClient } from '@supabase/supabase-js'

export type EstadoMesa = 'libre' | 'en_seleccion' | 'reservada' | 'ocupada' | 'por_pagar'
export interface Mesa { numero: number; capacidad: number; estado: EstadoMesa; vence: string | null }
export interface Plano { mesas: Mesa[]; ahora: string }
export interface Retencion { mesa: number; fecha: string | null; credencial: string; vence: string }
export interface Contacto { nombre: string; telefono: string; correo: string; observaciones: string }
interface Resultado { vence: string | null; reserva: string | null }

const errores: Record<string, string> = {
  CONFLICTO: 'Otra persona está seleccionando esta mesa. Elige otra o vuelve a intentarlo.',
  ANTICIPACION_RESERVA: 'Elige un turno con al menos una hora de anticipación, en horario de Madrid.',
  HORARIO_NO_DISPONIBLE: 'La mesa ya no está disponible en ese horario.',
  DATOS_INVALIDOS: 'Revisa la fecha, la capacidad y tus datos de contacto.',
  RETENCION_VENCIDA: 'Tu selección venció. Elige la mesa nuevamente.',
}

export function crearServicioSupabase(url: string, clave: string) {
  const cliente = createClient(url, clave, { auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false } })
  async function rpc<T>(nombre: string, parametros: Record<string, unknown>, reintentar = false): Promise<T> {
    for (let intento = 0; ; intento++) {
      const { data, error, status } = await cliente.rpc(nombre, parametros).abortSignal(AbortSignal.timeout(6000))
      if (!error) return data as T
      if (!reintentar || intento > 0 || (status > 0 && status < 500)) {
        throw Object.assign(new Error(errores[error.message] ?? error.message), { status })
      }
    }
  }
  return {
    listar: (fecha: string | null) => rpc<Plano>('obtener_plano_sonqo', { p_fecha: fecha }),
    turnos: (mesa: Retencion, turnos: string[]) =>
      rpc<string[]>('turnos_mesa_sonqo', { p_mesa: mesa.mesa, p_turnos: turnos, p_credencial: mesa.credencial }),
    suscribir(cambio: () => void, conexion: (activo: boolean) => void) {
      const canal = cliente.channel('sonqo-' + crypto.randomUUID())
        .on('postgres_changes', { schema: 'public', table: 'mesas', event: '*' }, cambio)
        .subscribe(estado => conexion(estado === 'SUBSCRIBED'))
      return () => { void cliente.removeChannel(canal) }
    },
    async retener(mesa: number, fecha: string | null, previa?: Retencion): Promise<Retencion> {
      const credencial = previa?.credencial ?? Array.from(crypto.getRandomValues(new Uint8Array(32)), byte => byte.toString(16).padStart(2, '0')).join('')
      const nombre = previa ? 'fijar_turno_sonqo' : fecha ? 'retener_mesa_sonqo' : 'elegir_mesa_sonqo'
      const resultado = await rpc<Resultado>(nombre, {
        p_mesa: mesa, ...(fecha && { p_fecha: fecha }), p_credencial: credencial, p_operacion: crypto.randomUUID(),
      }, true)
      if (!resultado.vence) throw new Error('No se pudo seleccionar la mesa.')
      return { mesa, fecha, credencial, vence: resultado.vence }
    },
    cancelar: (mesa: Retencion) => rpc('cancelar_retencion', {
      p_mesa: mesa.mesa, p_credencial: mesa.credencial, p_operacion: crypto.randomUUID(),
    }, true),
    cancelarAlSalir(mesa: Retencion) {
      return fetch(`${url.replace(/\/$/, '')}/rest/v1/rpc/cancelar_retencion`, {
        method: 'POST',
        keepalive: true,
        headers: { apikey: clave, 'Content-Type': 'application/json' },
        body: JSON.stringify({ p_mesa: mesa.mesa, p_credencial: mesa.credencial, p_operacion: crypto.randomUUID() }),
      })
    },
    async reservar(mesa: Retencion, personas: number, contacto: Contacto, operacion: string) {
      const resultado = await rpc<Resultado>('confirmar_reserva_sonqo', {
        p_mesa: mesa.mesa, p_fecha: mesa.fecha, p_credencial: mesa.credencial, p_personas: personas,
        p_nombre: contacto.nombre, p_telefono: contacto.telefono, p_correo: contacto.correo || null,
        p_observaciones: contacto.observaciones, p_operacion: operacion,
      }, true)
      if (!resultado.reserva) throw new Error('La reserva no se pudo confirmar.')
      return resultado.reserva
    },
  }
}
