# Sonqo · demo de reservas

Portada de Sonqo y reservas en Nuxt 4. Desde la raíz, ejecuta `pnpm --filter sonqo-web dev` con Supabase local activo y las migraciones aplicadas. La demo abre en `http://localhost:3001`.

Los selectores del diseño consultan intervalos de una hora en Madrid. El plano toma las mesas activas, capacidades y cambios del Supabase que usa Ventas. La confirmación muestra el código real de la reserva. El email opcional y las observaciones se guardan en la base privada. Este entorno usa datos de prueba y no envía notificaciones.

Compila con `pnpm --filter sonqo-web generate` para servir `.output/public`. Configura `VITE_SUPABASE_URL` y `VITE_SUPABASE_PUBLISHABLE_KEY` en el entorno de compilación del Worker.

[Documento técnico y entornos](../../docs/sonqo/documento-tecnico.md) · [Diccionario de datos](../../docs/sonqo/diccionario-datos.md) · [Respaldo](../../supabase/backups/sonqo/README.md)
