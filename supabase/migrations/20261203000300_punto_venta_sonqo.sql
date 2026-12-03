alter table public.mesas add column zona text not null default 'Salón';
alter table private.productos add column categoria text not null default 'general';
alter table private.pedidos add column comensales integer check (comensales > 0);
alter table private.lineas_pedido add column nota text;
alter table private.ventas add column metodo text check (metodo in ('efectivo', 'tarjeta', 'bizum'));

create or replace function private.mutar_venta(p_comando text, p_operacion uuid, p_datos jsonb)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
  v_titular text := private.exigir_personal()::text;
  v_huella bytea := extensions.digest(p_datos::text, 'sha256');
  v_previa private.operaciones;
  v_mesa public.mesas;
  v_pedido private.pedidos;
  v_reserva private.reservas;
  v_producto private.productos;
  v_id uuid := (p_datos->>'pedido')::uuid;
  v_numero integer := (p_datos->>'mesa')::integer;
  v_version integer := (p_datos->>'version')::integer;
  v_cantidad integer := (p_datos->>'cantidad')::integer;
  v_resultado jsonb;
  v_ahora timestamptz;
  v_credencial text;
  v_estado text;
  v_proxima private.reservas;
  v_cancelada private.reservas;
  v_comensales integer := (p_datos->>'comensales')::integer;
  v_metodo text := p_datos->>'metodo';
  v_nota text := nullif(btrim(p_datos->>'nota'), '');
  v_directo boolean := coalesce((p_datos->>'directo')::boolean, false);
