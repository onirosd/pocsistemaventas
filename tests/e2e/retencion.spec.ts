import { expect, test } from '@playwright/test'

test('dos sesiones compiten por la misma mesa y el mismo horario', async ({ browser }) => {
  test.setTimeout(60000)
  const [a, b, observador] = await Promise.all([browser.newPage(), browser.newPage(), browser.newPage()])
  try {
    await Promise.all([a, b, observador].map(page => page.goto('http://localhost:5173', { waitUntil: 'domcontentloaded' })))
    await Promise.all([a, b, observador].map(page => expect(page.getByText('Plano conectado')).toBeVisible()))
    const horario = await a.getByLabel('Fecha y hora en Lima').inputValue()
    await Promise.all([b, observador].map(async page => {
      const campo = page.getByLabel('Fecha y hora en Lima')
      if (await campo.inputValue() !== horario) await campo.fill(horario)
    }))
    for (const page of [a, b]) await page.getByRole('button', { name: /Mesa 5/ }).click()

    // Mantiene ambas vistas en la misma versión hasta enviar los dos RPC.
    const solicitudes: Array<() => void> = []
    for (const page of [a, b]) {
      await page.route('**/rpc/retener_mesa_horario', async route => {
        await new Promise<void>(resolve => {
          solicitudes.push(resolve)
          if (solicitudes.length === 2) solicitudes.forEach(enviar => enviar())
        })
        await route.continue()
      })
    }

    const botones = [a, b].map(page => page.getByRole('button', { name: 'Seleccionar mesa' }))
    await Promise.all(botones.map(boton => boton.click()))
    await expect.poll(async () => (await Promise.all([a, b].map(
      page => page.getByText(/Tiempo restante/).isVisible(),
    ))).filter(Boolean).length).toBe(1)
    await expect(observador.getByRole('button', { name: /Mesa 5.*En selección/ })).toBeVisible()

    const ganadora = await a.getByText(/Tiempo restante/).isVisible() ? a : b
    const perdedora = ganadora === a ? b : a
    await expect(perdedora.getByRole('alert')).toContainText('La mesa ya no está disponible en ese horario')
    await ganadora.getByRole('button', { name: 'Cancelar selección' }).click()
    await expect(observador.getByRole('button', { name: /Mesa 5.*Libre/ })).toBeVisible()
  } finally {
    await Promise.all([a.close(), b.close(), observador.close()])
  }
})

test('una reserva de mañana deja la mesa libre hoy y la ocupación de hoy no se ofrece', async ({ browser }) => {
  const email = process.env.POC_STAFF_EMAIL
  const password = process.env.POC_STAFF_PASSWORD
  test.skip(!email || !password, 'Requiere una cuenta de personal de demo')
  const [reservas, ventas] = await Promise.all([browser.newPage(), browser.newPage()])
  try {
    await ventas.goto('http://localhost:5174')
    await expect(ventas.getByRole('heading', { name: 'Acceso del personal' })).toBeVisible()
    await expect(ventas.getByRole('region', { name: 'Plano del restaurante' })).toHaveCount(0)
    await ventas.getByLabel('Correo').fill(email!)
    await ventas.getByLabel('Contraseña').fill(password!)
    await ventas.getByRole('button', { name: 'Iniciar sesión' }).click()
    await expect(ventas.getByText('Reservas del día')).toBeVisible()
    await reservas.goto('http://localhost:5173')
    await expect(reservas.getByText('Plano conectado')).toBeVisible()
    const fecha = reservas.getByLabel('Fecha y hora en Lima')
    const hoy = await fecha.inputValue()
    const manana = new Intl.DateTimeFormat('sv-SE', { timeZone: 'America/Lima', dateStyle: 'short' })
      .format(new Date(Date.now() + 86400000))
    const mesaLibre = reservas.getByRole('button', { name: /Mesa 11.*Libre/ })
    const elegirHora = async (hora: number) => {
      const inicio = String(hora).padStart(2, '0')
      await fecha.fill(`${manana}T${inicio}:00`)
      await expect(reservas.getByText(new RegExp(`Reserva de una hora · ${inicio}:00`))).toBeVisible()
    }
    let hora = 20
    for (; hora >= 0; hora -= 2) {
      await elegirHora(hora + 1)
      if (!(await mesaLibre.isVisible())) continue
      await elegirHora(hora)
      if (await mesaLibre.isVisible()) break
    }
    expect(hora).toBeGreaterThanOrEqual(0)
    await mesaLibre.click()
    await reservas.getByRole('button', { name: 'Seleccionar mesa' }).click()
    await reservas.getByLabel('Nombre').fill('Cliente de prueba')
    await reservas.getByLabel('Teléfono').fill('999888777')
    await reservas.getByRole('button', { name: 'Confirmar reserva' }).click()
    await expect(reservas.getByText(/Reserva confirmada. Código/)).toBeVisible()
    await expect(reservas.getByRole('button', { name: /Mesa 11.*Reservada/ })).toBeVisible()
    await fecha.fill(hoy)
    await expect(reservas.getByRole('button', { name: /Mesa 11.*Libre/ })).toBeVisible()
    await ventas.getByRole('button', { name: 'Pedidos', exact: true }).click()
    await ventas.getByRole('button', { name: /Mesa 11.*Libre/ }).click()
    await ventas.getByRole('button', { name: 'Abrir mesa' }).click()
    await expect(reservas.getByRole('button', { name: /Mesa 11.*Ocupada/ })).toBeVisible()
    await reservas.getByRole('button', { name: /Mesa 11.*Ocupada/ }).click()
    await expect(reservas.getByRole('button', { name: 'Seleccionar mesa' })).toHaveCount(0)
    const cantidad = ventas.getByLabel(/Agua mineral/)
    await cantidad.fill('2')
    await expect(cantidad).toHaveValue('2')
    await ventas.getByRole('button', { name: 'Guardar' }).first().click()
    await expect(ventas.getByText(/Total.*10\.00/)).toBeVisible()
    await ventas.getByRole('button', { name: 'Pedir cuenta' }).click()
    await expect(reservas.getByRole('button', { name: /Mesa 11.*Por pagar/ })).toBeVisible()
    let respuestasCierre = 0
    await ventas.route('**/rpc/cerrar_cuenta', async route => {
      respuestasCierre++
      if (respuestasCierre !== 1) { await route.continue(); return }
      const respuesta = await route.fetch()
      expect(respuesta.ok()).toBe(true)
      await route.abort()
    })
    await ventas.getByRole('button', { name: 'Cerrar cuenta' }).click()
    await expect(ventas.getByText(/Venta registrada. Código/)).toBeVisible()
    expect(respuestasCierre).toBe(2)
    await expect(reservas.getByRole('button', { name: /Mesa 11.*Libre/ })).toBeVisible()
    await ventas.getByRole('button', { name: 'Abrir mesa', exact: true }).click()
    await expect(ventas.getByRole('heading', { name: 'Pedido', exact: true })).toBeVisible()
    await expect(ventas.getByText(/Total.*0\.00/)).toBeVisible()
    await ventas.getByRole('button', { name: 'Pedir cuenta' }).click()
    await ventas.getByRole('button', { name: 'Cerrar cuenta' }).click()
    await expect(reservas.getByRole('button', { name: /Mesa 11.*Libre/ })).toBeVisible()
    await elegirHora(hora + 1)
    await expect(mesaLibre).toBeVisible()
  } finally {
    await Promise.all([reservas.close(), ventas.close()])
  }
})

