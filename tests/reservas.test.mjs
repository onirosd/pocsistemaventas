import { randomBytes, randomUUID } from 'node:crypto'
import { readFile } from 'node:fs/promises'
import assert from 'node:assert/strict'
import { test } from 'node:test'
import { PGlite } from '@electric-sql/pglite'
import { pgcrypto } from '@electric-sql/pglite/contrib/pgcrypto'

test('reservas, ventas, idempotencia, expiración y permisos en PostgreSQL', async (t) => {
  const db = new PGlite({ extensions: { pgcrypto } })
  t.after(() => db.close())
  await db.exec(`
    create role anon;
    create role authenticated;
    create schema extensions;
    create schema auth;
    create table auth.users (id uuid primary key);
    create function auth.uid() returns uuid language sql stable as $$
      select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
    $$;
    create publication supabase_realtime;
  `)
  for (const file of ['migrations/20261202000000_reservas.sql', 'migrations/20261202000100_ventas.sql', 'migrations/20261202000200_reservas_por_hora.sql', 'seed.sql']) {
    await db.exec(await readFile(new URL('../supabase/' + file, import.meta.url), 'utf8'))
  }
  const clave = () => randomBytes(32).toString('hex')
  const row = async (sql, params = []) => (await db.query(sql, params)).rows[0].resultado
  const retener = (operacion, version, credencial, mesa = 5) =>
    row('select public.retener_mesa($1, $2, $3, $4) as resultado', [operacion, mesa, version, credencial])
  const cancelar = (credencial) =>
    row('select public.cancelar_retencion($1, 5, $2) as resultado', [randomUUID(), credencial])

  await db.exec('set role anon')
  const primera = clave()
  const operacion = randomUUID()
  const seleccion = await retener(operacion, 0, primera)
  assert.equal(seleccion.mesa.version, 1)
  assert.equal(Date.parse(seleccion.mesa.vence) - Date.parse(seleccion.ahora), 120000)
  assert.deepEqual(await retener(operacion, 0, primera), seleccion)
  await assert.rejects(retener(operacion, 1, primera), /OPERACION_REUTILIZADA/)
  await assert.rejects(retener(randomUUID(), 0, clave()), /CONFLICTO/)
  await assert.rejects(db.exec('update public.mesas set estado = \'ocupada\''), /permission denied/)
  await assert.rejects(db.exec('select * from private.reservas'), /permission denied/)
  await assert.rejects(db.exec('select public.listar_reservas_dia(current_date)'), /permission denied/)
  assert.equal((await cancelar(primera)).mesa.vence, null)

  const antigua = clave()
  await retener(randomUUID(), 2, antigua)
  await db.exec(`
    reset role;
    update private.retenciones set vence = clock_timestamp() - interval '1 second' where mesa = 5;
    update public.mesas set vence = clock_timestamp() - interval '1 second' where numero = 5;
    set role anon;
  `)
  const nueva = clave()
  await retener(randomUUID(), 3, nueva)
  await assert.rejects(cancelar(antigua), /RETENCION_VENCIDA/)
  const manana = new Date(Date.now() + 86400000).toISOString()
  const antes = new Date(Date.parse(manana) - 3600000).toISOString()
  const despues = new Date(Date.parse(manana) + 3600000).toISOString()
  const mitad = new Date(Date.parse(manana) + 1800000).toISOString()
  const confirmar = (id, credencial, personas, fecha = manana) => row(
    "select public.confirmar_reserva($1, 5, $2, 'Cliente', '999888777', $4, $3) as resultado",
    [id, credencial, personas, fecha],
  )
  const horario = (fecha, credencial = clave(), mesa = 5) =>
    row('select public.retener_mesa_horario($1, $2, $3, $4) as resultado', [randomUUID(), mesa, fecha, credencial])
  const estado = async (mesa, fecha) =>
    (await row('select public.obtener_plano_horario($1) as resultado', [fecha])).mesas.find(m => m.numero === mesa).estado
  await assert.rejects(confirmar(randomUUID(), antigua, 2), /RETENCION_VENCIDA/)
  await assert.rejects(confirmar(randomUUID(), nueva, 5), /DATOS_INVALIDOS/)
  const reserva = await confirmar(randomUUID(), nueva, 2)
  assert.match(reserva.reserva, /^[a-f0-9-]{36}$/)
  assert.equal(reserva.mesa.estado, 'libre')
  assert.equal(await estado(5, null), 'libre')
  assert.equal(await estado(5, manana), 'reservada')
  assert.equal(await estado(5, mitad), 'reservada')
  assert.equal(await estado(5, antes), 'libre')
  assert.equal(await estado(5, despues), 'libre')
  await assert.rejects(horario(mitad), /HORARIO_NO_DISPONIBLE/)
  const otroHorario = clave()
  const horarioAnterior = clave()
  await horario(despues, otroHorario)
  await horario(antes, horarioAnterior)
  await assert.rejects(confirmar(randomUUID(), otroHorario, 2, antes), /DATOS_INVALIDOS/)
  await confirmar(randomUUID(), otroHorario, 2, despues)
  await cancelar(horarioAnterior)

  const personal = randomUUID()
  await db.exec('reset role')
  await db.query('insert into auth.users values ($1)', [personal])
  await db.query('insert into private.personal values ($1)', [personal])
  await db.exec(`
    insert into private.reservas (mesa, nombre, telefono, fecha, personas, estado) values
      (5, 'Antes de medianoche', '999888777', '2026-01-02 04:59:59+00', 1, 'atendida'),
      (5, 'Desde medianoche', '999888777', '2026-01-02 05:00:00+00', 1, 'atendida'),
      (5, 'Día siguiente', '999888777', '2026-01-03 05:00:00+00', 1, 'atendida');
  `)
  await db.query("select set_config('request.jwt.claim.sub', $1, false)", [personal])
  await db.exec('set role authenticated')
  assert.deepEqual((await db.query("select nombre from public.listar_reservas_dia('2026-01-02')")).rows,
    [{ nombre: 'Desde medianoche' }])
  const versionMesa5 = (await db.query('select version from public.mesas where numero = 5')).rows[0].version
  await assert.rejects(row('select public.abrir_mesa($1, 5, $2, null, $3) as resultado',
    [randomUUID(), versionMesa5, reserva.reserva]), /HORARIO_NO_DISPONIBLE/)
  const personalClave = clave()
  await row('select public.retener_mesa($1, 11, 0, $2) as resultado', [randomUUID(), personalClave])
  const pedido = await row('select public.abrir_mesa($1, 11, 1, $2) as resultado', [randomUUID(), personalClave])
  assert.equal(pedido.estado, 'abierto')
  const enDiezMinutos = new Date(Date.now() + 600000).toISOString()
  assert.equal(await estado(11, enDiezMinutos), 'ocupada')
  assert.equal(await estado(11, manana), 'libre')
  await assert.rejects(horario(enDiezMinutos, clave(), 11), /HORARIO_NO_DISPONIBLE/)
  await assert.rejects(retener(randomUUID(), 2, clave(), 11), /CONFLICTO/)
  const ajustar = (version, cantidad) => row(
    'select public.ajustar_linea($1, $2, $3, 1, $4) as resultado', [randomUUID(), pedido.id, version, cantidad],
  )
  assert.equal((await ajustar(0, 3)).total, 1500)
  assert.equal((await ajustar(1, 0)).total, 0)
  assert.equal((await ajustar(2, 2)).total, 1000)
  const porPagar = await row('select public.pedir_cuenta($1, $2, 3) as resultado', [randomUUID(), pedido.id])
  assert.equal(porPagar.total, 1000)
  assert.equal(porPagar.estado, 'por_pagar')
  assert.equal(await estado(11, enDiezMinutos), 'por_pagar')
  await assert.rejects(retener(randomUUID(), 3, clave(), 11), /CONFLICTO/)
  await assert.rejects(ajustar(4, 1), /CONFLICTO/)
  const cierre = randomUUID()
  const cerrar = () => row('select public.cerrar_cuenta($1, $2, 4) as resultado', [cierre, pedido.id])
  const venta = await cerrar()
  assert.equal(venta.total, 1000)
  assert.match(venta.venta, /^[a-f0-9-]{36}$/)
  assert.deepEqual(await cerrar(), venta)
  assert.equal((await db.query('select estado from public.mesas where numero = 11')).rows[0].estado, 'libre')
  assert.equal(await estado(11, enDiezMinutos), 'libre')

  await db.exec('reset role')
  await db.query("update private.reservas set fecha = clock_timestamp() - interval '5 minutes' where id = $1", [reserva.reserva])
  await db.exec('set role authenticated')
  assert.equal(await estado(5, null), 'reservada')
  assert.equal(await row('select public.reserva_vigente(5) as resultado'), reserva.reserva)
  const atendida = await row('select public.abrir_mesa($1, 5, $2, null, $3) as resultado',
    [randomUUID(), versionMesa5, reserva.reserva])
  assert.equal(atendida.reserva, reserva.reserva)
  assert.equal(await estado(5, null), 'ocupada')
})
