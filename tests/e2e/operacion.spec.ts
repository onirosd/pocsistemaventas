import { expect, test } from '@playwright/test'

test('el vendedor edita los maestros y confirma una apertura forzada con historial', async ({ browser }) => {
  const correo = process.env.POC_STAFF_EMAIL
  const clave = process.env.POC_STAFF_PASSWORD
  test.skip(!correo || !clave, 'Requiere una cuenta de vendedor de demo')
  const [ventas, reservas] = await Promise.all([browser.newPage(), browser.newPage()])
  const numero = 100 + Date.now() % 1000000
  const producto = 'Entrada de prueba ' + numero
  const mesa = new RegExp(`^Mesa ${numero}\\b`)
  try {
    await ventas.goto('http://localhost:5174')
    await ventas.getByLabel('Correo').fill(correo!)
    await ventas.getByLabel('Contraseña').fill(clave!)
    await ventas.getByRole('button', { name: 'Iniciar sesión' }).click()
    await ventas.getByRole('button', { name: 'Productos', exact: true }).click()
    await ventas.getByLabel('Nombre del producto').fill(producto)
    await ventas.getByLabel('Precio en soles').fill('12.50')
    await ventas.getByRole('button', { name: 'Guardar producto' }).click()
    await expect(ventas.getByRole('button', { name: 'Editar ' + producto })).toBeVisible()

    await ventas.getByRole('button', { name: 'Mesas', exact: true }).click()
    await ventas.getByLabel('Número de mesa').fill(String(numero))
    await ventas.getByLabel('Asientos').fill('4')
    await ventas.getByRole('button', { name: 'Guardar mesa' }).click()
    await expect(ventas.getByRole('button', { name: 'Editar mesa ' + numero })).toBeVisible()

    await reservas.goto('http://localhost:5173')
    await expect(reservas.getByText('Plano conectado')).toBeVisible()
    const hora = new Intl.DateTimeFormat('sv-SE', {
      timeZone: 'America/Lima', dateStyle: 'short', timeStyle: 'short',
    }).format(new Date(Date.now() + 20 * 60000)).replace(' ', 'T')
    await reservas.getByLabel('Fecha y hora en Lima').fill(hora)
    await reservas.getByRole('button', { name: mesa }).click()
    await reservas.getByRole('button', { name: 'Seleccionar mesa' }).click()
    await reservas.getByLabel('Nombre').fill('Reserva de prueba')
    await reservas.getByLabel('Teléfono').fill('999888777')
    await reservas.getByRole('button', { name: 'Confirmar reserva' }).click()
    await expect(reservas.getByText(/Reserva confirmada. Código/)).toBeVisible()

    await ventas.getByRole('button', { name: 'Pedidos', exact: true }).click()
    await expect(ventas.getByRole('button', { name: new RegExp(`Mesa ${numero}.*Reserva`) })).toBeVisible()
    await ventas.getByRole('region', { name: 'Plano del restaurante' }).getByRole('button', { name: mesa }).click()
    await ventas.getByRole('button', { name: 'Revisar apertura forzada' }).click()
    const dialogo = ventas.getByRole('dialog')
    await expect(dialogo).toBeVisible()
    await dialogo.getByRole('button', { name: 'Volver' }).click()
    await expect(dialogo).toBeHidden()
    await ventas.getByRole('button', { name: 'Revisar apertura forzada' }).click()
    await dialogo.getByRole('button', { name: 'Cancelar reserva y abrir' }).click()
    await expect(ventas.getByRole('heading', { name: 'Pedido', exact: true })).toBeVisible()
    await ventas.getByRole('button', { name: 'Pedir cuenta' }).click()
    await ventas.getByRole('button', { name: 'Cerrar cuenta' }).click()
    await expect(ventas.getByText(/Venta registrada. Código/)).toBeVisible()

    await ventas.getByRole('button', { name: 'Resumen', exact: true }).click()
    await expect(ventas.getByText('Reserva cancelada por apertura forzada', { exact: true }).first()).toBeVisible()
    await ventas.getByRole('button', { name: 'Mesas', exact: true }).click()
    await ventas.getByRole('button', { name: 'Editar mesa ' + numero }).click()
    await ventas.getByLabel('Mesa activa').uncheck()
    await ventas.getByRole('button', { name: 'Guardar mesa' }).click()
    await expect(reservas.getByRole('button', { name: mesa })).toHaveCount(0)
    await ventas.getByRole('button', { name: 'Productos', exact: true }).click()
    await ventas.getByRole('button', { name: 'Editar ' + producto }).click()
    await ventas.getByLabel('Disponible en la carta').uncheck()
    await ventas.getByRole('button', { name: 'Guardar producto' }).click()
    await expect(ventas.getByRole('listitem').filter({ hasText: producto })).toContainText('Inactivo')
  } finally { await Promise.all([ventas.close(), reservas.close()]) }
})