begin
  if p_operacion is null then raise exception using message = 'DATOS_INVALIDOS', errcode = 'P0001'; end if;
  insert into private.operaciones values (p_operacion, v_titular, p_comando, v_huella, null) on conflict (id) do nothing;
  select * into v_previa from private.operaciones where id = p_operacion for update;
  if v_previa.titular <> v_titular or v_previa.huella <> v_huella or v_previa.comando <> p_comando then
    raise exception using message = 'OPERACION_REUTILIZADA', errcode = 'P0001';
  end if;
  if v_previa.resultado is not null then return v_previa.resultado; end if;

  if p_comando <> 'abrir' then select mesa into v_numero from private.pedidos where id = v_id; end if;
  select * into v_mesa from public.mesas where numero = v_numero for update;
  if not found then raise exception using message = 'DATOS_INVALIDOS', errcode = 'P0001'; end if;

  if p_comando = 'abrir' then
    if not v_directo and v_mesa.version is distinct from v_version then raise exception using message = 'VERSION_ANTIGUA', errcode = 'P0001'; end if;
    if not v_mesa.activa or v_mesa.estado <> 'libre' then raise exception using message = 'CONFLICTO', errcode = 'P0001'; end if;
    v_ahora := clock_timestamp();
    if p_datos->>'reserva' is not null then
      select * into v_reserva from private.reservas where mesa = v_numero and estado = 'confirmada'
        and id = (p_datos->>'reserva')::uuid and fecha <= v_ahora and fecha + interval '1 hour' > v_ahora for update;
      if not found then raise exception using message = 'HORARIO_NO_DISPONIBLE', errcode = 'P0001'; end if;
      update private.reservas set estado = 'atendida' where id = v_reserva.id;
    elsif v_directo then
      select * into v_proxima from private.reservas r
        where r.mesa = v_numero and r.estado = 'confirmada'
          and r.fecha <= v_ahora + interval '30 minutes' and r.fecha + interval '1 hour' > v_ahora
        order by r.fecha limit 1 for update;
      if v_proxima.id is not null then
        if not (p_datos ? 'forzar') then
          raise exception using message = 'RESERVA_PROXIMA', errcode = 'P0001';
        end if;
        if v_proxima.id is distinct from (p_datos->>'forzar')::uuid or v_proxima.fecha <= v_ahora then
          raise exception using message = 'RESERVA_CAMBIO', errcode = 'P0001';
        end if;
        update private.reservas set estado = 'cancelada' where id = v_proxima.id returning * into v_cancelada;
      elsif p_datos ? 'forzar' then
        raise exception using message = 'RESERVA_CAMBIO', errcode = 'P0001';
      end if;
      if exists (select 1 from private.retenciones r where r.mesa = v_numero and r.vence > v_ahora and
          (r.fecha is null or (r.fecha < v_ahora + interval '1 hour' and r.fecha + interval '1 hour' > v_ahora))) then
        raise exception using message = 'CONFLICTO', errcode = 'P0001';
      end if;
    else
      v_credencial := encode(extensions.digest(p_datos->>'credencial', 'sha256'), 'hex') || ':' || v_titular;
      if not exists (select 1 from private.retenciones r where r.mesa = v_numero and r.fecha is null
        and r.vence > v_ahora and r.titular = v_credencial) then
        raise exception using message = 'RETENCION_VENCIDA', errcode = 'P0001';
      end if;
      select h.estado into v_estado from private.situacion_mesa(v_mesa, v_ahora, v_ahora, v_credencial) h;
      if v_estado <> 'libre' then raise exception using message = 'HORARIO_NO_DISPONIBLE', errcode = 'P0001'; end if;
      delete from private.retenciones where mesa = v_numero and titular = v_credencial;
    end if;
    if v_comensales is not null and v_comensales not between 1 and v_mesa.capacidad then
      raise exception using message = 'DATOS_INVALIDOS', errcode = 'P0001';
    end if;
    insert into private.pedidos (mesa, reserva, vendedor, comensales)
      values (v_numero, v_reserva.id, v_titular::uuid, coalesce(v_comensales, v_reserva.personas)) returning id into v_id;
    update public.mesas set estado = 'ocupada', vence = null, version = version + 1 where numero = v_numero;
  else
    select * into v_pedido from private.pedidos where id = v_id for update;
    if v_pedido.vendedor is not null and v_pedido.vendedor <> v_titular::uuid then
      raise exception using message = 'PEDIDO_OTRO_VENDEDOR', errcode = 'P0001';
    end if;
    if v_pedido.vendedor is null then
      update private.pedidos set vendedor = v_titular::uuid where id = v_id;
    end if;
    if v_pedido.version is distinct from v_version then raise exception using message = 'VERSION_ANTIGUA', errcode = 'P0001'; end if;

    if p_comando = 'ajustar' and v_pedido.estado = 'abierto' then
      select * into v_producto from private.productos where id = (p_datos->>'producto')::integer;
      if not found or v_cantidad is null or v_cantidad < 0 or (v_cantidad > 0 and not v_producto.activo) then
        raise exception using message = 'DATOS_INVALIDOS', errcode = 'P0001';
      end if;
      if v_cantidad = 0 then
        delete from private.lineas_pedido where pedido = v_id and producto = v_producto.id;
      else
        insert into private.lineas_pedido (pedido, producto, cantidad, precio) values (v_id, v_producto.id, v_cantidad, v_producto.precio)
          on conflict (pedido, producto) do update set cantidad = excluded.cantidad;
      end if;
      update private.pedidos set version = version + 1 where id = v_id;
    elsif p_comando = 'anotar' and v_pedido.estado = 'abierto' then
      if length(v_nota) > 200 then raise exception using message = 'DATOS_INVALIDOS', errcode = 'P0001'; end if;
      update private.lineas_pedido set nota = v_nota where pedido = v_id and producto = (p_datos->>'producto')::integer;
      if not found then raise exception using message = 'DATOS_INVALIDOS', errcode = 'P0001'; end if;
      update private.pedidos set version = version + 1 where id = v_id;
    elsif p_comando = 'volver' and v_pedido.estado = 'por_pagar' then
      update private.pedidos set estado = 'abierto', importe = null, version = version + 1 where id = v_id;
      update public.mesas set estado = 'ocupada', version = version + 1 where numero = v_numero;
    elsif p_comando = 'liberar' and v_pedido.estado = 'abierto'
      and not exists (select 1 from private.lineas_pedido where pedido = v_id) then
      update private.pedidos set estado = 'cerrado', version = version + 1 where id = v_id;
      update public.mesas set estado = 'libre', version = version + 1 where numero = v_numero;
    elsif p_comando = 'pedir' and v_pedido.estado = 'abierto' then
      update private.pedidos set version = version + 1, estado = 'por_pagar',
        importe = (private.detalle_pedido(v_id)->>'total')::bigint where id = v_id;
      update public.mesas set version = version + 1, estado = 'por_pagar' where numero = v_numero;
    elsif p_comando = 'cerrar' and v_pedido.estado = 'por_pagar' then
      if v_metodo is not null and v_metodo not in ('efectivo', 'tarjeta', 'bizum') then
        raise exception using message = 'DATOS_INVALIDOS', errcode = 'P0001';
      end if;
      insert into private.ventas (pedido, total, moneda, metodo)
        select v_id, v_pedido.importe, moneda, v_metodo from private.configuracion;
      update private.pedidos set version = version + 1, estado = 'cerrado' where id = v_id;
      update public.mesas set version = version + 1, estado = 'libre' where numero = v_numero;
    else
      raise exception using message = 'CONFLICTO', errcode = 'P0001';
    end if;
  end if;
  v_resultado := private.detalle_pedido(v_id);
  if v_cancelada.id is not null then
    insert into private.movimientos (vendedor, tipo, mesa, pedido, detalle)
      values (v_titular::uuid, 'apertura_forzada', v_numero, v_id,
        jsonb_build_object('reserva', v_cancelada.id, 'horario', v_cancelada.fecha));
  else
    insert into private.movimientos (vendedor, tipo, mesa, pedido, detalle)
      values (v_titular::uuid, p_comando, v_numero, v_id,
        jsonb_strip_nulls(jsonb_build_object(
          'total', v_resultado->'total', 'producto', p_datos->'producto', 'cantidad', p_datos->'cantidad')));
  end if;
  update private.operaciones set resultado = v_resultado where id = p_operacion;
  return v_resultado;
