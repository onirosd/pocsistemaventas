import assert from 'node:assert/strict'
import { test } from 'node:test'
import { avisoReserva } from '../apps/sonqo-pos/src/lib/avisoReserva.ts'

test('avisa una hora antes y bloquea solo desde los últimos 30 minutos', () => {
  const reserva = '2026-12-03T19:00:00+01:00'
  assert.deepEqual(avisoReserva(reserva, Date.parse('2026-12-03T17:57:00+01:00')), { visible: false, bloquea: false })
  assert.deepEqual(avisoReserva(reserva, Date.parse('2026-12-03T18:00:00+01:00')), { visible: true, bloquea: false })
  assert.deepEqual(avisoReserva(reserva, Date.parse('2026-12-03T18:30:00+01:00')), { visible: true, bloquea: true })
  assert.deepEqual(avisoReserva(reserva, Date.parse('2026-12-03T20:00:00+01:00')), { visible: false, bloquea: false })
})
