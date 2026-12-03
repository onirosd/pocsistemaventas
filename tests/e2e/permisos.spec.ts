import { createRequire } from 'node:module'
import { resolve } from 'node:path'
import { expect, test } from '@playwright/test'

const requireApi = createRequire(resolve('packages/api/package.json'))
const { createClient } = requireApi('@supabase/supabase-js') as typeof import('@supabase/supabase-js')

test('el visitante recibe el plano y no puede consultar reservas privadas por API ni Realtime', async () => {
  process.loadEnvFile()
  const url = process.env.VITE_SUPABASE_URL!
  const clave = process.env.VITE_SUPABASE_PUBLISHABLE_KEY!
  const visitante = createClient(url, clave, { auth: { persistSession: false } })
  expect((await visitante.from('mesas').select('numero').eq('numero', 5).single()).data).toEqual({ numero: 5 })
  expect((await visitante.schema('private').from('reservas').select('telefono')).error).toBeTruthy()
  expect((await visitante.rpc('listar_reservas_dia', { p_dia: '2026-12-02' })).error).toBeTruthy()

  const canal = visitante.channel('comprobacion-reservas-privadas')
  try {
    const rechazo = await new Promise<string>((resolve, reject) => {
      canal.on('postgres_changes', { event: '*', schema: 'private', table: 'reservas' }, () => {
        reject(new Error('Se recibió un evento de reservas en una sesión pública'))
      }).on('system', {}, (evento) => {
        if (evento.extension === 'postgres_changes' && evento.status === 'error') resolve(evento.message)
      }).subscribe((estado, error) => {
        if (estado === 'CHANNEL_ERROR') resolve(error?.message ?? estado)
        if (estado === 'TIMED_OUT') reject(new Error('Realtime no respondió'))
      })
    })
    expect(rechazo).toBeTruthy()
  } finally {
    await visitante.removeChannel(canal)
  }
})
