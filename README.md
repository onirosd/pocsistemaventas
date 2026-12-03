# Restaurante con reservas en tiempo real

Dos webs comparten PostgreSQL y el plano público de Supabase Realtime. Reservas permite seleccionar y confirmar una mesa. Ventas permite al personal abrir mesas y reservas, gestionar cantidades, pedir cuenta y registrar el cierre.

## Disponibilidad por fecha y hora

En Reservas el cliente elige primero la fecha y hora de Lima. Cada reserva cubre una hora desde el inicio elegido. Por ejemplo, una mesa reservada el 3 de diciembre de 19:00 a 20:00 puede ofrecerse el 2 de diciembre, y el día 3 puede volver a reservarse desde las 20:00 si está libre en el nuevo intervalo.

El servidor rechaza solapamientos, mantiene la selección por dos minutos y vuelve a comprobar la disponibilidad al confirmar. Para una mesa abierta sin reserva, estima una hora de servicio desde la apertura. Si la cuenta sigue abierta al vencer esa hora, bloquea las reservas que empezarían durante la siguiente hora hasta que el personal cierre la cuenta. Ventas sigue mostrando el estado físico en el momento actual y solo puede abrir una reserva durante su intervalo.

## Operación del vendedor

- **Resumen** muestra mesas disponibles, ventas cerradas hoy en soles, pedidos en curso, cuentas por cerrar e historial del vendedor.
- **Pedidos** permite alternar entre varias mesas abiertas. Cada mesa admite un pedido activo y los cambios quedan atribuidos al vendedor. Al cerrar la cuenta, la mesa vuelve al plano como libre.
- **Mesas** permite registrar una mesa, editar sus asientos y desactivarla conservando el historial. El servidor protege mesas en uso y reservas futuras.
- **Productos** permite mantener la carta y desactivar productos. Los pedidos conservan el precio con que se agregó cada línea.

Dentro de los 30 minutos previos a una reserva, el vendedor debe confirmar la apertura forzada en un diálogo. El servidor cancela la reserva y abre el pedido en una sola transacción. El historial guarda el horario y el vendedor que autorizó la cancelación. Este piloto registra la cancelación sin enviar avisos al cliente.

## Entorno local en Windows

El proyecto fija Node 24.22.3 y pnpm 11.25.0. Abre Docker Desktop con WSL 2 y ejecuta estos comandos desde la raíz.

```powershell
pnpm install --frozen-lockfile
pnpm exec supabase start -x studio,mailpit,imgproxy,storage-api,postgres-meta,edge-runtime,logflare,vector,supavisor
./scripts/configurar-local.ps1
```

Si Docker se instaló con PowerShell abierto, abre una terminal nueva antes de ejecutar Supabase. El script local crea `.env` con `VITE_SUPABASE_URL` y `VITE_SUPABASE_PUBLISHABLE_KEY`. Para otro entorno usa [.env.example](.env.example). Supabase ejecuta las migraciones y carga las mesas 5, 6, 11 y 12 y el catálogo de demo.

