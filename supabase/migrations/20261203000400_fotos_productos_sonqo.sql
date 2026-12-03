alter table private.productos add column foto text
  check (foto is null or (length(foto) <= 2048 and foto ~ '^https?://[^[:space:]]+$'));

create function public.guardar_producto_sonqo(
  p_id integer, p_nombre text, p_precio integer, p_activo boolean, p_categoria text, p_foto text
)
returns void language plpgsql security definer set search_path = ''
as $$
begin
  perform private.exigir_personal();
  if p_foto is not null and (length(p_foto) > 2048 or p_foto !~ '^https?://[^[:space:]]+$') then
    raise exception using message = 'DATOS_INVALIDOS', errcode = 'P0001';
  end if;
  perform public.guardar_producto_sonqo(p_id, p_nombre, p_precio, p_activo, p_categoria);
  update private.productos set foto = p_foto where nombre = btrim(p_nombre);
end;
$$;

revoke all on function public.guardar_producto_sonqo(integer, text, integer, boolean, text, text) from public;
grant execute on function public.guardar_producto_sonqo(integer, text, integer, boolean, text, text) to authenticated;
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
      'estado', case when m.activa then h.estado else m.estado end, 'vence', franja.vence)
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
         'items', (select coalesce(sum(l.cantidad), 0) from private.lineas_pedido l where l.pedido = p.id))
         order by v.fecha desc), '[]'::jsonb)
      from private.ventas v join private.pedidos p on p.id = v.pedido
      where p.vendedor = vendedor_id and v.fecha >= inicio_dia and v.fecha < fin_dia)
  );
end;
$$;
