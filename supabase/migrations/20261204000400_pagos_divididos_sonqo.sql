alter table private.ventas add column pagos jsonb;
alter table private.ventas add column detalle jsonb;

create or replace function public.operar_pos_sonqo(p_comando text, p_operacion uuid, p_datos jsonb)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
  resultado jsonb;
  pagos_recibidos jsonb := p_datos->'pagos';
  pago jsonb;
  suma bigint := 0;
  importe bigint;
  venta_id uuid;
begin
  if p_comando not in ('abrir', 'ajustar', 'anotar', 'pedir', 'volver', 'cerrar', 'liberar')
    or p_comando is null or p_datos is null then
    raise exception using message = 'DATOS_INVALIDOS', errcode = 'P0001';
  end if;
  if pagos_recibidos is not null then
    if p_comando <> 'cerrar' or jsonb_typeof(pagos_recibidos) <> 'array' or p_datos ? 'metodo' then
      raise exception using message = 'PAGOS_INVALIDOS', errcode = 'P0001';
    end if;
    if jsonb_array_length(pagos_recibidos) not between 1 and 200 then
      raise exception using message = 'PAGOS_INVALIDOS', errcode = 'P0001';
    end if;
    for pago in select value from jsonb_array_elements(pagos_recibidos) loop
      if jsonb_typeof(pago) <> 'object'
        or coalesce(pago->>'metodo', '') not in ('tarjeta', 'efectivo', 'bizum')
        or coalesce(pago->>'importe', '') !~ '^[1-9][0-9]{0,11}$'
        or coalesce(length(pago->>'etiqueta'), 0) > 80
        or (pago ? 'recibido' and (
          pago->>'metodo' <> 'efectivo' or coalesce(pago->>'recibido', '') !~ '^[1-9][0-9]{0,11}$'
          or pago ? 'moneda_original'))
        or ((pago ? 'moneda_original') <> (pago ? 'importe_original'))
        or (pago ? 'moneda_original' and (
          coalesce(pago->>'moneda_original', '') not in ('USD', 'GBP', 'PEN', 'EUR')
          or coalesce(pago->>'importe_original', '') !~ '^[1-9][0-9]{0,11}$'
          or pago->>'metodo' = 'bizum')) then
        raise exception using message = 'PAGOS_INVALIDOS', errcode = 'P0001';
      end if;
      importe := (pago->>'importe')::bigint;
      if (pago->>'recibido')::bigint < importe then
        raise exception using message = 'PAGOS_INVALIDOS', errcode = 'P0001';
      end if;
      suma := suma + importe;
    end loop;
  end if;

  -- El cierre del pedido y el desglose se guardan en la misma transacción.
  resultado := private.mutar_venta(p_comando, p_operacion, p_datos || '{"directo": true}'::jsonb);
  if p_comando = 'cerrar' then
    venta_id := (resultado->>'venta')::uuid;
    if pagos_recibidos is not null and suma is distinct from (
      select v.total from private.ventas v where v.id = venta_id
    ) then
      raise exception using message = 'PAGOS_NO_COINCIDEN', errcode = 'P0001';
    end if;
    update private.ventas set pagos = pagos_recibidos, detalle = resultado->'lineas'
    where id = venta_id and detalle is null;
  end if;
  return resultado;
end;
$$;
create or replace function public.salon_sonqo()
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
declare
  vendedor_id uuid := private.exigir_personal();
  ahora timestamptz := statement_timestamp();
  inicio_dia timestamptz := date_trunc('day', ahora at time zone 'Europe/Madrid') at time zone 'Europe/Madrid';
  fin_dia timestamptz := (date_trunc('day', ahora at time zone 'Europe/Madrid') + interval '1 day') at time zone 'Europe/Madrid';
begin
  return jsonb_build_object(
    'vendedor', (select p.nombre from private.personal p where p.id = vendedor_id),
    'moneda', (select c.moneda from private.configuracion c),
    'mesas', (select coalesce(jsonb_agg(to_jsonb(m) || jsonb_build_object(
      'estado', case when m.activa then h.estado else m.estado end, 'vence', greatest(franja.vence, (select max(r.vence) from private.retenciones r where r.mesa = m.numero and r.protege_pos and r.vence > ahora)))
      order by m.numero), '[]'::jsonb)
      from public.mesas m cross join lateral private.situacion_mesa(m, null, ahora) h
      cross join lateral private.situacion_mesa(m, ahora, ahora) franja),
    'pedidos', (select coalesce(jsonb_agg(private.detalle_pedido(p.id)), '[]'::jsonb)
      from private.pedidos p where (p.vendedor = vendedor_id or p.vendedor is null) and p.estado in ('abierto', 'por_pagar')),
    'productos', (select coalesce(jsonb_agg(to_jsonb(p) order by p.nombre), '[]'::jsonb) from private.productos p),
    'reservas', (select coalesce(jsonb_agg(jsonb_build_object(
       'id', r.id, 'mesa', r.mesa, 'nombre', r.nombre, 'telefono', r.telefono, 'personas', r.personas,
       'fecha', r.fecha, 'observaciones', r.observaciones) order by r.fecha), '[]'::jsonb)
      from private.reservas r where r.estado = 'confirmada' and r.fecha + interval '1 hour' > ahora
        and (r.fecha < fin_dia or r.fecha <= ahora + interval '30 minutes')),
    'historial', (select coalesce(jsonb_agg(to_jsonb(m) order by m.id desc), '[]'::jsonb) from (
      select id, fecha, mesa, tipo from private.movimientos where vendedor = vendedor_id order by id desc limit 35) m),
    'ventas', (select coalesce(jsonb_agg(jsonb_build_object('id', v.id, 'mesa', p.mesa, 'total', v.total,
         'metodo', v.metodo, 'fecha', v.fecha, 'moneda', v.moneda,
         'pagos', v.pagos, 'detalle', coalesce(v.detalle, private.detalle_pedido(v.pedido)->'lineas'),
         'items', (select coalesce(sum(l.cantidad), 0) from private.lineas_pedido l where l.pedido = p.id))
         order by v.fecha desc), '[]'::jsonb)
      from private.ventas v join private.pedidos p on p.id = v.pedido
      where p.vendedor = vendedor_id and v.fecha >= inicio_dia and v.fecha < fin_dia)
  );
end;
$$;