test('reconexión y 30 actualizaciones remotas en la red local', async ({ browser }) => {
  test.setTimeout(90000)
  const [reservas, ventas] = await Promise.all([browser.newPage(), browser.newPage()])
  try {
    await Promise.all([reservas, ventas].map(page => page.goto('http://localhost:5173')))
    await Promise.all([reservas, ventas].map(page => expect(page.getByText('Plano conectado')).toBeVisible()))
    await reservas.getByRole('button', { name: /Mesa 12.*Libre/ }).click()
    const seleccionar = reservas.getByRole('button', { name: 'Seleccionar mesa' })
    const cancelar = reservas.getByRole('button', { name: 'Cancelar selección' })
    const enSeleccion = ventas.getByRole('button', { name: /Mesa 12.*En selección/ })
    const libre = ventas.getByRole('button', { name: /Mesa 12.*Libre/ })
    await ventas.context().setOffline(true)
    await expect(ventas.getByText('Plano sin conexión')).toBeVisible()
    await seleccionar.click()
    await expect(cancelar).toBeEnabled()
    await ventas.context().setOffline(false)
    await expect(ventas.getByText('Plano conectado')).toBeVisible()
    await expect(enSeleccion).toBeVisible()
    await cancelar.click()
    await expect(libre).toBeVisible()
    await libre.scrollIntoViewIfNeeded()

    const duraciones: number[] = []
    for (let ciclo = 0; ciclo < 15; ciclo++) {
      for (const [accion, estado] of [[seleccionar, 'seleccion'], [cancelar, 'libre']] as const) {
        await expect(accion).toBeEnabled()
        const visible = ventas.waitForFunction((esperado) => {
          const mesa = Array.from(document.querySelectorAll<HTMLButtonElement>('button.table-card'))
            .find(boton => boton.querySelector('strong')?.textContent?.trim() === 'Mesa 12')
          return mesa?.dataset.state === esperado && mesa.getClientRects().length > 0 ? Date.now() : false
        }, estado)
        const inicio = Date.now()
        await accion.click()
        const resultado = await visible
        const observado = await resultado.jsonValue()
        if (typeof observado !== 'number') throw new Error('No se pudo medir el cambio visible.')
        duraciones.push(observado - inicio)
        await resultado.dispose()
      }
    }
    duraciones.sort((a, b) => a - b)
    const evidencia = {
      red: 'Chromium y Supabase Docker en el mismo equipo mediante loopback',
      transiciones: duraciones.length,
      p50Ms: duraciones[Math.ceil(duraciones.length * 0.5) - 1],
      p95Ms: duraciones[Math.ceil(duraciones.length * 0.95) - 1],
      maxMs: duraciones.at(-1),
      casosDesde1000Ms: duraciones.filter(ms => ms >= 1000),
      duracionesMs: duraciones,
    }
    console.log(JSON.stringify(evidencia))
    await test.info().attach('latencia-local', { body: JSON.stringify(evidencia, null, 2), contentType: 'application/json' })
    expect(evidencia.casosDesde1000Ms).toHaveLength(0)
  } finally {
    await Promise.all([reservas.close(), ventas.close()])
  }
})
