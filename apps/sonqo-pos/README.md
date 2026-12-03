# Sonqo Punto de Venta

Interfaz Vue conectada al mismo Supabase que la web de reservas. El acceso usa una cuenta de personal de Supabase Auth.

Desde la raíz, configura el entorno local según el README principal, aplica las migraciones y ejecuta `pnpm dev:sonqo-pos`. El punto de venta abre en <http://localhost:5175/>.

El salón muestra el estado de las mesas y las reservas próximas. Pedidos, notas, productos, mesas y ventas se guardan en la base. El cobro registra el método de pago en el historial. La aplicación muestra la moneda configurada en Supabase.

Para compilar, ejecuta `pnpm --filter sonqo-pos build`.
