alter table private.retenciones drop constraint retenciones_pkey;
alter table private.retenciones add column fecha timestamptz;
alter table private.retenciones add primary key (mesa, titular);

drop index private.reserva_confirmada;
create index reservas_confirmadas_por_mesa on private.reservas (mesa, fecha) where estado = 'confirmada';

alter table private.pedidos add column abierto_en timestamptz not null default clock_timestamp();

-- El estado almacenado solo representa la operación física. Las reservas se proyectan por horario.
update public.mesas set estado = 'libre', version = version + 1 where estado = 'reservada';

create function private.situacion_mesa(
  p_mesa public.mesas, p_inicio timestamptz, p_ahora timestamptz, p_excluir_titular text default null
)
returns table (estado text, vence timestamptz)
language sql stable set search_path = ''
as $$
  with retencion as (
    select max(r.vence) as vence from private.retenciones r
    where r.mesa = (p_mesa).numero and r.vence > p_ahora and r.titular is distinct from p_excluir_titular
      and (case when p_inicio is null then r.fecha is null
        else coalesce(r.fecha, p_ahora) < p_inicio + interval '1 hour'
          and coalesce(r.fecha, p_ahora) + interval '1 hour' > p_inicio end)
  ), pedido as (
    select coalesce(r.fecha, p.abierto_en) + interval '1 hour' as fin
    from private.pedidos p left join private.reservas r on r.id = p.reserva
    where p.mesa = (p_mesa).numero and p.estado in ('abierto', 'por_pagar')
  )
  select case
    when (p_mesa).estado in ('ocupada', 'por_pagar') and (
      p_inicio is null or p_inicio < coalesce(
        (select case when pedido.fin > p_ahora then pedido.fin else p_ahora + interval '1 hour' end from pedido),
        p_ahora + interval '1 hour')
    ) then (p_mesa).estado
    when exists (
      select 1 from private.reservas r where r.mesa = (p_mesa).numero and r.estado = 'confirmada'
        and r.fecha + interval '1 hour' > coalesce(p_inicio, p_ahora)
        and (case when p_inicio is null then r.fecha <= p_ahora else r.fecha < p_inicio + interval '1 hour' end)
    ) then 'reservada'
    else 'libre'
  end, retencion.vence
  from retencion;
$$;

create function public.obtener_plano_horario(p_fecha timestamptz default null)
returns jsonb language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object('ahora', statement_timestamp(), 'mesas',
    coalesce(jsonb_agg(to_jsonb(m) || jsonb_build_object('estado', h.estado, 'vence', h.vence) order by m.numero), '[]'::jsonb))
  from public.mesas m cross join lateral private.situacion_mesa(m, p_fecha, statement_timestamp()) h;
$$;

create or replace function public.obtener_plano()
returns jsonb language sql stable set search_path = ''
as $$ select public.obtener_plano_horario(null); $$;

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
  horario record;
begin
  if operacion is null or credencial is null or credencial !~ '^[a-f0-9]{64}$' then
    raise exception using message = 'DATOS_INVALIDOS', errcode = 'P0001';
  end if;
  v_titular := encode(extensions.digest(credencial, 'sha256'), 'hex') || ':' || coalesce(auth.uid()::text, 'visitante');
  huella := extensions.digest(jsonb_build_array(mesa, datos)::text, 'sha256');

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

  if comando = 'retener' then
    if datos ? 'fecha' and (fecha is null or not isfinite(fecha) or fecha <= ahora) then
      raise exception using message = 'DATOS_INVALIDOS', errcode = 'P0001';
    end if;
    select * into horario from private.situacion_mesa(actual, coalesce(fecha, ahora), ahora);
    if horario.estado <> 'libre' or horario.vence is not null then
      raise exception using message = case when fecha is null then 'CONFLICTO' else 'HORARIO_NO_DISPONIBLE' end, errcode = 'P0001';
    end if;
    if fecha is null and actual.version is distinct from (datos->>'version')::integer then
      raise exception using message = 'VERSION_ANTIGUA', errcode = 'P0001';
    end if;
    select ahora + make_interval(secs => c.segundos_retencion) into vencimiento from private.configuracion c;
    insert into private.retenciones (mesa, titular, vence, fecha) values (mesa, v_titular, vencimiento, fecha)
      on conflict on constraint retenciones_pkey do update set vence = excluded.vence, fecha = excluded.fecha;
    update public.mesas m set vence = case when fecha is null then vencimiento else m.vence end, version = m.version + 1
      where m.numero = mesa returning * into actual;
  else
    select * into retencion from private.retenciones r where r.mesa = mutar_reserva.mesa and r.titular = v_titular;
    if not found then raise exception using message = 'RETENCION_VENCIDA', errcode = 'P0001'; end if;
    if comando = 'confirmar' then
      personas := (datos->>'personas')::integer;
      if fecha is null or not isfinite(fecha) or fecha <= ahora or personas is null or personas not between 1 and actual.capacidad
        or (retencion.fecha is not null and retencion.fecha is distinct from fecha)
        or coalesce(length(btrim(datos->>'nombre')), 0) not between 1 and 120
        or coalesce(btrim(datos->>'telefono'), '') !~ '^[+]?[0-9 ()-]{7,24}$' then
        raise exception using message = 'DATOS_INVALIDOS', errcode = 'P0001';
      end if;
      select * into horario from private.situacion_mesa(actual, fecha, ahora, v_titular);
      if horario.estado <> 'libre' or horario.vence is not null then
        raise exception using message = 'HORARIO_NO_DISPONIBLE', errcode = 'P0001';
      end if;
      insert into private.reservas (mesa, nombre, telefono, fecha, personas)
      values (mesa, btrim(datos->>'nombre'), btrim(datos->>'telefono'), fecha, personas) returning id into reserva;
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

