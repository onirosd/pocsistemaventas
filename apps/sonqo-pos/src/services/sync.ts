import { createClient } from '@supabase/supabase-js'

const url = import.meta.env.VITE_SUPABASE_URL
const clave = import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY
export const supabase = url && clave ? createClient(url, clave, {
  auth: { storageKey: `sonqo-pos:${new URL(url).host}`, detectSessionInUrl: false },
}) : null

export async function rpc<T>(nombre: string, parametros?: Record<string, unknown>, reintentar = false): Promise<T> {
  if (!supabase) throw new Error('Configura el Supabase de la POC.')
  for (let intento = 0; ; intento++) {
    const { data, error, status } = await supabase.rpc(nombre, parametros).abortSignal(AbortSignal.timeout(6000))
    if (!error) return data as T
    if (!reintentar || intento > 0 || (status > 0 && status < 500)) throw new Error(error.message)
  }
}
