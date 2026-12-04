# Respaldo versionado de Sonqo

Captura de producción del **4 de diciembre de 2026**.

| Archivo | Contenido |
| --- | --- |
| [esquema.sql](esquema.sql) | Exportación de los esquemas public y private con definiciones, funciones, índices, restricciones, RLS y permisos. |
| [catalogos.sql](catalogos.sql) | Configuración efectiva (EUR y 90 segundos), 5 mesas, 49 productos y 46 referencias HTTPS a fotos. Las mesas inician en estado libre según los valores por defecto. Se conservan IDs de producto y se actualiza la secuencia. |
| [Diccionario de datos](../../../docs/sonqo/diccionario-datos.md) | Entidades, columnas, claves, restricciones y formato de pagos. |
| [Documento técnico](../../../docs/sonqo/documento-tecnico.md) | Arquitectura, reglas, operación y despliegue. |

La copia de Git permite recrear la configuración y los catálogos del piloto. Las cuentas de Auth, las reservas y datos de contacto, los pedidos, pagos, movimientos y operaciones quedan en el respaldo privado de producción. Las imágenes se referencian por URL; los binarios se sirven desde su alojamiento original.

## Restauración recomendada

En un **Supabase nuevo de desarrollo**, aplica las migraciones del repositorio con la semilla de demo desactivada. En un Supabase local recién creado, usa el reset con `--no-seed`. El comando reemplaza la base de desarrollo seleccionada; úsalo solo sobre una instancia local descartable. A continuación, importa los catálogos.

```powershell
pnpm exec supabase db reset --no-seed
pnpm exec supabase db query --file supabase/backups/sonqo/catalogos.sql
```

En una base de desarrollo remota dedicada, aplica las migraciones con `db push --remote=<ref>`, sin `--include-seed`. Importa catalogos.sql con psql y `ON_ERROR_STOP=1` usando una cadena suministrada por el gestor de credenciales. Crea nuevas cuentas de personal en Auth y registra sus UUID en private.personal. Comprueba que public.mesas está en la publicación supabase_realtime antes de probar sincronización.

El archivo esquema.sql es una instantánea del DDL para auditoría y restauración alternativa. Si se importa el DDL en vez de las migraciones, el Supabase de destino debe tener Auth, roles gestionados, el soporte de extensiones y Realtime. Inicializa la fila de configuración con `insert into private.configuracion values (true,90,'America/Lima','EUR');` antes de importar catálogos y agrega public.mesas a la publicación supabase_realtime si falta. Aplica una sola vía de restauración del esquema para evitar objetos duplicados.

La restauración se verificó en dos instancias aisladas de PostgreSQL en PGlite. Una cargó el volcado y la otra el historial de migraciones. Ambas cargaron los mismos catálogos y devolvieron el plano para visitantes. Las pruebas confirmaron que la cuenta anónima no puede leer reservas privadas. El entorno de prueba simula los roles y objetos de plataforma que aporta Supabase.

Para recuperar la operación completa, usa una copia privada gestionada según las instrucciones de Supabase. [Guía de respaldo y restauración](https://supabase.com/docs/guides/platform/migrating-within-supabase/backup-restore).
