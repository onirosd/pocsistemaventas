create schema if not exists private;
create extension if not exists pgcrypto with schema extensions;

create table public.mesas (
  numero integer primary key,
  capacidad integer not null check (capacidad > 0),
  x integer not null check (x > 0),
  y integer not null check (y > 0),
  estado text not null default 'libre' check (estado in ('libre', 'reservada', 'ocupada', 'por_pagar')),
  version integer not null default 0,
  vence timestamptz,
  unique (x, y)
);

create table private.configuracion (
  singleton boolean primary key default true check (singleton),
  segundos_retencion integer not null check (segundos_retencion > 0),
  zona text not null,
  moneda text not null
);
insert into private.configuracion values (true, 120, 'America/Lima', 'PEN');

create table private.personal (id uuid primary key references auth.users on delete cascade);
create table private.retenciones (
  mesa integer primary key references public.mesas,
  titular text not null,
  vence timestamptz not null
);
create table private.reservas (
  id uuid primary key default gen_random_uuid(),
  mesa integer not null references public.mesas,
  nombre text not null,
  telefono text not null,
  fecha timestamptz not null,
  personas integer not null check (personas > 0),
  estado text not null default 'confirmada' check (estado in ('confirmada', 'atendida'))
);
create unique index reserva_confirmada on private.reservas (mesa) where estado = 'confirmada';

create table private.operaciones (
  id uuid primary key,
  titular text not null,
  comando text not null,
  huella bytea not null,
  resultado jsonb
);

alter table public.mesas enable row level security;
revoke all on public.mesas from public, anon, authenticated;
grant select on public.mesas to anon, authenticated;
create policy plano_publico on public.mesas for select to anon, authenticated using (true);
alter publication supabase_realtime add table public.mesas;

create function public.obtener_plano()
returns jsonb language sql stable set search_path = ''
as $$
  select jsonb_build_object('ahora', statement_timestamp(), 'mesas',
    coalesce(jsonb_agg(to_jsonb(m) order by m.numero), '[]'::jsonb))
  from public.mesas m;
$$;

create function private.mutar_reserva(
  comando text, operacion uuid, mesa integer, credencial text, datos jsonb
)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
  titular text;
  huella bytea;
  previa private.operaciones;
  actual public.mesas;
  retencion private.retenciones;
  ahora timestamptz;
  vencimiento timestamptz;
  reserva uuid;
  respuesta jsonb;
  fecha timestamptz;
  personas integer;