En terminales separadas, ejecuta `pnpm dev:reservas` y `pnpm dev:ventas`. Abre [Reservas](http://localhost:5173) y [Ventas](http://localhost:5174). Ambas muestran el plano. Para crear una cuenta local de personal:

```powershell
./scripts/crear-personal-local.ps1 -Email personal@restaurante.test -Password (Read-Host 'Contraseña de demo' -AsSecureString)
```

## Pruebas

```powershell
pnpm build
pnpm test
pnpm exec playwright install chromium
$env:POC_STAFF_EMAIL = 'personal@restaurante.test'
$env:POC_STAFF_PASSWORD = [System.Net.NetworkCredential]::new('', (Read-Host 'Contraseña de demo' -AsSecureString)).Password
pnpm exec playwright test --workers=1
Remove-Item Env:POC_STAFF_PASSWORD
```

La suite SQL ejecuta las migraciones con PostgreSQL en PGlite. Playwright usa Supabase local y tres contextos de navegador para competir por la mesa 5 y comprobar la actualización remota. La prueba de venta usa la mesa 11. Ambas mesas deben estar libres al comenzar. La prueba de venta requiere la cuenta de personal.

### Resultados del 2 de diciembre de 2026

| Prueba | Resultado |
|---|---|
| Compilación de Reservas y Ventas | Correcta |
| SQL | Retención de 120 segundos, expiración, protección frente a credenciales antiguas, permisos, corte de día en Lima y cierre idempotente |
| Mesa 5 en Supabase local | Una sola sesión obtuvo la retención. Ventas observó la selección y la cancelación |
| Mesa 11 en Supabase local | Reserva, apertura, cambio de cantidades, cuenta y venta. El primer cierre se confirmó en el servidor y su respuesta se cortó deliberadamente. El reintento devolvió la misma venta |
| Reconexión | Ventas recuperó el estado vigente tras perder la conexión mientras Reservas retenía la mesa |
| Permisos en Supabase local | Un visitante puede leer el plano. REST y Realtime rechazan el acceso a las reservas privadas |
| Latencia local de 30 transiciones | p50 244 ms, p95 881 ms, máximo 884 ms, 0 casos de 1 s o más |
| Android físico por USB | APK instalado y firmado para depuración. Ventas abrió la mesa 11, agregó, cambió y quitó cantidades, pidió la cuenta y cerró la venta. Reservas recibió cada transición |

La medición usa Chromium y Supabase Docker en el mismo equipo mediante loopback, desde la orden de clic hasta que el navegador observador muestra el estado. Queda pendiente medir entre dispositivos físicos en la red del piloto.

## Android

El proyecto usa Capacitor 8, SDK Android 36, Build-Tools 36.0.0, JDK 21 y Gradle Wrapper 8.14.3. Instala Android Studio y el SDK desde SDK Manager o con `./scripts/instalar-sdk-android.ps1`. Configura `JAVA_HOME` con el directorio de tu JDK 21. El JDK 25 incluido en la versión de Android Studio instalada para esta POC es incompatible con el Gradle Wrapper. Para un APK de depuración contra el backend local con Microsoft OpenJDK:

```powershell
$env:JAVA_HOME = (Get-ChildItem "$env:ProgramFiles/Microsoft" -Directory -Filter 'jdk-21*' | Sort-Object Name -Descending | Select-Object -First 1).FullName
$env:ANDROID_HOME = "$env:LOCALAPPDATA/Android/Sdk"
pnpm --filter ventas build
pnpm --filter ventas exec cap sync android
Push-Location apps/ventas/android
try { .\gradlew.bat assembleDebug } finally { Pop-Location }
& "$env:ANDROID_HOME/platform-tools/adb.exe" reverse tcp:54321 tcp:54321
& "$env:ANDROID_HOME/platform-tools/adb.exe" install -r apps/ventas/android/app/build/outputs/apk/debug/app-debug.apk
```

Para un celular físico, activa la depuración USB y autoriza la conexión desde el dispositivo. Para el piloto, vuelve a compilar con la URL HTTPS y la clave publicable del mismo backend que usan las dos webs.

[Copia del APK local de Ventas](apps/ventas/android/app/build/outputs/apk/debug/ventas-local.apk). SHA-256 `847BA0B4E4008D185540A57D105AAE79BD3588514EFD5FD68CD788542C506DC7`.

## Publicación

El piloto usa dos Workers estáticos conectados a `main` y al mismo Supabase en la nube. Las direcciones son [Ventas](https://pocsistemaventas.diegowarthon1190.workers.dev/) y [Reservas](https://pocsistemareservas.diegowarthon1190.workers.dev/).

| Worker | Comando de compilación | Comando de despliegue |
|---|---|---|
| Ventas | `pnpm --filter ventas build` | `npx wrangler deploy --config wrangler.jsonc` |
| Reservas | `pnpm --filter reservas build` | `npx wrangler deploy --config apps/reservas/wrangler.jsonc` |

Para generar el APK del piloto, define las dos variables `VITE_SUPABASE_*` del proyecto en la nube antes de ejecutar el build y `cap sync android`. El APK de depuración distribuido para el piloto se guarda como `ventas-piloto.apk` en la carpeta de salida de Gradle.

### Publicación alternativa con Cloudflare Pages

Para un proyecto nuevo de Supabase dedicado a la demo, enlaza el repositorio y aplica las migraciones con la semilla. [Migraciones de Supabase](https://supabase.com/docs/guides/deployment/database-migrations).

```powershell
pnpm exec supabase login
pnpm exec supabase link --project-ref REF_DEL_PROYECTO
pnpm exec supabase db push --include-seed --remote
```

Desactiva el registro público en Supabase Auth, crea la cuenta de personal y registra su UUID en `private.personal`. Crea dos proyectos de Cloudflare Pages que construyan desde la raíz del workspace y define `VITE_SUPABASE_URL`, `VITE_SUPABASE_PUBLISHABLE_KEY`, `NODE_VERSION=24.22.3` y `PNPM_VERSION=11.25.0`. [Configuración de monorepos en Cloudflare Pages](https://developers.cloudflare.com/pages/configuration/monorepos/).

| Proyecto | Comando de compilación | Directorio de salida |
|---|---|---|
| Reservas | `pnpm --filter reservas build` | `apps/reservas/dist` |
| Ventas | `pnpm --filter ventas build` | `apps/ventas/dist` |

Cada salida incluye su fallback SPA. Las credenciales administrativas y la firma de Android se gestionan fuera del repositorio.
