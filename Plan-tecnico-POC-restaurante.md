# Plan técnico para Codex · Restaurante con reservas en tiempo real

## Qué instalar en Windows antes de empezar

### Para ejecutar las dos webs y el backend local

1. Instala [Git para Windows](https://git-scm.com/downloads/win) para clonar el repositorio.
2. Instala [Node.js LTS](https://nodejs.org/en/download) con npm. Si el repositorio ya fija una versión de Node, usa esa versión.
3. Abre PowerShell e instala pnpm con `npm install --global pnpm`. Este gestor instalará las dependencias de ambas aplicaciones.
4. Comprueba WSL con `wsl --status`. Si falta, abre PowerShell como administrador, ejecuta `wsl --install` y reinicia si Windows lo solicita.
5. Instala [Docker Desktop para Windows](https://docs.docker.com/desktop/setup/install/windows-install/) con el motor WSL 2. Abre Docker Desktop y espera a que el motor esté listo. Supabase lo usará para ejecutar PostgreSQL, Auth y Realtime en tu computadora.

Abre una ventana nueva de PowerShell y comprueba la instalación. El último comando debe mostrar la sección del servidor de Docker.

```powershell
git --version
node --version
npm --version
pnpm --version
wsl --status
docker info
```

Cuando Codex haya creado el repositorio, ejecuta desde su raíz `pnpm install` y después `pnpm exec supabase start`. El proyecto incluirá Vue, Vite, Tailwind, Capacitor y la CLI de Supabase como dependencias. Para la primera prueba puedes abrir ventas en Edge y reservas en Brave.

### Para generar y probar el APK

Instala [Android Studio](https://developer.android.com/studio) cuando vayas a compilar la aplicación móvil. Completa el asistente inicial y, en **SDK Manager**, instala la plataforma Android que indique el proyecto, Android SDK Build-Tools y Platform-Tools. Usa el JDK incluido en Android Studio y el Gradle Wrapper del repositorio. Para probar en un celular físico, activa la depuración USB y autoriza la conexión desde el dispositivo.

## Encargo
Construye la POC por entregas verticales en el repositorio asignado. Revisa las convenciones existentes. Si está vacío, crea el monorepo descrito abajo. Empieza en local, ejecuta las pruebas de cada entrega y registra resultados. El primer hito es demostrar que dos dispositivos pueden competir por la misma mesa y solo uno obtiene la retención.

## 1. Arquitectura y despliegue
| Pieza | Implementación | Destino |
|---|---|---|
| apps/ventas | Vue 3 Options API, TypeScript, Vite, Tailwind; diseño móvil primero | Cloudflare Pages |
| apps/ventas/android | Capacitor empaqueta los recursos compilados de ventas; Gradle genera el APK | Celular Android del personal |
| apps/reservas | Segunda aplicación Vue, plano público, formulario y confirmación | Otro proyecto Cloudflare Pages |
| packages/ui y packages/api | Plano, leyenda, contador, tipos y cliente supabase-js | Compartidos entre aplicaciones |
| supabase/ | PostgreSQL, Auth, funciones SQL vía HTTPS y Realtime vía WebSocket | Supabase local con CLI y Docker; un proyecto regional en la nube para el piloto |
| tests/ | Integración con PostgreSQL real y Playwright con sesiones independientes | Local y CI |

Usar pnpm workspaces, lockfile y Gradle wrapper. Fijar versiones compatibles de Node, Capacitor, Android SDK y Gradle. Publicar las webs desde sus directorios de salida. Configurar fallback SPA. Incluir solo URL y clave publicable en clientes. Guardar credenciales administrativas y firma Android fuera del repositorio. Generar un nuevo APK para distribuir cambios de interfaz.

## 2. Alcance y supuestos
Un restaurante. Personal con cuenta precreada; público sin registro. Retención inicial configurable de 120 segundos tanto desde ventas como desde reservas. Consultar una mesa para ver detalles no la retiene. Una reserva confirmada bloquea inmediatamente la mesa aunque indique una fecha posterior; explicarlo antes de confirmar. Zona y moneda configurables, inicialmente America/Lima y PEN para los datos de ejemplo. Fuera de alcance: cobros reales, SUNAT, inventario, reportes, iOS, administración de usuarios y franjas avanzadas. Biometría Android, RF-08, queda como plus.

## 3. Modelo y consistencia
- mesas: número único, capacidad positiva, coordenadas, estado operativo, versión creciente, vencimiento visible. Solo datos públicos.
- retenciones: mesa única, hash de credencial privada y vencimiento. El servidor concede una sola retención activa por mesa.
- reservas: mesa, nombre, teléfono, fecha/hora, personas, estado confirmada/atendida. Una sola confirmada por mesa.
- productos: nombre, precio en unidades monetarias menores y activo. pedidos: mesa, reserva opcional, estado y versión. Índice único parcial para un pedido abierto o por pagar por mesa.
- lineas_pedido: producto, cantidad entera positiva y precio histórico. ventas: pedido único, total final, moneda y fecha. Calcular totales en servidor.
- operaciones: ID de intento, titular, comando, huella de parámetros y resultado de reintento. Acceso privado. Guardar en la transacción de negocio.
- Sembrar productos conocidos y mesas 5 y 11. Guardar instantes con zona y calcular el día de reservas en hora del restaurante.

## 4. Estados y retención
Libre (verde) → En selección al adquirir. En selección → Reservada (amarillo) al confirmar el cliente, u Ocupada (rojo) al confirmar apertura el personal. Cancelación o vencimiento → Libre. Reservada → Ocupada cuando el personal abre la reserva exacta. Ocupada → Por pagar (naranja) al pedir cuenta. Por pagar → Libre al cerrar y registrar venta. Mostrar texto además de color.

“En selección” se deriva de una mesa libre con vencimiento futuro. Cada comando bloquea la fila de mesa durante una transacción corta, verifica versión y estado después de tomar el bloqueo y evalúa el vencimiento con el reloj actual de PostgreSQL. Mantener el mismo orden de bloqueo al editar pedidos. Al expirar, otra sesión puede adquirir la mesa inmediatamente aunque el titular haya apagado el equipo. Cancelar o confirmar con una credencial antigua jamás debe modificar la siguiente retención. El contador se calcula en cada dispositivo usando la referencia horaria del servidor. Conservar el formulario si la selección vence.

## 5. Contratos HTTPS
| RPC | Entrada | Resultado |
|---|---|---|
| obtener_plano | Restaurante de demo | Mesas, capacidad, estado, versión, vencimiento y hora del servidor |
| retener_mesa | Mesa, versión vista y credencial privada de intento | Adquisición y vencimiento o conflicto |
| cancelar_retencion | Mesa y credencial | Estado vigente |
| confirmar_reserva | Mesa, credencial, nombre, teléfono, fecha/hora y personas | ID de confirmación |
| abrir_mesa | Mesa, versión y credencial para libre retenida o ID exacto de reserva vigente | Pedido abierto |
| ajustar_linea | Pedido, versión esperada, producto y cantidad final; cero elimina | Líneas, nueva versión y total |
| pedir_cuenta / cerrar_cuenta | Pedido y versión | Importe congelado / venta y total |
| consultar_pedido / listar_reservas_dia | Pedido / día local | Detalle o lista privada |

Todas las mutaciones llevan ID de operación. Generar la credencial visitante con aleatoriedad criptográfica antes de enviar la adquisición; guardar su hash en servidor. Ante timeout reutilizar ID y credencial y devolver el resultado ya confirmado al mismo titular. Rechazar misma clave con otro payload. Validar capacidad, fechas, permisos y transición. Exponer errores estables para conflicto, expiración, versión antigua, datos inválidos y acceso denegado.

## 6. Seguridad y tiempo real
Restringir escrituras directas a tablas. RLS y privilegios mínimos; comprobar pertenencia al personal en operaciones privadas. Fijar search_path y permisos de ejecución en funciones con privilegios elevados. Publicar solo datos públicos de mesas a visitantes; reservas y pedidos solo a personal autorizado. Excluir credenciales y teléfonos de logs públicos. Al conectar, suscribir y esperar confirmación, almacenar eventos entrantes, cargar instantánea y aplicar solo versiones posteriores. Repetir al reconectar. Bloquear confirmaciones sin conexión. Mostrar éxito solo al confirmar el servidor.

## 7. Entregas y pruebas de aceptación
1. Base reproducible. Crear workspace, semilla, sesión de personal, dos webs y APK. Verificar que todos leen el mismo plano.
2. Reserva vertical (RF-09 a RF-15). Dos sesiones compiten por mesa 5. Solo una gana. Confirmar muestra un ID único y reserva visible en ventas web y Android. Probar cancelación y expiración con titular desconectado. Intento tardío del titular anterior deja intacta la siguiente retención.
3. Venta (RF-01 a RF-07). Abrir mesa 11 en Android y observar rojo en la web. Agregar, quitar y cambiar cantidades; verificar total. Pedir cuenta congela líneas. Repetir cierre tras pérdida de respuesta: una venta y mesa libre. Verificar reservas del día cerca de medianoche. Impedir reserva de mesa ocupada, reservada o por pagar.
4. Validación. Probar reconexión con eventos atrasados, permisos anónimos por API y WebSocket y concurrencia mediante conexiones independientes. Medir toque a cambio visible remoto en grabación común de los dispositivos. Propuesta: 30 transiciones, documentar red, p50, p95, máximo y casos ≥ 1 s. Cada caso ≥ 1 s incumple el objetivo en esa ejecución.
5. Entrega. Publicar dos webs, generar APK para el mismo backend y verificar en Android físico. Entregar README con comandos exactos, variables de ejemplo, migraciones, datos de prueba, URLs, APK y evidencia. Distinguir pruebas ejecutadas de las pendientes por dispositivo o credenciales. RF-08 opcional tras validar el flujo principal.
