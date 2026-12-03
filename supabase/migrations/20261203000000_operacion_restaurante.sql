alter table private.personal add column nombre text;
update private.personal p set nombre = coalesce(
  (select nullif(u.raw_user_meta_data->>'nombre', '') from auth.users u where u.id = p.id), 'Vendedor');
alter table private.personal alter column nombre set default 'Vendedor', alter column nombre set not null;

alter table private.pedidos add column vendedor uuid references private.personal(id) on delete set null;
update private.pedidos p set vendedor = s.id
from private.operaciones o join private.personal s on s.id::text = o.titular
where o.comando = 'abrir' and o.resultado->>'id' = p.id::text;
create index pedidos_por_vendedor on private.pedidos(vendedor, estado);

alter table private.reservas drop constraint reservas_estado_check;
alter table private.reservas add constraint reservas_estado_check check (estado in ('confirmada', 'atendida', 'cancelada'));
alter table public.mesas add column activa boolean not null default true;

create table private.movimientos (
  id bigint generated always as identity primary key,
  fecha timestamptz not null default clock_timestamp(),
  vendedor uuid references private.personal(id) on delete set null,
  tipo text not null,
  mesa integer references public.mesas,
  pedido uuid references private.pedidos,
  detalle jsonb not null default '{}'::jsonb
);
create index movimientos_por_vendedor on private.movimientos(vendedor, id desc);

create or replace function private.situacion_mesa(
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
    when not (p_mesa).activa then 'inactiva'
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

create or replace function public.obtener_plano_horario(p_fecha timestamptz default null)
returns jsonb language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object('ahora', statement_timestamp(), 'mesas',
    coalesce(jsonb_agg(to_jsonb(m) || jsonb_build_object('estado', h.estado, 'vence', h.vence) order by m.numero), '[]'::jsonb))
  from public.mesas m cross join lateral private.situacion_mesa(m, p_fecha, statement_timestamp()) h
  where m.activa;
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
    insert into private.pedidos (mesa, reserva, vendedor) values (v_numero, v_reserva.id, v_titular::uuid) returning id into v_id;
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

create function public.abrir_pedido(p_operacion uuid, p_mesa integer, p_atender uuid default null, p_forzar uuid default null)
returns jsonb language plpgsql security definer set search_path = ''
as $$
begin
  if p_atender is not null and p_forzar is not null then
    raise exception using message = 'DATOS_INVALIDOS', errcode = 'P0001';
  end if;
  return private.mutar_venta('abrir', p_operacion,
    jsonb_strip_nulls(jsonb_build_object('directo', true, 'mesa', p_mesa, 'reserva', p_atender, 'forzar', p_forzar)));
end;
$$;

create function public.panel_vendedor()
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
declare
  vendedor_id uuid := private.exigir_personal();
  ahora timestamptz := statement_timestamp();
  inicio_dia timestamptz;
  fin_dia timestamptz;
begin
  select date_trunc('day', ahora at time zone c.zona) at time zone c.zona,
    (date_trunc('day', ahora at time zone c.zona) + interval '1 day') at time zone c.zona
    into inicio_dia, fin_dia from private.configuracion c;
  return jsonb_build_object(
    'vendedor', (select p.nombre from private.personal p where p.id = vendedor_id),
    'disponibles', (select count(*) from public.mesas m where m.activa and m.estado = 'libre'
      and not exists (select 1 from private.reservas r where r.mesa = m.numero and r.estado = 'confirmada'
        and r.fecha <= ahora + interval '30 minutes' and r.fecha + interval '1 hour' > ahora)
      and not exists (select 1 from private.retenciones r where r.mesa = m.numero and r.vence > ahora
        and (r.fecha is null or (r.fecha < ahora + interval '1 hour' and r.fecha + interval '1 hour' > ahora)))),
    'total_hoy', (select coalesce(sum(v.total), 0) from private.ventas v join private.pedidos p on p.id = v.pedido
      where p.vendedor = vendedor_id and v.fecha >= inicio_dia and v.fecha < fin_dia),
    'pedidos', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'mesa', p.mesa, 'estado', p.estado,
      'total', private.detalle_pedido(p.id)->'total', 'abierto_en', p.abierto_en)
      order by p.abierto_en desc), '[]'::jsonb)
      from private.pedidos p where p.vendedor = vendedor_id and p.estado in ('abierto', 'por_pagar')),
    'proximas', (select coalesce(jsonb_object_agg(r.mesa, jsonb_build_object('id', r.id, 'fecha', r.fecha)), '{}'::jsonb)
      from (select distinct on (mesa) id, mesa, fecha from private.reservas
        where estado = 'confirmada' and fecha <= ahora + interval '30 minutes'
          and fecha + interval '1 hour' > ahora order by mesa, fecha) r),
    'mesas', (select coalesce(jsonb_agg(jsonb_build_object('numero', m.numero, 'capacidad', m.capacidad,
      'activa', m.activa, 'estado', m.estado) order by m.numero), '[]'::jsonb) from public.mesas m),
    'productos', (select coalesce(jsonb_agg(to_jsonb(p) order by p.nombre), '[]'::jsonb) from private.productos p),
    'historial', (select coalesce(jsonb_agg(to_jsonb(h) order by h.fecha desc), '[]'::jsonb) from (
      select m.id::text, m.fecha, m.mesa, m.tipo, m.detalle from private.movimientos m where m.vendedor = vendedor_id
      union all
      select v.id::text, v.fecha, p.mesa, 'cerrar', jsonb_build_object('total', v.total)
      from private.ventas v join private.pedidos p on p.id = v.pedido where p.vendedor = vendedor_id
        and not exists (select 1 from private.movimientos m where m.pedido = p.id and m.tipo = 'cerrar')
      order by fecha desc limit 50
    ) h)
  );
