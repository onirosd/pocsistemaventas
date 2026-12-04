# Diccionario de datos Sonqo

Fuente: [exportación del esquema de producción](../../supabase/backups/sonqo/esquema.sql), 4 de diciembre de 2026. **PK** indica clave primaria y **FK** clave foránea. Las columnas marcadas con ? admiten nulos. Los importes se guardan en la unidad mínima de la moneda, por ejemplo, 1250 equivale a 12,50 EUR. Los instantes son timestamptz; la interfaz Sonqo usa Europe/Madrid.

```mermaid
erDiagram
  MESAS ||--o{ RETENCIONES : recibe
  MESAS ||--o{ RESERVAS : recibe
  MESAS ||--o{ PEDIDOS : atiende
  RESERVAS o|--o| PEDIDOS : origina
  PERSONAL o|--o{ PEDIDOS : atiende
  PEDIDOS ||--o{ LINEAS_PEDIDO : contiene
  PRODUCTOS ||--o{ LINEAS_PEDIDO : identifica
  PEDIDOS ||--o| VENTAS : genera
  PERSONAL o|--o{ MOVIMIENTOS : registra
  MESAS o|--o{ MOVIMIENTOS : referencia
  PEDIDOS o|--o{ MOVIMIENTOS : referencia
```

| Tabla | Columnas y tipos | Uso y reglas |
| --- | --- | --- |
| public.mesas | numero integer PK; capacidad integer; x integer; y integer; estado text; version integer; vence timestamptz ?; activa boolean; zona text; forma text | Plano compartido. Capacidad y coordenadas positivas, coordenadas únicas. Estado físico libre, reservada, ocupada o por_pagar; la selección se deduce de vence y la RPC de plano. Forma cuadrada, rectangular o redonda. |
| private.configuracion | singleton boolean PK; segundos_retencion integer; zona text; moneda text | Fila única verdadera. Retención entre 1 y 90, valor del piloto 90; moneda EUR. zona conserva America/Lima para funciones heredadas. Las funciones y vistas Sonqo usan Madrid. |
| private.personal | id uuid PK/FK auth.users.id; nombre text | Personal autorizado; nombre por defecto Vendedor. Si se elimina la cuenta de Auth, se elimina la fila y se conserva la operación histórica con vendedor nulo. |
| private.retenciones | mesa integer PK/FK mesas.numero; titular text PK; vence timestamptz; fecha timestamptz ?; protege_pos boolean | Selección temporal. La identidad de la retención combina mesa y titular. Fecha puede quedar vacía al elegir mesa en móvil. protege_pos identifica la selección que protege la mesa del POS. |
| private.reservas | id uuid PK; mesa integer FK mesas.numero; nombre text; telefono text; fecha timestamptz; personas integer; estado text; correo text ?; observaciones text ? | Contacto privado, comensales positivos, inicio de turno. Estado confirmada, atendida o cancelada. Índice parcial por mesa y fecha para confirmadas. La RPC controla el solapamiento. |
| private.productos | id integer identity PK; nombre text; precio integer; activo boolean; categoria text; foto text ?; orden_carta integer ? | Carta, nombre único y precio no negativo. Foto es una URL de hasta 2048 caracteres. orden_carta permite ordenar dentro de las agrupaciones de la carta. |
| private.pedidos | id uuid PK; mesa integer FK mesas.numero; reserva uuid ? FK reservas.id; estado text; version integer; importe bigint ?; abierto_en timestamptz; vendedor uuid ? FK personal.id; comensales integer ? | Pedido abierto, por_pagar o cerrado. Índice único parcial para un pedido vigente por mesa. reserva es única cuando existe. version controla concurrencia. |
| private.lineas_pedido | pedido uuid PK/FK pedidos.id; producto integer PK/FK productos.id; cantidad integer; precio integer; nota text ? | Una línea por producto y pedido. La cantidad es positiva y el precio unitario se captura al agregar el artículo. |
| private.ventas | id uuid PK; pedido uuid FK pedidos.id; total bigint; moneda text; fecha timestamptz; metodo text ?; pagos jsonb ?; detalle jsonb ? | Una venta por pedido cerrado, sin duplicados. metodo vale efectivo, tarjeta o bizum para pagos simples cuando está registrado. pagos y detalle pueden faltar en ventas históricas. |
| private.movimientos | id bigint identity PK; fecha timestamptz; vendedor uuid ? FK personal.id; tipo text; mesa integer ? FK mesas.numero; pedido uuid ? FK pedidos.id; detalle jsonb | Historial de acciones como apertura, cancelación por apertura forzada y cierre. Índice por vendedor e ID descendente. |
| private.operaciones | id uuid PK; titular text; comando text; huella bytea; resultado jsonb ? | Registro de idempotencia. UUID de operación, huella de sus argumentos y resultado devuelto; una repetición con datos distintos se rechaza. |

## Formato de pagos y detalle

`ventas.pagos` es un arreglo de objetos de pago. Cada objeto contiene **metodo** e **importe**. También puede contener **etiqueta**, **recibido** para efectivo en moneda base o el par **moneda_original** e **importe_original** para moneda extranjera. Bizum opera en moneda base. La suma de los importes debe coincidir con ventas.total.

```json
[
  { "metodo": "tarjeta", "importe": 2000, "moneda_original": "USD", "importe_original": 2200 },
  { "metodo": "efectivo", "importe": 8000, "recibido": 8000 }
]
```

El ejemplo registra una venta de 100 EUR. El resumen atribuye 20 EUR a tarjeta y 80 EUR a efectivo; los 22 USD quedan como referencia. `ventas.detalle` guarda la instantánea de líneas devuelta por el cierre para mostrar el detalle histórico. `movimientos.detalle` depende de tipo y puede guardar, por ejemplo, el horario de una reserva cancelada.

**Acceso:** public.mesas tiene RLS con lectura del plano. El acceso a las tablas privadas se realiza mediante RPC con permisos explícitos. Las reglas de funciones, índices, claves y restricciones completas se conservan en el respaldo SQL.
