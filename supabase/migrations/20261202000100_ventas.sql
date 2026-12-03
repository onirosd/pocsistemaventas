create table private.productos (
  id integer generated always as identity primary key,
  nombre text not null unique,
  precio integer not null check (precio >= 0),
  activo boolean not null default true
);
create table private.pedidos (
  id uuid primary key default gen_random_uuid(),
  mesa integer not null references public.mesas,
  reserva uuid unique references private.reservas,
  estado text not null default 'abierto' check (estado in ('abierto', 'por_pagar', 'cerrado')),
  version integer not null default 0,
  importe bigint
);
create unique index pedido_vigente on private.pedidos(mesa) where estado in ('abierto', 'por_pagar');
create table private.lineas_pedido (
  pedido uuid not null references private.pedidos,
  producto integer not null references private.productos,
  cantidad integer not null check (cantidad > 0),
  precio integer not null,
  primary key (pedido, producto)
);
create table private.ventas (
  id uuid primary key default gen_random_uuid(),
  pedido uuid not null unique references private.pedidos,
  total bigint not null,
  moneda text not null,
  fecha timestamptz not null default clock_timestamp()
);

create function private.exigir_personal() returns uuid language plpgsql stable set search_path = ''
as $$
begin
  if not exists (select 1 from private.personal where id = auth.uid()) then
    raise exception using message = 'ACCESO_DENEGADO', errcode = '42501';
  end if;
  return auth.uid();
end;
$$;

create function private.detalle_pedido(p_id uuid)
returns jsonb language sql stable set search_path = ''
as $$
  select to_jsonb(p) || jsonb_build_object(
    'total', coalesce(p.importe, d.total, 0), 'lineas', coalesce(d.lineas, '[]'::jsonb),
    'venta', (select v.id from private.ventas v where v.pedido = p.id))
  from private.pedidos p
  cross join lateral (
    select sum(l.precio::bigint * l.cantidad) as total,
      jsonb_agg(to_jsonb(l) || jsonb_build_object('nombre', pr.nombre) order by l.producto) as lineas
    from private.lineas_pedido l join private.productos pr on pr.id = l.producto where l.pedido = p.id
  ) d where p.id = p_id;
$$;

create function private.mutar_venta(p_comando text, p_operacion uuid, p_datos jsonb)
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
    if v_mesa.estado = 'reservada' then
      select * into v_reserva from private.reservas where mesa = v_numero and estado = 'confirmada'
        and id = (p_datos->>'reserva')::uuid for update;
      if not found then raise exception using message = 'CONFLICTO', errcode = 'P0001'; end if;
      update private.reservas set estado = 'atendida' where id = v_reserva.id;
    elsif v_mesa.estado = 'libre' then
      if not exists (select 1 from private.retenciones r where r.mesa = v_numero and r.vence > clock_timestamp()
        and r.titular = encode(extensions.digest(p_datos->>'credencial', 'sha256'), 'hex') || ':' || v_titular) then
        raise exception using message = 'RETENCION_VENCIDA', errcode = 'P0001';
      end if;
      delete from private.retenciones where mesa = v_numero;
    else
      raise exception using message = 'CONFLICTO', errcode = 'P0001';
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

create function public.abrir_mesa(
  p_operacion uuid, p_mesa integer, p_version integer, p_credencial text default null, p_reserva uuid default null
) returns jsonb language sql security definer set search_path = ''
as $$ select private.mutar_venta('abrir', p_operacion,
  jsonb_build_object('mesa', p_mesa, 'version', p_version, 'credencial', p_credencial, 'reserva', p_reserva)); $$;

create function public.ajustar_linea(p_operacion uuid, p_pedido uuid, p_version integer, p_producto integer, p_cantidad integer)
returns jsonb language sql security definer set search_path = ''
as $$ select private.mutar_venta('ajustar', p_operacion,
  jsonb_build_object('pedido', p_pedido, 'version', p_version, 'producto', p_producto, 'cantidad', p_cantidad)); $$;

create function public.pedir_cuenta(p_operacion uuid, p_pedido uuid, p_version integer)
returns jsonb language sql security definer set search_path = ''
as $$ select private.mutar_venta('pedir', p_operacion, jsonb_build_object('pedido', p_pedido, 'version', p_version)); $$;

create function public.cerrar_cuenta(p_operacion uuid, p_pedido uuid, p_version integer)
returns jsonb language sql security definer set search_path = ''
as $$ select private.mutar_venta('cerrar', p_operacion, jsonb_build_object('pedido', p_pedido, 'version', p_version)); $$;

create function public.consultar_pedido(p_pedido uuid default null, p_mesa integer default null)
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
begin
  perform private.exigir_personal();
  return private.detalle_pedido(coalesce(p_pedido,
    (select id from private.pedidos where mesa = p_mesa and estado in ('abierto', 'por_pagar'))));
end;
$$;

create function public.catalogo_productos()
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
begin
  perform private.exigir_personal();
  return (select coalesce(jsonb_agg(to_jsonb(p) order by id), '[]'::jsonb) from private.productos p where activo);
end;
$$;

create function public.reserva_vigente(p_mesa integer)
returns uuid language plpgsql stable security definer set search_path = ''
as $$
begin
  perform private.exigir_personal();
  return (select id from private.reservas where mesa = p_mesa and estado = 'confirmada');
end;
$$;

revoke all on all functions in schema private from public, anon, authenticated;
revoke execute on function public.abrir_mesa(uuid, integer, integer, text, uuid),
  public.ajustar_linea(uuid, uuid, integer, integer, integer), public.pedir_cuenta(uuid, uuid, integer),
  public.cerrar_cuenta(uuid, uuid, integer), public.consultar_pedido(uuid, integer), public.catalogo_productos(),
  public.reserva_vigente(integer) from public, anon, authenticated;
grant execute on function public.abrir_mesa(uuid, integer, integer, text, uuid),
  public.ajustar_linea(uuid, uuid, integer, integer, integer), public.pedir_cuenta(uuid, uuid, integer),
  public.cerrar_cuenta(uuid, uuid, integer), public.consultar_pedido(uuid, integer), public.catalogo_productos(),
  public.reserva_vigente(integer) to authenticated;
