alter table private.retenciones add column protege_pos boolean not null default false;

create or replace function private.mutar_reserva(
  comando text, operacion uuid, mesa integer, credencial text, datos jsonb
)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
  v_titular text;
  huella bytea;
  previa private.operaciones;
  actual public.mesas;
  retencion private.retenciones;
  ahora timestamptz;
  vencimiento timestamptz;
  reserva uuid;
  respuesta jsonb;
  fecha timestamptz := (datos->>'fecha')::timestamptz;
  personas integer;
  correo text := nullif(btrim(datos->>'correo'), '');
  horario record;
  preliminar boolean := coalesce((datos->>'preliminar')::boolean, false);
  sonqo boolean := coalesce((datos->>'sonqo')::boolean, false);
begin
  if operacion is null or credencial is null or credencial !~ '^[a-f0-9]{64}$' then
    raise exception using message = 'DATOS_INVALIDOS', errcode = 'P0001';
  end if;
  v_titular := encode(extensions.digest(credencial, 'sha256'), 'hex') || ':' || coalesce(auth.uid()::text, 'visitante');
  huella := extensions.digest(jsonb_build_array(mesa, datos - 'sonqo')::text, 'sha256');

  insert into private.operaciones values (operacion, v_titular, comando, huella, null) on conflict (id) do nothing;
  select * into previa from private.operaciones o where o.id = operacion for update;
  if previa.titular <> v_titular or previa.comando <> comando or previa.huella <> huella then
    raise exception using message = 'OPERACION_REUTILIZADA', errcode = 'P0001';
  end if;
  if previa.resultado is not null then return previa.resultado; end if;

  select * into actual from public.mesas m where m.numero = mesa for update;
  if not found then raise exception using message = 'DATOS_INVALIDOS', errcode = 'P0001'; end if;
  ahora := clock_timestamp();
  delete from private.retenciones r where r.mesa = mutar_reserva.mesa and r.vence <= ahora;

  if sonqo and not preliminar and comando in ('retener', 'confirmar') and (
    fecha is null or not isfinite(fecha) or fecha < ahora + interval '1 hour'
    or date_bin('30 minutes', fecha, timestamptz '2000-01-01 00:00:00+00') <> fecha
  ) then
    raise exception using message = 'ANTICIPACION_RESERVA', errcode = 'P0001';
  end if;

  if comando = 'retener' then
    if datos ? 'fecha' and (fecha is null or not isfinite(fecha) or fecha <= ahora) then
      raise exception using message = 'DATOS_INVALIDOS', errcode = 'P0001';
    end if;
    select * into retencion from private.retenciones r
      where r.mesa = mutar_reserva.mesa and r.titular = v_titular;
    if datos ? 'mantener' and not coalesce(retencion.protege_pos, false) then
      raise exception using message = 'RETENCION_VENCIDA', errcode = 'P0001';
    end if;
    if preliminar then
      if not actual.activa or exists (
        select 1 from private.retenciones r where r.mesa = mutar_reserva.mesa
          and r.titular <> v_titular and r.vence > ahora and (r.fecha is null or r.protege_pos)
      ) then
        raise exception using message = 'CONFLICTO', errcode = 'P0001';
      end if;
    else
      select * into horario from private.situacion_mesa_reserva(actual, coalesce(fecha, ahora), ahora,
        case when retencion.protege_pos then v_titular else null end, sonqo);
      if horario.estado <> 'libre' or horario.vence is not null then
        raise exception using message = case when fecha is null then 'CONFLICTO' else 'HORARIO_NO_DISPONIBLE' end, errcode = 'P0001';
      end if;
    end if;
    if fecha is null and not preliminar and actual.version is distinct from (datos->>'version')::integer then
      raise exception using message = 'VERSION_ANTIGUA', errcode = 'P0001';
    end if;
    select ahora + make_interval(secs => c.segundos_retencion) into vencimiento from private.configuracion c;
    if retencion.protege_pos then vencimiento := retencion.vence; end if;
    insert into private.retenciones (mesa, titular, vence, fecha, protege_pos)
      values (mesa, v_titular, vencimiento, fecha, preliminar or coalesce(retencion.protege_pos, false))
      on conflict on constraint retenciones_pkey do update set vence = excluded.vence, fecha = excluded.fecha, protege_pos = excluded.protege_pos;
    update public.mesas m set vence = case when fecha is null then vencimiento when retencion.protege_pos then null else m.vence end, version = m.version + 1
      where m.numero = mesa returning * into actual;
  else
    select * into retencion from private.retenciones r where r.mesa = mutar_reserva.mesa and r.titular = v_titular;
    if not found then raise exception using message = 'RETENCION_VENCIDA', errcode = 'P0001'; end if;
    if comando = 'confirmar' then
      personas := (datos->>'personas')::integer;
      if fecha is null or not isfinite(fecha) or fecha <= ahora or personas is null or personas not between 1 and actual.capacidad
        or (retencion.protege_pos and retencion.fecha is null)
        or (retencion.fecha is not null and retencion.fecha is distinct from fecha)
        or coalesce(length(btrim(datos->>'nombre')), 0) not between 1 and 120
        or (datos ? 'correo' and (correo is null or length(correo) > 254 or correo !~ '^[^@[:space:]]+@[^@[:space:]]+[.][^@[:space:]]+$'))
        or coalesce(btrim(datos->>'telefono'), '') !~ '^[+]?[0-9 ()-]{7,24}$' then
        raise exception using message = 'DATOS_INVALIDOS', errcode = 'P0001';
      end if;
      select * into horario from private.situacion_mesa_reserva(actual, fecha, ahora, v_titular, sonqo);
      if horario.estado <> 'libre' or horario.vence is not null then
        raise exception using message = 'HORARIO_NO_DISPONIBLE', errcode = 'P0001';
      end if;
      insert into private.reservas (mesa, nombre, telefono, fecha, personas, correo)
      values (mesa, btrim(datos->>'nombre'), btrim(datos->>'telefono'), fecha, personas, correo) returning id into reserva;
    elsif comando <> 'cancelar' then
      raise exception using message = 'DATOS_INVALIDOS', errcode = 'P0001';
    end if;
    delete from private.retenciones r where r.mesa = mutar_reserva.mesa and r.titular = v_titular;
    update public.mesas m set vence = case when retencion.fecha is null then null else m.vence end, version = m.version + 1
      where m.numero = mesa returning * into actual;
  end if;

  respuesta := jsonb_build_object('mesa', to_jsonb(actual), 'ahora', ahora, 'reserva', reserva, 'vence', vencimiento);
  update private.operaciones o set resultado = respuesta where o.id = operacion;
  return respuesta;
