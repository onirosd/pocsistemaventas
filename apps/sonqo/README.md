# Sonqo · demo de reservas

Portada de Sonqo y reservas en Nuxt 4. Desde la raíz, ejecuta `pnpm dev:sonqo` con Supabase local activo y las migraciones aplicadas. La demo abre en `http://localhost:3001`.

Los selectores del diseño consultan intervalos de una hora en Madrid. El plano toma las mesas activas, capacidades y cambios del Supabase que usa Ventas. La confirmación muestra el código real de la reserva. El email opcional y las observaciones se guardan en la base privada. Este entorno usa datos de prueba y no envía notificaciones.

La app puede compilarse con `pnpm --filter sonqo-web generate` para servir `.output/public`. Para publicar en otro entorno, configura la URL de Supabase y la clave publicable con `NUXT_PUBLIC_SUPABASE_URL` y `NUXT_PUBLIC_SUPABASE_ANON_KEY`.