create function public.retener_mesa_horario(p_operacion uuid, p_mesa integer, p_fecha timestamptz, p_credencial text)
returns jsonb language sql security definer set search_path = ''
as $$ select private.mutar_reserva('retener', p_operacion, p_mesa, p_credencial, jsonb_build_object('fecha', p_fecha)); $$;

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
    if v_mesa.version is distinct from v_version then raise exception using message = 'VERSION_ANTIGUA', errcode = 'P0001'; end if;
    if v_mesa.estado <> 'libre' then raise exception using message = 'CONFLICTO', errcode = 'P0001'; end if;
    v_ahora := clock_timestamp();
    if p_datos->>'reserva' is not null then
      select * into v_reserva from private.reservas where mesa = v_numero and estado = 'confirmada'
        and id = (p_datos->>'reserva')::uuid and fecha <= v_ahora and fecha + interval '1 hour' > v_ahora for update;
      if not found then raise exception using message = 'HORARIO_NO_DISPONIBLE', errcode = 'P0001'; end if;
      update private.reservas set estado = 'atendida' where id = v_reserva.id;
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
    insert into private.pedidos (mesa, reserva) values (v_numero, v_reserva.id) returning id into v_id;
    update public.mesas set estado = 'ocupada', vence = null, version = version + 1 where numero = v_numero;
  else
    select * into v_pedido from private.pedidos where id = v_id for update;
    if v_pedido.version is distinct from v_version then raise exception using message = 'VERSION_ANTIGUA', errcode = 'P0001'; end if;

    if p_comando = 'ajustar' and v_pedido.estado = 'abierto' then
      select * into v_producto from private.productos where id = (p_datos->>'producto')::integer;
      if not found or v_cantidad is null or v_cantidad < 0 or (v_cantidad > 0 and not v_producto.activo) then
        raise exception using message = 'DATOS_INVALIDOS', errcode = 'P0001';
      end if;
      if v_cantidad = 0 then
        delete from private.lineas_pedido where pedido = v_id and producto = v_producto.id;
      else
        insert into private.lineas_pedido values (v_id, v_producto.id, v_cantidad, v_producto.precio)
          on conflict (pedido, producto) do update set cantidad = excluded.cantidad;
      end if;
      update private.pedidos set version = version + 1 where id = v_id;
    elsif p_comando = 'pedir' and v_pedido.estado = 'abierto' then
      update private.pedidos set version = version + 1, estado = 'por_pagar',
        importe = (private.detalle_pedido(v_id)->>'total')::bigint where id = v_id;
      update public.mesas set version = version + 1, estado = 'por_pagar' where numero = v_numero;
    elsif p_comando = 'cerrar' and v_pedido.estado = 'por_pagar' then
      insert into private.ventas (pedido, total, moneda)
        select v_id, v_pedido.importe, moneda from private.configuracion;
      update private.pedidos set version = version + 1, estado = 'cerrado' where id = v_id;
      update public.mesas set version = version + 1, estado = 'libre' where numero = v_numero;
    else
      raise exception using message = 'CONFLICTO', errcode = 'P0001';
    end if;
  end if;
  v_resultado := private.detalle_pedido(v_id);
  update private.operaciones set resultado = v_resultado where id = p_operacion;
  return v_resultado;
end;
$$;

create or replace function public.reserva_vigente(p_mesa integer)
returns uuid language plpgsql stable security definer set search_path = ''
as $$
begin
  perform private.exigir_personal();
  return (select id from private.reservas where mesa = p_mesa and estado = 'confirmada'
    and fecha <= statement_timestamp() and fecha + interval '1 hour' > statement_timestamp());
end;
$$;

revoke all on function private.situacion_mesa(public.mesas, timestamptz, timestamptz, text) from public, anon, authenticated;
revoke all on function public.obtener_plano_horario(timestamptz), public.retener_mesa_horario(uuid, integer, timestamptz, text) from public, anon, authenticated;
grant execute on function public.obtener_plano_horario(timestamptz), public.retener_mesa_horario(uuid, integer, timestamptz, text) to anon, authenticated;
