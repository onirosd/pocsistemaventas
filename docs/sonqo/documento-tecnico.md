# Documento técnico de Sonqo

**Edición del piloto:** 4 de diciembre de 2026 · **Android:** 1.7 (código 8) · **Esquema:** migración 20261204000400

## 1. Alcance y arquitectura

Sonqo permite reservar mesas del restaurante desde una web pública y operar el salón desde un punto de venta para el personal. El POS se ofrece como web adaptable y APK. Las tres interfaces comparten Supabase PostgreSQL, Auth y Realtime. Las operaciones de negocio se validan en PostgreSQL mediante funciones RPC. Cloudflare sirve las aplicaciones web y la descarga de Android.

| Entrega | Fuente | Ejecución |
| --- | --- | --- |
| [Reservas Sonqo](https://pocsistemareservas.diegowarthon1190.workers.dev/reservas) | [apps/sonqo](../../apps/sonqo/) | Nuxt 4, Vue 3, Pinia y TypeScript. Generación estática, Worker pocsistemareservas |
| [Ventas Sonqo](https://pocsistemaventas.diegowarthon1190.workers.dev/) | [apps/sonqo-pos](../../apps/sonqo-pos/) | Vue 3, Vite, Pinia y TypeScript. Worker pocsistemaventas |
| [APK 1.7](https://sonqo-descargas.diegowarthon1190.workers.dev/sonqo-pos.apk?v=1.7) | [apps/ventas/android](../../apps/ventas/android/) | Capacitor 8 con los archivos compilados del POS. Worker sonqo-descargas |
| Backend | [supabase/migrations](../../supabase/migrations/) | PostgreSQL, Supabase Auth, PostgREST RPC y Realtime |
| Pruebas | [tests](../../tests/) | Node Test Runner, PostgreSQL en PGlite y Playwright |

```mermaid
flowchart LR
  Cliente["Navegador del cliente"] --> Reservas["Reservas · Nuxt"]
  Mozo["Navegador del vendedor"] --> POS["Ventas · Vue"]
  Android["Android · Capacitor"] --> POSUI["POS integrado en el APK"]
  Reservas --> API["Supabase · RPC y Realtime"]
  POS --> API
  POSUI --> API
  API --> PG["PostgreSQL · public y private"]
  POS --> Auth["Supabase Auth"]
  POSUI --> Auth
```

Reservas consume el plano mediante RPC y se suscribe a cambios en public.mesas para actualizar disponibilidad. También refresca cuando vuelve la conexión. El servidor devuelve su hora y el cliente ajusta la cuenta regresiva con el desfase observado. POS usa la sesión de Auth para consultar el salón, ejecutar comandos y obtener los totales e historial del vendedor.

## 2. Reservas y reglas de disponibilidad

- El cliente elige día y hora en horario de Madrid. Cada turno se ofrece en intervalos de 30 minutos, dura una hora y debe empezar al menos una hora después del momento actual. El servidor vuelve a validar el inicio y los solapamientos. Una reserva de mañana afecta a su propio intervalo, incluso si hoy se elige la misma mesa y hora.
- En escritorio se muestran fecha, horario y plano juntos. La selección reserva temporalmente el turno. Fecha y hora permanecen fijadas durante la selección, pero la cantidad de personas sigue editable hasta el aforo de la mesa. El reloj aparece encima del plano.
- En móvil el flujo es mesa → día y hora → personas → contacto → confirmación. La selección inicial protege la mesa y consulta los turnos disponibles. Elegir un turno conserva el vencimiento de la retención inicial. El contador permanece visible durante el flujo.
- El límite configurado y aplicado en producción es **90 segundos**. La selección se cancela al salir por navegación interna con confirmación. Al cerrar el navegador se intenta liberar en segundo plano y el vencimiento de PostgreSQL cubre el cierre abrupto o una pérdida de conexión.
- El plano distingue mesa libre, en selección, reservada, ocupada y por pagar. Se consideran reservas confirmadas y pedidos activos al calcular el estado del turno. Desactivar una mesa la retira del plano público; el historial conserva sus referencias.
- Al confirmar se valida el aforo y se guardan contacto, turno y número de personas. El cliente recibe un código en pantalla. El flujo no envía automáticamente mensajes de confirmación ni cancelación.

## 3. Operación de ventas

1. El vendedor inicia sesión en una pantalla separada. Su identidad de Supabase Auth debe existir también en private.personal.
2. En Salón o Pedidos abre una mesa, asigna comensales y añade artículos de la carta. Puede gestionar varias mesas. Cada mesa admite un pedido activo. El pedido conserva el precio capturado cuando se añadió el producto.
3. Una reserva próxima se señala con una hora de anticipación. Dentro de los 30 minutos anteriores, abrir la mesa requiere confirmación de apertura forzada. La base cancela la reserva, abre el pedido y registra el movimiento del vendedor dentro de la misma transacción.
4. **Pedir la cuenta** cambia el pedido a por pagar. Se puede cerrar con un medio de pago o dividir la cuenta por importe, partes iguales o platos. En partes iguales se distribuyen los céntimos sobrantes. En división por platos cada unidad se asigna una vez.
5. Cada pago registra efectivo, tarjeta o Bizum. Si se usa otra divisa, se registra el importe original y su equivalente manual en euros. El resumen acumula el equivalente por medio de pago. La aplicación registra el cobro, sin integrar una pasarela bancaria.
6. El cierre valida los importes y su suma en la base. Si falla, la cuenta sigue por pagar y el vendedor conserva el borrador mientras el editor permanece abierto. El cierre correcto guarda la venta, libera la mesa y cierra el editor.
7. El resumen presenta mesas disponibles, ventas y pedidos del vendedor, cuentas pendientes y movimientos históricos. Puede desplegar una venta para consultar platos y pagos.
8. En Productos se mantiene precio, categoría, disponibilidad e imagen mediante URL. En Mesas se editan zona, asientos y forma cuadrada, rectangular o redonda. En móvil, **Crear nueva mesa** se muestra al inicio y el formulario de alta o edición aparece desde el borde inferior.

## 4. Contratos y control de acceso

| Operación | RPC principal | Identidad |
| --- | --- | --- |
| Consultar el plano para un instante | obtener_plano_sonqo | Visitante o personal |
| Consultar turnos de una mesa seleccionada | turnos_mesa_sonqo | Visitante con credencial de selección cuando corresponde |
| Iniciar selección móvil y fijar horario | elegir_mesa_sonqo, fijar_turno_sonqo | Visitante con credencial de selección |
| Retener un turno en escritorio | retener_mesa_sonqo | Visitante con credencial de selección |
| Cancelar o confirmar una selección | cancelar_retencion, confirmar_reserva_sonqo | Visitante que posee la retención |
| Salón, carta y lista de ventas del vendedor | salon_sonqo | Sesión Auth y fila en private.personal |
| Abrir, ajustar, pedir y cerrar | operar_pos_sonqo | Personal, validación de pedido y versión |
| Mantenimiento de productos y mesas | guardar_producto_sonqo, guardar_mesa_sonqo | Personal |

Las tablas operativas y de contacto están bajo private. public.mesas expone el plano con RLS y lectura para anon y authenticated. Las mutaciones se restringen a funciones con permisos explícitos. Las operaciones con identificador UUID registran titular, comando, huella y resultado para detectar el reuso del identificador con datos diferentes y recuperar una respuesta repetida. La versión del pedido y las restricciones de unicidad protegen frente a cambios concurrentes. Consulta el [diccionario de datos](diccionario-datos.md) para columnas, claves y formatos.

## 5. Entornos utilizados

| Componente | Desarrollo | Producción |
| --- | --- | --- |
| Infraestructura | Windows, Docker Desktop con WSL 2 y procesos locales de Node | Cloudflare Workers para recursos estáticos y Supabase administrado para los servicios de datos |
| Reservas | `http://localhost:3001/reservas`, Nuxt con recarga de cambios | Worker pocsistemareservas, compilación estática de apps/sonqo |
| Punto de venta | `http://localhost:5175/`, Vite con recarga de cambios | Worker pocsistemaventas, compilación de apps/sonqo-pos |
| Base de datos, Auth y Realtime | Proyecto Docker poc-restaurante, API en `http://127.0.0.1:54321`; migraciones y datos de prueba | Proyecto Supabase pocventas. Referencia tsuhyymbqkotmjmgmych, API en `https://tsuhyymbqkotmjmgmych.supabase.co`; catálogos y operación del piloto |
| Android | Emulador Sonqo_API_36, paquete pe.restaurante.poc.ventas.dev, variante local y acceso por ADB reverse al puerto 54321 | Paquete pe.restaurante.poc.ventas, APK 1.7 firmado para depuración y distribuido por el Worker sonqo-descargas; acceso directo a la API HTTPS |
| Configuración | `.env` local generado por el script de configuración y una cuenta de vendedor de prueba | Variables de compilación por Worker y para el APK. El personal del piloto se gestiona en Supabase Auth y private.personal |
| Verificación | Flujos completos con datos de prueba, dos clientes, escritura en base, concurrencia y fallos inducidos | Comprobación de URLs, conexión, inicio de sesión y navegación sin crear movimientos |

El backend se selecciona por las variables de compilación. Para el emulador se usa el paquete Dev con Supabase local; el APK descargable se compila por separado con la configuración de producción. Las dos webs de producción usan el mismo backend que el APK.

### Puesta en marcha de desarrollo

Requisitos del workspace: Node 24, pnpm 11.25.0 y Docker Desktop. Android usa JDK 21, SDK 36, Build-Tools 36.0.0 y el Gradle Wrapper del proyecto.

```powershell
pnpm install --frozen-lockfile
pnpm exec supabase start
./scripts/configurar-local.ps1
pnpm --filter sonqo-web dev
# En otra terminal
pnpm --filter sonqo-pos dev
```

Las variables VITE_SUPABASE_URL y VITE_SUPABASE_PUBLISHABLE_KEY seleccionan el backend en compilación. Usa la clave publicable de ese entorno. Crea cuentas de prueba localmente mediante [crear-personal-local.ps1](../../scripts/crear-personal-local.ps1). El emulador ejecuta Sonqo POS Dev (pe.restaurante.poc.ventas.dev) mediante [instalar-sonqo-local.ps1](../../scripts/instalar-sonqo-local.ps1), con ADB reverse hacia Supabase local.

```powershell
pnpm test
pnpm --filter sonqo-web generate
pnpm --filter sonqo-pos build
```

Se probaron en desarrollo la competencia por la mesa, el vencimiento, la cancelación, el contador en escritorio, el selector de personas, los tres tipos de cobro dividido y el cierre normal. En el emulador se provocó un error de guardado y se verificó la recuperación. También se verificaron las altas y ediciones de mesa desde el formulario móvil. En producción se validaron la carga del plano, el acceso al POS y la apertura y cierre de formularios en web móvil y APK, mediante pruebas de lectura y navegación.

## 6. Publicación y mantenimiento

1. Comprueba el destino con `pnpm exec supabase db push --remote=<ref> --dry-run`. Aplica únicamente las migraciones pendientes del proyecto Sonqo. La semilla de demo pertenece al entorno local.
2. Configura las dos variables VITE en el **entorno de compilación** de cada Worker. Desde la raíz del monorepo, la configuración de Reservas es [apps/reservas/wrangler.jsonc](../../apps/reservas/wrangler.jsonc) y construye apps/sonqo/.output/public. Ventas usa [wrangler.jsonc](../../wrangler.jsonc) y construye apps/sonqo-pos/dist. En Workers Builds usa el comando de cada configuración, con su opción --config. Un override --assets que apunte a apps/ventas/dist sirve la aplicación anterior.
3. Para Android de piloto, configura JAVA_HOME, ANDROID_HOME y las variables de producción. Ejecuta `pnpm --filter sonqo-pos build`, `pnpm --filter ventas exec cap sync android` y `./gradlew.bat assembleDebug` en apps/ventas/android. Incrementa versionCode en cada versión. Verifica la firma con apksigner y publica app-debug.apk como sonqo-pos.apk en el Worker de descargas. La firma de depuración corresponde al piloto fuera de Play Store.
4. Comprueba las URLs de ambos Workers, carga del plano, inicio de sesión, registro y lectura de la versión con aapt, firma y SHA-256 del APK servido. Haz las pruebas que crean datos contra desarrollo.
5. Para volver a una versión web usa el historial de despliegues del Worker. Para Android, publica la compilación compatible con un versionCode superior si ya se instaló una versión más alta. Comprueba la compatibilidad con las migraciones ya aplicadas antes de cualquier reversión.

El [respaldo versionado](../../supabase/backups/sonqo/README.md) contiene el esquema y los catálogos recuperables del piloto. Para recuperar historial y usuarios operativos se necesita el respaldo privado de Supabase.
