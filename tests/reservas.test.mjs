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
    create table auth.users (id uuid primary key, raw_user_meta_data jsonb);
    create function auth.uid() returns uuid language sql stable as $$
      select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
    $$;
    create publication supabase_realtime;
  `)
  for (const file of ['migrations/20261202000000_reservas.sql', 'migrations/20261202000100_ventas.sql', 'migrations/20261202000200_reservas_por_hora.sql', 'migrations/20261203000000_operacion_restaurante.sql', 'migrations/20261203000100_contacto_novofood.sql', 'migrations/20261203000200_contacto_sonqo.sql', 'migrations/20261203000300_punto_venta_sonqo.sql', 'migrations/20261203000400_fotos_productos_sonqo.sql', 'migrations/20261203000500_formas_mesas_orden_carta.sql', 'migrations/20261203000600_anticipacion_reservas_sonqo.sql', 'migrations/20261204000000_turnos_mesa_sonqo.sql', 'migrations/20261204000100_seleccion_mesa_sonqo.sql', 'migrations/20261204000200_limite_retencion_reservas.sql', 'migrations/20261204000300_visibilidad_retencion_sonqo.sql', 'migrations/20261204000400_pagos_divididos_sonqo.sql', 'seed.sql']) {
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
  assert.equal(Date.parse(seleccion.mesa.vence) - Date.parse(seleccion.ahora), 90000)
  assert.deepEqual(await retener(operacion, 0, primera), seleccion)
  await assert.rejects(retener(operacion, 1, primera), /OPERACION_REUTILIZADA/)
  await assert.rejects(retener(randomUUID(), 0, clave()), /CONFLICTO/)
  await assert.rejects(db.exec('update public.mesas set estado = \'ocupada\''), /permission denied/)
  await assert.rejects(db.exec('select * from private.reservas'), /permission denied/)
  await assert.rejects(db.exec('select public.listar_reservas_dia(current_date)'), /permission denied/)
  await assert.rejects(db.exec('select public.panel_vendedor()'), /permission denied/)
  await assert.rejects(db.exec('select public.salon_sonqo()'), /permission denied/)
  await assert.rejects(db.exec("select public.guardar_producto(null, 'Prueba', 100, true)"), /permission denied/)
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
    (await row('select public.obtener_plano_horario($1) as resultado', [fecha])).mesas.find(m => m.numero === mesa)?.estado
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

  const claveNovofood = clave()
  await horario(antes, claveNovofood)
  const confirmarNovofood = (correo, operacion = randomUUID()) => row(
    "select public.confirmar_reserva_novofood($1, 5, $2, 'Prueba NovoFood', '999888777', $3, 2, $4) as resultado",
    [operacion, claveNovofood, antes, correo],
  )
  await assert.rejects(confirmarNovofood('sin-arroba'), /DATOS_INVALIDOS/)
  const operacionNovofood = randomUUID()
  const confirmadaNovofood = await confirmarNovofood('prueba@novofood.test', operacionNovofood)
  assert.deepEqual(await confirmarNovofood('prueba@novofood.test', operacionNovofood), confirmadaNovofood)
  const claveSonqo = clave()
  const retenerSonqo = (fecha, credencial) => row(
    'select public.retener_mesa_sonqo($1, 12, $2, $3) as resultado',
    [randomUUID(), fecha, credencial],
  )
  const demasiadoPronto = new Date(Math.ceil(Date.now() / 1800000) * 1800000).toISOString()
  await assert.rejects(retenerSonqo(demasiadoPronto, clave()), /ANTICIPACION_RESERVA/)
  const turnoSonqo = new Date(Math.ceil(Date.parse(manana) / 1800000) * 1800000).toISOString()
  await retenerSonqo(turnoSonqo, claveSonqo)
  const operacionSonqo = randomUUID()
  const confirmarSonqo = () => row(
    "select public.confirmar_reserva_sonqo($1, 12, $2, 'Prueba Sonqo', '919 48 68 15', $3, 2, null, 'Una trona') as resultado",
    [operacionSonqo, claveSonqo, turnoSonqo],
  )
  const confirmadaSonqo = await confirmarSonqo()
  assert.deepEqual(await confirmarSonqo(), confirmadaSonqo)
  const turnos = await row('select public.turnos_mesa_sonqo(12, $1) as resultado',
    [[turnoSonqo, new Date(Date.parse(turnoSonqo) + 3600000).toISOString()]])
  assert.equal(turnos.length, 1)
  assert.equal(Date.parse(turnos[0]), Date.parse(turnoSonqo) + 3600000)
  const planoSonqo = await row('select public.obtener_plano_sonqo($1) as resultado', [turnoSonqo])
  assert.equal(planoSonqo.mesas.find(m => m.numero === 12).estado, 'reservada')

  const personal = randomUUID()
  await db.exec('reset role')
  const estadoMadrid = async (inicio, estado) => (await db.query(
    `select h.estado from public.mesas m
      cross join lateral private.situacion_mesa_reserva(
        jsonb_populate_record(m, jsonb_build_object('estado', $2::text)),
        $1, '2026-12-03T15:49:00Z'::timestamptz, null, true
      ) h where m.numero = 5`,
    [inicio, estado],
  )).rows[0].estado
  assert.equal(await estadoMadrid('2026-12-03T17:00:00Z', 'ocupada'), 'ocupada')
  assert.equal(await estadoMadrid('2026-12-03T17:00:00Z', 'por_pagar'), 'por_pagar')
  assert.equal(await estadoMadrid('2026-12-03T17:30:00Z', 'por_pagar'), 'libre')
  assert.equal((await db.query('select correo from private.reservas where id = $1', [confirmadaNovofood.reserva])).rows[0].correo,
    'prueba@novofood.test')
  assert.deepEqual((await db.query('select correo, observaciones from private.reservas where id = $1', [confirmadaSonqo.reserva])).rows[0],
    { correo: null, observaciones: 'Una trona' })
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

  const cerca = new Date(Date.now() + 20 * 60000).toISOString()
  const llave6 = clave()
  await horario(cerca, llave6, 6)
  const proxima = await row(
    "select public.confirmar_reserva($1, 6, $2, 'Prueba', '999888777', $3, 2) as resultado",
    [randomUUID(), llave6, cerca],
  )
  const panel = () => row('select public.panel_vendedor() as resultado')
  assert.equal((await panel()).proximas['6'].id, proxima.reserva)
  const abrir = (mesa, op = randomUUID(), forzar = null) =>
    row('select public.abrir_pedido($1, $2, null, $3) as resultado', [op, mesa, forzar])
  await assert.rejects(abrir(6), /RESERVA_PROXIMA/)
  await assert.rejects(abrir(6, randomUUID(), randomUUID()), /RESERVA_CAMBIO/)
  const opForzada = randomUUID()
  const forzada = await abrir(6, opForzada, proxima.reserva)
  assert.deepEqual(await abrir(6, opForzada, proxima.reserva), forzada)
  const nuevaMesa11 = await abrir(11)
  assert.notEqual(nuevaMesa11.id, pedido.id)
  const resumen = await panel()
  assert.equal(resumen.pedidos.length, 3)
  assert.equal(resumen.total_hoy, 1000)
  assert.equal(resumen.historial.filter(m => m.tipo === 'apertura_forzada').length, 1)
  assert.equal(resumen.proximas['6'], undefined)
  assert.equal(await estado(6, enDiezMinutos), 'ocupada')

  await db.query("select public.guardar_producto(null, 'Postre de prueba', 1250, true)")
  const postre = (await panel()).productos.find(p => p.nombre === 'Postre de prueba')
  assert.equal(postre.precio, 1250)
  await db.query('select public.guardar_producto($1, $2, $3, false)', [postre.id, postre.nombre, 1400])
  await assert.rejects(db.query('select public.guardar_mesa(11, 6, false)'), /MESA_EN_USO/)
  await db.query('select public.guardar_mesa(15, 8, true)')
  assert.equal(await estado(15, null), 'libre')
  await db.query('select public.guardar_mesa(15, 4, false)')
  assert.equal(await estado(15, null), undefined)
  await assert.rejects(horario(manana, clave(), 15), /HORARIO_NO_DISPONIBLE/)

  const otroVendedor = randomUUID()
  await db.exec('reset role')
  await db.query('insert into auth.users(id) values ($1)', [otroVendedor])
  await db.query('insert into private.personal(id, nombre) values ($1, $2)', [otroVendedor, 'Otro vendedor'])
  await db.query("select set_config('request.jwt.claim.sub', $1, false)", [otroVendedor])
  await db.exec('set role authenticated')
  assert.equal((await panel()).total_hoy, 0)
  assert.deepEqual((await panel()).pedidos, [])
  assert.equal(await row('select public.consultar_pedido($1) as resultado', [nuevaMesa11.id]), null)
  await assert.rejects(row('select public.pedir_cuenta($1, $2, 0) as resultado',
    [randomUUID(), nuevaMesa11.id]), /PEDIDO_OTRO_VENDEDOR/)

  const operar = (comando, datos, operacion = randomUUID()) =>
    row('select public.operar_pos_sonqo($1, $2, $3) as resultado', [comando, operacion, datos])
  const sonqo = await operar('abrir', { mesa: 12, comensales: 3 })
  assert.equal(sonqo.comensales, 3)
  await operar('ajustar', { pedido: sonqo.id, version: 0, producto: 1, cantidad: 2 })
  const anotado = await operar('anotar', { pedido: sonqo.id, version: 1, producto: 1, nota: 'Sin hielo' })
  assert.equal(anotado.lineas[0].nota, 'Sin hielo')
  await operar('pedir', { pedido: sonqo.id, version: 2 })
  await operar('volver', { pedido: sonqo.id, version: 3 })
  await operar('pedir', { pedido: sonqo.id, version: 4 })
  const opCobro = randomUUID()
  const cobrado = await operar('cerrar', { pedido: sonqo.id, version: 5, metodo: 'bizum' }, opCobro)
  assert.deepEqual(await operar('cerrar', { pedido: sonqo.id, version: 5, metodo: 'bizum' }, opCobro), cobrado)
  const salonSonqo = await row('select public.salon_sonqo() as resultado')
  assert.equal(salonSonqo.ventas.find(v => v.id === cobrado.venta).metodo, 'bizum')
  assert.equal(salonSonqo.mesas.find(m => m.numero === 12).estado, 'libre')
  assert.equal(salonSonqo.moneda, 'PEN')
  const foto = 'https://example.com/producto.png'
  await db.query('select public.guardar_producto_sonqo(null, $1, 1500, true, $2, $3)', ['Producto con foto', 'brasa', foto])
  const conFoto = await row('select public.salon_sonqo() as resultado')
  assert.equal(conFoto.productos.find(p => p.nombre === 'Producto con foto').foto, foto)

  const llaveMovil = clave()
  const elegirMovil = (secret) => row('select public.elegir_mesa_sonqo($1, 12, $2) as resultado', [randomUUID(), secret])
  const apartada = await elegirMovil(llaveMovil)
  await assert.rejects(elegirMovil(clave()), /CONFLICTO/)
  await assert.rejects(operar('abrir', { mesa: 12, comensales: 2 }), /CONFLICTO/)
  const turnoMovil = new Date(Date.parse(turnoSonqo) + 2 * 3600000).toISOString()
  const disponibles = await row('select public.turnos_mesa_sonqo(12, $1, $2) as resultado', [[turnoMovil], llaveMovil])
  assert.equal(Date.parse(disponibles[0]), Date.parse(turnoMovil))
  const fijada = await row('select public.fijar_turno_sonqo($1, 12, $2, $3) as resultado', [randomUUID(), turnoMovil, llaveMovil])
  assert.equal(fijada.vence, apartada.vence)
  const paraVisitantes = await row('select public.obtener_plano_sonqo(null) as resultado')
  assert.equal(paraVisitantes.mesas.find(m => m.numero === 12).vence, apartada.vence)
  const protegido = await row('select public.salon_sonqo() as resultado')
  assert.equal(protegido.mesas.find(m => m.numero === 12).vence, apartada.vence)
  await assert.rejects(operar('abrir', { mesa: 12, comensales: 2 }), /CONFLICTO/)
  await row('select public.cancelar_retencion($1, 12, $2) as resultado', [randomUUID(), llaveMovil])
  const reabierta = await operar('abrir', { mesa: 12, comensales: 2 })
  await operar('ajustar', { pedido: reabierta.id, version: 0, producto: 1, cantidad: 2 })
  const cuenta = await operar('pedir', { pedido: reabierta.id, version: 1 })
  const pago = { metodo: 'tarjeta', importe: 200, moneda_original: 'USD', importe_original: 220 }
  const cierreDividido = { pedido: reabierta.id, version: cuenta.version }
  await assert.rejects(operar('cerrar', { ...cierreDividido, pagos: [pago] }), /PAGOS_NO_COINCIDEN/)
  await assert.rejects(operar('cerrar', { ...cierreDividido, pagos: [{ ...pago, importe: -200 }] }), /PAGOS_INVALIDOS/)
  assert.equal((await row('select public.salon_sonqo() as resultado')).mesas.find(m => m.numero === 12).estado, 'por_pagar')
  const pagos = [pago, { metodo: 'efectivo', importe: cuenta.total - 200 }]
  const operacionDividida = randomUUID()
  const dividida = await operar('cerrar', { ...cierreDividido, pagos }, operacionDividida)
  assert.deepEqual(await operar('cerrar', { ...cierreDividido, pagos }, operacionDividida), dividida)
  const salonConPagos = await row('select public.salon_sonqo() as resultado')
  const ventaDividida = salonConPagos.ventas.find(v => v.id === dividida.venta)
  assert.deepEqual(ventaDividida.pagos, pagos)
  assert.equal(ventaDividida.detalle[0].cantidad, 2)
  assert.equal(ventaDividida.total, cuenta.total)
  assert.equal(salonConPagos.mesas.find(m => m.numero === 12).estado, 'libre')
})