end;
$$;

create or replace function public.consultar_pedido(p_pedido uuid default null, p_mesa integer default null)
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
declare
  vendedor_id uuid := private.exigir_personal();
begin
  return private.detalle_pedido((select p.id from private.pedidos p
    where (p.vendedor = vendedor_id or p.vendedor is null)
      and ((p_pedido is not null and p.id = p_pedido)
        or (p_pedido is null and p.mesa = p_mesa and p.estado in ('abierto', 'por_pagar')))
    limit 1));
end;
$$;

create function public.guardar_producto(p_id integer, p_nombre text, p_precio integer, p_activo boolean)
returns void language plpgsql security definer set search_path = ''
as $$
declare
  vendedor uuid := private.exigir_personal();
  nombre_limpio text := btrim(p_nombre);
  producto_id integer := p_id;
begin
  if nombre_limpio is null or length(nombre_limpio) not between 1 and 120 or p_precio is null
    or p_precio < 0 or p_activo is null then
    raise exception using message = 'DATOS_INVALIDOS', errcode = 'P0001';
  end if;
  if producto_id is null then
    insert into private.productos (nombre, precio, activo) values (nombre_limpio, p_precio, p_activo) returning id into producto_id;
  else
    update private.productos set nombre = nombre_limpio, precio = p_precio, activo = p_activo where id = producto_id;
    if not found then raise exception using message = 'DATOS_INVALIDOS', errcode = 'P0001'; end if;
  end if;
  insert into private.movimientos (vendedor, tipo, detalle) values (vendedor, 'producto',
    jsonb_build_object('nombre', nombre_limpio, 'id', producto_id, 'precio', p_precio, 'activo', p_activo));
exception when unique_violation then
  raise exception using message = 'PRODUCTO_DUPLICADO', errcode = 'P0001';
end;
$$;

create function public.guardar_mesa(p_numero integer, p_capacidad integer, p_activa boolean)
returns void language plpgsql security definer set search_path = ''
as $$
declare
  vendedor uuid := private.exigir_personal();
  mesa_actual public.mesas;
  fila integer;
  ahora timestamptz := clock_timestamp();
begin
  if p_numero is null or p_numero <= 0 or p_capacidad is null or p_capacidad <= 0 or p_activa is null then
    raise exception using message = 'DATOS_INVALIDOS', errcode = 'P0001';
  end if;
  perform pg_advisory_xact_lock(65147, 1);
  select * into mesa_actual from public.mesas where numero = p_numero for update;
  if found then
    if mesa_actual.estado <> 'libre' or (not p_activa and exists (
        select 1 from private.reservas r where r.mesa = p_numero and r.estado = 'confirmada' and r.fecha + interval '1 hour' > ahora))
      or exists (select 1 from private.reservas r where r.mesa = p_numero and r.estado = 'confirmada'
        and r.fecha + interval '1 hour' > ahora and r.personas > p_capacidad)
      or exists (select 1 from private.retenciones r where r.mesa = p_numero and r.vence > ahora) then
      raise exception using message = 'MESA_EN_USO', errcode = 'P0001';
    end if;
    update public.mesas set capacidad = p_capacidad, activa = p_activa, version = version + 1 where numero = p_numero;
  else
    select coalesce(max(y), 0) + 1 into fila from public.mesas;
    insert into public.mesas(numero, capacidad, activa, x, y) values(p_numero, p_capacidad, p_activa, 1, fila);
  end if;
  insert into private.movimientos (vendedor, tipo, mesa, detalle) values (vendedor, 'mesa', p_numero,
    jsonb_build_object('capacidad', p_capacidad, 'activa', p_activa));
end;
$$;

revoke all on function public.abrir_pedido(uuid, integer, uuid, uuid), public.panel_vendedor(),
  public.guardar_producto(integer, text, integer, boolean), public.guardar_mesa(integer, integer, boolean)
  from public, anon, authenticated;
grant execute on function public.abrir_pedido(uuid, integer, uuid, uuid), public.panel_vendedor(),
  public.guardar_producto(integer, text, integer, boolean), public.guardar_mesa(integer, integer, boolean) to authenticated;
