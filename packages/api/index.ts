import { createClient } from '@supabase/supabase-js'
export type { RealtimeChannel } from '@supabase/supabase-js'

export interface Mesa {
  numero: number
  capacidad: number
  x: number
  y: number
  estado: 'libre' | 'reservada' | 'ocupada' | 'por_pagar'
  version: number
  vence: string | null
}

export interface Plano { mesas: Mesa[]; ahora: string }
export interface Resultado { mesa: Mesa; ahora: string; reserva: string | null; vence: string | null }

const url = import.meta.env.VITE_SUPABASE_URL
const key = import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY
export const supabase = url && key ? createClient(url, key, {
  auth: { storageKey: `restaurante-personal:${new URL(url).host}`, detectSessionInUrl: false },
}) : null

export async function rpc<T>(nombre: string, parametros?: Record<string, unknown>, retry = false): Promise<T> {
  if (!supabase) throw new Error('Configura la URL y la clave publicable de Supabase.')
  if (!navigator.onLine) throw new Error('Sin conexión. Vuelve a intentarlo al conectarte.')
  for (let intento = 0; ; intento++) {
    const { data, error, status } = await supabase.rpc(nombre, parametros)
      .abortSignal(AbortSignal.timeout(6000))
    if (!error) return data as T
    if (!retry || intento > 0 || (status > 0 && status < 500)) {
      throw Object.assign(new Error(error.message), { status })
    }
  }
}

export function credencial() {
  return Array.from(crypto.getRandomValues(new Uint8Array(32)), (byte) => byte.toString(16).padStart(2, '0')).join('')
}
