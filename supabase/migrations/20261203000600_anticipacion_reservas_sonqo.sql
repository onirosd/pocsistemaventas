create function private.situacion_mesa_reserva(
  p_mesa public.mesas, p_inicio timestamptz, p_ahora timestamptz, p_titular text, p_sonqo boolean
)
returns table (estado text, vence timestamptz)
language sql stable set search_path = ''
as $$
  select case
    when p_sonqo and h.estado = 'libre' and (p_mesa).estado in ('ocupada', 'por_pagar')
      and p_inicio at time zone 'Europe/Madrid' < date_trunc('day', p_ahora at time zone 'Europe/Madrid') + interval '1 day'
      and p_inicio < p_ahora + interval '90 minutes'
    then (p_mesa).estado
    else h.estado
  end, h.vence
  from private.situacion_mesa(p_mesa, p_inicio, p_ahora, p_titular) h;
$$;

create function public.obtener_plano_sonqo(p_fecha timestamptz default null)
returns jsonb language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object('ahora', statement_timestamp(), 'mesas',
    coalesce(jsonb_agg(to_jsonb(m) || jsonb_build_object('estado', h.estado, 'vence', h.vence)
      order by m.numero), '[]'::jsonb))
  from public.mesas m
  cross join lateral private.situacion_mesa_reserva(m, p_fecha, statement_timestamp(), null, true) h
  where m.activa;
$$;

create function public.retener_mesa_sonqo(p_operacion uuid, p_mesa integer, p_fecha timestamptz, p_credencial text)
returns jsonb language sql security definer set search_path = ''
as $$
  select private.mutar_reserva('retener', p_operacion, p_mesa, p_credencial,
    jsonb_build_object('fecha', p_fecha, 'sonqo', true));
$$;

revoke all on function private.situacion_mesa_reserva(public.mesas, timestamptz, timestamptz, text, boolean) from public;
revoke all on function public.obtener_plano_sonqo(timestamptz), public.retener_mesa_sonqo(uuid, integer, timestamptz, text) from public;
grant execute on function public.obtener_plano_sonqo(timestamptz), public.retener_mesa_sonqo(uuid, integer, timestamptz, text) to anon, authenticated;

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

  if sonqo and comando in ('retener', 'confirmar') and (
    fecha is null or not isfinite(fecha) or fecha < ahora + interval '1 hour'
    or date_bin('30 minutes', fecha, timestamptz '2000-01-01 00:00:00+00') <> fecha
  ) then
    raise exception using message = 'ANTICIPACION_RESERVA', errcode = 'P0001';
  end if;

  if comando = 'retener' then
    if datos ? 'fecha' and (fecha is null or not isfinite(fecha) or fecha <= ahora) then
      raise exception using message = 'DATOS_INVALIDOS', errcode = 'P0001';
    end if;
    select * into horario from private.situacion_mesa_reserva(actual, coalesce(fecha, ahora), ahora, null, sonqo);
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

create or replace function public.confirmar_reserva_sonqo(
  p_operacion uuid, p_mesa integer, p_credencial text, p_nombre text, p_telefono text,
  p_fecha timestamptz, p_personas integer, p_correo text, p_observaciones text
) returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
  resultado jsonb;
  notas text := nullif(btrim(p_observaciones), '');
begin
  if length(notas) > 500 then
    raise exception using message = 'DATOS_INVALIDOS', errcode = 'P0001';
  end if;
  resultado := private.mutar_reserva('confirmar', p_operacion, p_mesa, p_credencial,
    jsonb_strip_nulls(jsonb_build_object('nombre', p_nombre, 'telefono', p_telefono, 'fecha', p_fecha,
      'personas', p_personas, 'correo', nullif(btrim(p_correo), ''), 'observaciones', notas, 'sonqo', true)));
  update private.reservas set observaciones = notas where id = (resultado->>'reserva')::uuid
    and observaciones is distinct from notas;
  return resultado;
end;
$$;