end;
$$;

create function public.operar_pos_sonqo(p_comando text, p_operacion uuid, p_datos jsonb)
returns jsonb language plpgsql security definer set search_path = ''
as $$
begin
  if p_comando not in ('abrir', 'ajustar', 'anotar', 'pedir', 'volver', 'cerrar', 'liberar')
    or p_comando is null or p_datos is null then
    raise exception using message = 'DATOS_INVALIDOS', errcode = 'P0001';
  end if;
  return private.mutar_venta(p_comando, p_operacion, p_datos || '{"directo": true}'::jsonb);
end;
$$;

create function public.salon_sonqo()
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
         'metodo', v.metodo, 'fecha', v.fecha,
         'items', (select coalesce(sum(l.cantidad), 0) from private.lineas_pedido l where l.pedido = p.id))
         order by v.fecha desc), '[]'::jsonb)
      from private.ventas v join private.pedidos p on p.id = v.pedido
      where p.vendedor = vendedor_id and v.fecha >= inicio_dia and v.fecha < fin_dia)
  );
end;
$$;

create function public.guardar_mesa_sonqo(p_numero integer, p_capacidad integer, p_activa boolean, p_zona text)
returns void language plpgsql security definer set search_path = ''
as $$
begin
  if p_zona is null or length(btrim(p_zona)) not between 1 and 60 then
    raise exception using message = 'DATOS_INVALIDOS', errcode = 'P0001';
  end if;
  perform public.guardar_mesa(p_numero, p_capacidad, p_activa);
  update public.mesas set zona = btrim(p_zona) where numero = p_numero and zona is distinct from btrim(p_zona);
end;
$$;

create function public.guardar_producto_sonqo(p_id integer, p_nombre text, p_precio integer, p_activo boolean, p_categoria text)
returns void language plpgsql security definer set search_path = ''
as $$
begin
  if p_categoria is null or p_categoria !~ '^[a-z0-9-]{1,60}$' then
    raise exception using message = 'DATOS_INVALIDOS', errcode = 'P0001';
  end if;
  perform public.guardar_producto(p_id, p_nombre, p_precio, p_activo);
  update private.productos set categoria = p_categoria where nombre = btrim(p_nombre);
end;
$$;

create function public.marcar_reserva_ausente_sonqo(p_operacion uuid, p_reserva uuid, p_mesa integer)
returns void language plpgsql security definer set search_path = ''
as $$
declare
  vendedor_id uuid := private.exigir_personal();
  ahora timestamptz := clock_timestamp();
  cita private.reservas;
  huella bytea := extensions.digest(jsonb_build_array(p_reserva, p_mesa)::text, 'sha256');
  previa private.operaciones;
begin
  if p_operacion is null then raise exception using message = 'DATOS_INVALIDOS', errcode = 'P0001'; end if;
  insert into private.operaciones values (p_operacion, vendedor_id::text, 'ausente', huella, null) on conflict (id) do nothing;
  select * into previa from private.operaciones where id = p_operacion for update;
  if previa.titular <> vendedor_id::text or previa.comando <> 'ausente' or previa.huella <> huella then
    raise exception using message = 'OPERACION_REUTILIZADA', errcode = 'P0001';
  end if;
  if previa.resultado is not null then return; end if;
  perform 1 from public.mesas where numero = p_mesa and activa and estado = 'libre' for update;
  if not found then raise exception using message = 'CONFLICTO', errcode = 'P0001'; end if;
  select * into cita from private.reservas where id = p_reserva and mesa = p_mesa and estado = 'confirmada'
    and fecha <= ahora and fecha + interval '1 hour' > ahora;
  if not found then raise exception using message = 'RESERVA_CAMBIO', errcode = 'P0001'; end if;
  update private.reservas set estado = 'cancelada' where id = cita.id;
  update public.mesas set version = version + 1 where numero = p_mesa;
  insert into private.movimientos (vendedor, tipo, mesa, detalle)
    values (vendedor_id, 'reserva_ausente', p_mesa, jsonb_build_object('reserva', cita.id, 'horario', cita.fecha));
  update private.operaciones set resultado = '{}'::jsonb where id = p_operacion;
end;
$$;

revoke all on function public.operar_pos_sonqo(text, uuid, jsonb), public.salon_sonqo(),
  public.guardar_mesa_sonqo(integer, integer, boolean, text),
  public.guardar_producto_sonqo(integer, text, integer, boolean, text),
  public.marcar_reserva_ausente_sonqo(uuid, uuid, integer) from public, anon, authenticated;
grant execute on function public.operar_pos_sonqo(text, uuid, jsonb), public.salon_sonqo(),
  public.guardar_mesa_sonqo(integer, integer, boolean, text),
  public.guardar_producto_sonqo(integer, text, integer, boolean, text),
  public.marcar_reserva_ausente_sonqo(uuid, uuid, integer) to authenticated;