end;
$$;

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
          (r.protege_pos or r.fecha is null or (r.fecha < v_ahora + interval '1 hour' and r.fecha + interval '1 hour' > v_ahora))) then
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
         'items', (select coalesce(sum(l.cantidad), 0) from private.lineas_pedido l where l.pedido = p.id))
         order by v.fecha desc), '[]'::jsonb)
      from private.ventas v join private.pedidos p on p.id = v.pedido
      where p.vendedor = vendedor_id and v.fecha >= inicio_dia and v.fecha < fin_dia)
  );
end;
$$;

create function public.turnos_mesa_sonqo(p_mesa integer, p_turnos timestamptz[], p_credencial text)
returns timestamptz[] language sql stable security definer set search_path = ''
as $$
  select coalesce(array_agg(t.turno order by t.turno), '{}'::timestamptz[])
  from public.mesas m
  cross join lateral (select distinct turno from unnest(p_turnos[1:48]) as c(turno)) t
  cross join lateral private.situacion_mesa_reserva(m, t.turno, statement_timestamp(), encode(extensions.digest(p_credencial, 'sha256'), 'hex') || ':' || coalesce(auth.uid()::text, 'visitante'), true) h
  where m.numero = p_mesa and m.activa and t.turno >= statement_timestamp() + interval '1 hour'
    and t.turno < statement_timestamp() + interval '8 days'
    and h.estado = 'libre' and h.vence is null;
$$;

create function public.elegir_mesa_sonqo(p_operacion uuid, p_mesa integer, p_credencial text)
returns jsonb language sql security definer set search_path = ''
as $$
  select private.mutar_reserva('retener', p_operacion, p_mesa, p_credencial,
    '{"sonqo":true,"preliminar":true}'::jsonb);
$$;

create function public.fijar_turno_sonqo(p_operacion uuid, p_mesa integer, p_fecha timestamptz, p_credencial text)
returns jsonb language sql security definer set search_path = ''
as $$
  select private.mutar_reserva('retener', p_operacion, p_mesa, p_credencial,
    jsonb_build_object('fecha', p_fecha, 'sonqo', true, 'mantener', true));
$$;

revoke all on function public.elegir_mesa_sonqo(uuid, integer, text),
  public.fijar_turno_sonqo(uuid, integer, timestamptz, text),
  public.turnos_mesa_sonqo(integer, timestamptz[], text) from public;
grant execute on function public.elegir_mesa_sonqo(uuid, integer, text),
  public.fijar_turno_sonqo(uuid, integer, timestamptz, text),
  public.turnos_mesa_sonqo(integer, timestamptz[], text) to anon, authenticated;