begin
  if operacion is null or credencial is null or credencial !~ '^[a-f0-9]{64}$' then
    raise exception using message = 'DATOS_INVALIDOS', errcode = 'P0001';
  end if;
  titular := encode(extensions.digest(credencial, 'sha256'), 'hex') || ':' || coalesce(auth.uid()::text, 'visitante');
  huella := extensions.digest(jsonb_build_array(mesa, datos)::text, 'sha256');

  insert into private.operaciones values (operacion, titular, comando, huella, null)
  on conflict (id) do nothing;
  select * into previa from private.operaciones o where o.id = operacion for update;
  if previa.titular <> titular or previa.comando <> comando or previa.huella <> huella then
    raise exception using message = 'OPERACION_REUTILIZADA', errcode = 'P0001';
  end if;
  if previa.resultado is not null then return previa.resultado; end if;

  select * into actual from public.mesas m where m.numero = mesa for update;
  if not found then raise exception using message = 'DATOS_INVALIDOS', errcode = 'P0001'; end if;
  ahora := clock_timestamp();
  select * into retencion from private.retenciones r where r.mesa = mutar_reserva.mesa;

  if comando = 'retener' then
    if actual.estado <> 'libre' or retencion.vence > ahora then
      raise exception using message = 'CONFLICTO', errcode = 'P0001';
    end if;
    if actual.version is distinct from (datos->>'version')::integer then
      raise exception using message = 'VERSION_ANTIGUA', errcode = 'P0001';
    end if;
    select ahora + make_interval(secs => c.segundos_retencion) into vencimiento from private.configuracion c;
    insert into private.retenciones values (mesa, titular, vencimiento)
    on conflict on constraint retenciones_pkey do update set titular = excluded.titular, vence = excluded.vence;
    update public.mesas m set vence = vencimiento, version = m.version + 1
      where m.numero = mesa returning * into actual;
  else
    if retencion.titular is distinct from titular or retencion.vence <= ahora or actual.estado <> 'libre' then
      raise exception using message = 'RETENCION_VENCIDA', errcode = 'P0001';
    end if;
    if comando = 'confirmar' then
      fecha := (datos->>'fecha')::timestamptz;
      personas := (datos->>'personas')::integer;
      if fecha is null or not isfinite(fecha) or fecha <= ahora or personas is null or personas not between 1 and actual.capacidad
        or coalesce(length(btrim(datos->>'nombre')), 0) not between 1 and 120
        or coalesce(btrim(datos->>'telefono'), '') !~ '^[+]?[0-9 ()-]{7,24}$' then
        raise exception using message = 'DATOS_INVALIDOS', errcode = 'P0001';
      end if;
      insert into private.reservas (mesa, nombre, telefono, fecha, personas)
      values (mesa, btrim(datos->>'nombre'), btrim(datos->>'telefono'), fecha, personas) returning id into reserva;
    elsif comando <> 'cancelar' then
      raise exception using message = 'DATOS_INVALIDOS', errcode = 'P0001';
    end if;
    delete from private.retenciones r where r.mesa = mutar_reserva.mesa;
    update public.mesas m
      set vence = null, version = m.version + 1, estado = case when reserva is null then 'libre' else 'reservada' end
      where m.numero = mesa returning * into actual;
  end if;

  respuesta := jsonb_build_object('mesa', to_jsonb(actual), 'ahora', ahora, 'reserva', reserva);
  update private.operaciones o set resultado = respuesta where o.id = operacion;
  return respuesta;
end;
$$;

revoke all on function private.mutar_reserva(text, uuid, integer, text, jsonb) from public;

create function public.retener_mesa(p_operacion uuid, p_mesa integer, p_version integer, p_credencial text)
returns jsonb language sql security definer set search_path = ''
as $$ select private.mutar_reserva('retener', p_operacion, p_mesa, p_credencial, jsonb_build_object('version', p_version)); $$;

create function public.cancelar_retencion(p_operacion uuid, p_mesa integer, p_credencial text)
returns jsonb language sql security definer set search_path = ''
as $$ select private.mutar_reserva('cancelar', p_operacion, p_mesa, p_credencial, '{}'::jsonb); $$;

create function public.confirmar_reserva(
  p_operacion uuid, p_mesa integer, p_credencial text, p_nombre text, p_telefono text, p_fecha timestamptz, p_personas integer
)
returns jsonb language sql security definer set search_path = ''
as $$
  select private.mutar_reserva('confirmar', p_operacion, p_mesa, p_credencial,
    jsonb_build_object('nombre', p_nombre, 'telefono', p_telefono, 'fecha', p_fecha, 'personas', p_personas));
$$;

create function public.listar_reservas_dia(p_dia date)
returns setof private.reservas language plpgsql stable security definer set search_path = ''
as $$
begin
  if not exists (select 1 from private.personal where id = auth.uid()) then
    raise exception using message = 'ACCESO_DENEGADO', errcode = '42501';
  end if;
  return query select r.* from private.reservas r cross join private.configuracion c
    where r.fecha >= p_dia::timestamp at time zone c.zona
      and r.fecha < (p_dia + 1)::timestamp at time zone c.zona
    order by r.fecha;
end;
$$;

revoke execute on function public.obtener_plano(), public.retener_mesa(uuid, integer, integer, text),
  public.cancelar_retencion(uuid, integer, text), public.confirmar_reserva(uuid, integer, text, text, text, timestamptz, integer),
  public.listar_reservas_dia(date) from public, anon, authenticated;
grant execute on function public.obtener_plano(), public.retener_mesa(uuid, integer, integer, text),
  public.cancelar_retencion(uuid, integer, text), public.confirmar_reserva(uuid, integer, text, text, text, timestamptz, integer)
  to anon, authenticated;
grant execute on function public.listar_reservas_dia(date) to authenticated;
