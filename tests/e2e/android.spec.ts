import { chromium, expect, test } from '@playwright/test'

test('Ventas en Android abre la mesa 11 y el navegador recibe cada estado', async ({ browser }) => {
  const endpoint = process.env.POC_ANDROID_CDP_URL
  const email = process.env.POC_STAFF_EMAIL
  const password = process.env.POC_STAFF_PASSWORD
  test.skip(!endpoint || !email || !password, 'Requiere un Android conectado y una cuenta de prueba')
  const android = await chromium.connectOverCDP(endpoint!)
  const reservas = await browser.newPage()
  try {
    const [ventas] = android.contexts()[0].pages()
    await ventas.reload()
    await expect(ventas.getByRole('heading', { name: 'Acceso del personal' })).toBeVisible()
    await reservas.goto('http://localhost:5173')
    await expect(reservas.getByText('Plano conectado')).toBeVisible()
    await ventas.getByLabel('Correo').fill(email!)
    await ventas.getByLabel('Contraseña').fill(password!)
    await ventas.getByRole('button', { name: 'Iniciar sesión' }).click()
    await expect(ventas.getByText('Reservas del día')).toBeVisible()

    await ventas.getByRole('button', { name: /Mesa 11.*Libre/ }).click()
    await ventas.getByRole('button', { name: 'Seleccionar mesa' }).click()
    await expect(reservas.getByRole('button', { name: /Mesa 11.*En selección/ })).toBeVisible()
    await ventas.getByRole('button', { name: 'Abrir mesa' }).click()
    await expect(reservas.getByRole('button', { name: /Mesa 11.*Ocupada/ })).toBeVisible()

    for (const [cantidad, total] of [[2, '10.00'], [1, '5.00'], [0, '0.00'], [3, '15.00']] as const) {
      await ventas.getByLabel(/Agua mineral/).fill(String(cantidad))
      await ventas.getByRole('button', { name: 'Guardar' }).first().click()
      await expect(ventas.getByText('Total', { exact: false }).filter({ hasText: total })).toBeVisible()
    }

    await ventas.getByRole('button', { name: 'Pedir cuenta' }).click()
    await expect(reservas.getByRole('button', { name: /Mesa 11.*Por pagar/ })).toBeVisible()
    await ventas.getByRole('button', { name: 'Cerrar cuenta' }).click()
    await expect(ventas.getByText(/Venta registrada. Código/)).toBeVisible()
    await expect(reservas.getByRole('button', { name: /Mesa 11.*Libre/ })).toBeVisible()
  } finally {
    const [ventas] = android.contexts()[0].pages()
    if (ventas) {
      await ventas.evaluate(() => {
        Object.keys(localStorage)
          .filter(key => key.startsWith('restaurante-personal:'))
          .forEach(key => localStorage.removeItem(key))
      })
      await ventas.reload()
    }
    await Promise.all([android.close(), reservas.close()])
  }
})
