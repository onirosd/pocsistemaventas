SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;


CREATE SCHEMA IF NOT EXISTS "private";


ALTER SCHEMA "private" OWNER TO "postgres";


CREATE SCHEMA IF NOT EXISTS "public";


ALTER SCHEMA "public" OWNER TO "pg_database_owner";


COMMENT ON SCHEMA "public" IS 'standard public schema';



CREATE OR REPLACE FUNCTION "private"."detalle_pedido"("p_id" "uuid") RETURNS "jsonb"
    LANGUAGE "sql" STABLE
    SET "search_path" TO ''
    AS $$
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


ALTER FUNCTION "private"."detalle_pedido"("p_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "private"."exigir_personal"() RETURNS "uuid"
    LANGUAGE "plpgsql" STABLE
    SET "search_path" TO ''
    AS $$
begin
  if not exists (select 1 from private.personal where id = auth.uid()) then
    raise exception using message = 'ACCESO_DENEGADO', errcode = '42501';
  end if;
  return auth.uid();
end;
$$;


ALTER FUNCTION "private"."exigir_personal"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "private"."mutar_reserva"("comando" "text", "operacion" "uuid", "mesa" integer, "credencial" "text", "datos" "jsonb") RETURNS "jsonb"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $_$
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
$_$;


ALTER FUNCTION "private"."mutar_reserva"("comando" "text", "operacion" "uuid", "mesa" integer, "credencial" "text", "datos" "jsonb") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "private"."mutar_venta"("p_comando" "text", "p_operacion" "uuid", "p_datos" "jsonb") RETURNS "jsonb"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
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


ALTER FUNCTION "private"."mutar_venta"("p_comando" "text", "p_operacion" "uuid", "p_datos" "jsonb") OWNER TO "postgres";

SET default_tablespace = '';

SET default_table_access_method = "heap";


CREATE TABLE IF NOT EXISTS "public"."mesas" (
    "numero" integer NOT NULL,
    "capacidad" integer NOT NULL,
    "x" integer NOT NULL,
    "y" integer NOT NULL,
    "estado" "text" DEFAULT 'libre'::"text" NOT NULL,
    "version" integer DEFAULT 0 NOT NULL,
    "vence" timestamp with time zone,
    "activa" boolean DEFAULT true NOT NULL,
    "zona" "text" DEFAULT 'Salón'::"text" NOT NULL,
    "forma" "text" DEFAULT 'cuadrada'::"text" NOT NULL,
    CONSTRAINT "mesas_capacidad_check" CHECK (("capacidad" > 0)),
    CONSTRAINT "mesas_estado_check" CHECK (("estado" = ANY (ARRAY['libre'::"text", 'reservada'::"text", 'ocupada'::"text", 'por_pagar'::"text"]))),
    CONSTRAINT "mesas_forma_check" CHECK (("forma" = ANY (ARRAY['cuadrada'::"text", 'rectangular'::"text", 'redonda'::"text"]))),
    CONSTRAINT "mesas_x_check" CHECK (("x" > 0)),
    CONSTRAINT "mesas_y_check" CHECK (("y" > 0))
);


ALTER TABLE "public"."mesas" OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "private"."situacion_mesa"("p_mesa" "public"."mesas", "p_inicio" timestamp with time zone, "p_ahora" timestamp with time zone, "p_excluir_titular" "text" DEFAULT NULL::"text") RETURNS TABLE("estado" "text", "vence" timestamp with time zone)
    LANGUAGE "sql" STABLE
    SET "search_path" TO ''
    AS $$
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


ALTER FUNCTION "private"."situacion_mesa"("p_mesa" "public"."mesas", "p_inicio" timestamp with time zone, "p_ahora" timestamp with time zone, "p_excluir_titular" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "private"."situacion_mesa_reserva"("p_mesa" "public"."mesas", "p_inicio" timestamp with time zone, "p_ahora" timestamp with time zone, "p_titular" "text", "p_sonqo" boolean) RETURNS TABLE("estado" "text", "vence" timestamp with time zone)
    LANGUAGE "sql" STABLE
    SET "search_path" TO ''
    AS $$
  select case
    when p_sonqo and h.estado = 'libre' and (p_mesa).estado in ('ocupada', 'por_pagar')
      and p_inicio at time zone 'Europe/Madrid' < date_trunc('day', p_ahora at time zone 'Europe/Madrid') + interval '1 day'
      and p_inicio < p_ahora + interval '90 minutes'
    then (p_mesa).estado
    else h.estado
  end, greatest(h.vence, case when p_sonqo then (
    select max(r.vence) from private.retenciones r
    where r.mesa = (p_mesa).numero and r.protege_pos
      and r.vence > p_ahora and r.titular is distinct from p_titular
  ) end)
  from private.situacion_mesa(p_mesa, p_inicio, p_ahora, p_titular) h;
$$;


ALTER FUNCTION "private"."situacion_mesa_reserva"("p_mesa" "public"."mesas", "p_inicio" timestamp with time zone, "p_ahora" timestamp with time zone, "p_titular" "text", "p_sonqo" boolean) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."abrir_mesa"("p_operacion" "uuid", "p_mesa" integer, "p_version" integer, "p_credencial" "text" DEFAULT NULL::"text", "p_reserva" "uuid" DEFAULT NULL::"uuid") RETURNS "jsonb"
    LANGUAGE "sql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$ select private.mutar_venta('abrir', p_operacion,
  jsonb_build_object('mesa', p_mesa, 'version', p_version, 'credencial', p_credencial, 'reserva', p_reserva)); $$;


ALTER FUNCTION "public"."abrir_mesa"("p_operacion" "uuid", "p_mesa" integer, "p_version" integer, "p_credencial" "text", "p_reserva" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."abrir_pedido"("p_operacion" "uuid", "p_mesa" integer, "p_atender" "uuid" DEFAULT NULL::"uuid", "p_forzar" "uuid" DEFAULT NULL::"uuid") RETURNS "jsonb"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
begin
  if p_atender is not null and p_forzar is not null then
    raise exception using message = 'DATOS_INVALIDOS', errcode = 'P0001';
  end if;
  return private.mutar_venta('abrir', p_operacion,
    jsonb_strip_nulls(jsonb_build_object('directo', true, 'mesa', p_mesa, 'reserva', p_atender, 'forzar', p_forzar)));
end;
$$;


ALTER FUNCTION "public"."abrir_pedido"("p_operacion" "uuid", "p_mesa" integer, "p_atender" "uuid", "p_forzar" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."ajustar_linea"("p_operacion" "uuid", "p_pedido" "uuid", "p_version" integer, "p_producto" integer, "p_cantidad" integer) RETURNS "jsonb"
    LANGUAGE "sql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$ select private.mutar_venta('ajustar', p_operacion,
  jsonb_build_object('pedido', p_pedido, 'version', p_version, 'producto', p_producto, 'cantidad', p_cantidad)); $$;


ALTER FUNCTION "public"."ajustar_linea"("p_operacion" "uuid", "p_pedido" "uuid", "p_version" integer, "p_producto" integer, "p_cantidad" integer) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."cancelar_retencion"("p_operacion" "uuid", "p_mesa" integer, "p_credencial" "text") RETURNS "jsonb"
    LANGUAGE "sql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$ select private.mutar_reserva('cancelar', p_operacion, p_mesa, p_credencial, '{}'::jsonb); $$;


ALTER FUNCTION "public"."cancelar_retencion"("p_operacion" "uuid", "p_mesa" integer, "p_credencial" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."catalogo_productos"() RETURNS "jsonb"
    LANGUAGE "plpgsql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
begin
  perform private.exigir_personal();
  return (select coalesce(jsonb_agg(to_jsonb(p) order by id), '[]'::jsonb) from private.productos p where activo);
end;
$$;


ALTER FUNCTION "public"."catalogo_productos"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."cerrar_cuenta"("p_operacion" "uuid", "p_pedido" "uuid", "p_version" integer) RETURNS "jsonb"
    LANGUAGE "sql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$ select private.mutar_venta('cerrar', p_operacion, jsonb_build_object('pedido', p_pedido, 'version', p_version)); $$;


ALTER FUNCTION "public"."cerrar_cuenta"("p_operacion" "uuid", "p_pedido" "uuid", "p_version" integer) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."confirmar_reserva"("p_operacion" "uuid", "p_mesa" integer, "p_credencial" "text", "p_nombre" "text", "p_telefono" "text", "p_fecha" timestamp with time zone, "p_personas" integer) RETURNS "jsonb"
    LANGUAGE "sql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
  select private.mutar_reserva('confirmar', p_operacion, p_mesa, p_credencial,
    jsonb_build_object('nombre', p_nombre, 'telefono', p_telefono, 'fecha', p_fecha, 'personas', p_personas));
$$;


ALTER FUNCTION "public"."confirmar_reserva"("p_operacion" "uuid", "p_mesa" integer, "p_credencial" "text", "p_nombre" "text", "p_telefono" "text", "p_fecha" timestamp with time zone, "p_personas" integer) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."confirmar_reserva_novofood"("p_operacion" "uuid", "p_mesa" integer, "p_credencial" "text", "p_nombre" "text", "p_telefono" "text", "p_fecha" timestamp with time zone, "p_personas" integer, "p_correo" "text") RETURNS "jsonb"
    LANGUAGE "sql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
  select private.mutar_reserva('confirmar', p_operacion, p_mesa, p_credencial,
    jsonb_build_object('nombre', p_nombre, 'telefono', p_telefono, 'fecha', p_fecha, 'personas', p_personas, 'correo', p_correo));
$$;


ALTER FUNCTION "public"."confirmar_reserva_novofood"("p_operacion" "uuid", "p_mesa" integer, "p_credencial" "text", "p_nombre" "text", "p_telefono" "text", "p_fecha" timestamp with time zone, "p_personas" integer, "p_correo" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."confirmar_reserva_sonqo"("p_operacion" "uuid", "p_mesa" integer, "p_credencial" "text", "p_nombre" "text", "p_telefono" "text", "p_fecha" timestamp with time zone, "p_personas" integer, "p_correo" "text", "p_observaciones" "text") RETURNS "jsonb"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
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


ALTER FUNCTION "public"."confirmar_reserva_sonqo"("p_operacion" "uuid", "p_mesa" integer, "p_credencial" "text", "p_nombre" "text", "p_telefono" "text", "p_fecha" timestamp with time zone, "p_personas" integer, "p_correo" "text", "p_observaciones" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."consultar_pedido"("p_pedido" "uuid" DEFAULT NULL::"uuid", "p_mesa" integer DEFAULT NULL::integer) RETURNS "jsonb"
    LANGUAGE "plpgsql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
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


ALTER FUNCTION "public"."consultar_pedido"("p_pedido" "uuid", "p_mesa" integer) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."elegir_mesa_sonqo"("p_operacion" "uuid", "p_mesa" integer, "p_credencial" "text") RETURNS "jsonb"
    LANGUAGE "sql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
  select private.mutar_reserva('retener', p_operacion, p_mesa, p_credencial,
    '{"sonqo":true,"preliminar":true}'::jsonb);
$$;


ALTER FUNCTION "public"."elegir_mesa_sonqo"("p_operacion" "uuid", "p_mesa" integer, "p_credencial" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."fijar_turno_sonqo"("p_operacion" "uuid", "p_mesa" integer, "p_fecha" timestamp with time zone, "p_credencial" "text") RETURNS "jsonb"
    LANGUAGE "sql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
  select private.mutar_reserva('retener', p_operacion, p_mesa, p_credencial,
    jsonb_build_object('fecha', p_fecha, 'sonqo', true, 'mantener', true));
$$;


ALTER FUNCTION "public"."fijar_turno_sonqo"("p_operacion" "uuid", "p_mesa" integer, "p_fecha" timestamp with time zone, "p_credencial" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."guardar_mesa"("p_numero" integer, "p_capacidad" integer, "p_activa" boolean) RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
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


ALTER FUNCTION "public"."guardar_mesa"("p_numero" integer, "p_capacidad" integer, "p_activa" boolean) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."guardar_mesa_sonqo"("p_numero" integer, "p_capacidad" integer, "p_activa" boolean, "p_zona" "text") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
begin
  if p_zona is null or length(btrim(p_zona)) not between 1 and 60 then
    raise exception using message = 'DATOS_INVALIDOS', errcode = 'P0001';
  end if;
  perform public.guardar_mesa(p_numero, p_capacidad, p_activa);
  update public.mesas set zona = btrim(p_zona) where numero = p_numero and zona is distinct from btrim(p_zona);
end;
$$;


ALTER FUNCTION "public"."guardar_mesa_sonqo"("p_numero" integer, "p_capacidad" integer, "p_activa" boolean, "p_zona" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."guardar_mesa_sonqo"("p_numero" integer, "p_capacidad" integer, "p_activa" boolean, "p_zona" "text", "p_forma" "text") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
begin
  if p_forma is null or p_forma not in ('cuadrada', 'rectangular', 'redonda') then
    raise exception using message = 'DATOS_INVALIDOS', errcode = 'P0001';
  end if;
  perform public.guardar_mesa_sonqo(p_numero, p_capacidad, p_activa, p_zona);
  update public.mesas set forma = p_forma where numero = p_numero and forma is distinct from p_forma;
end;
$$;


ALTER FUNCTION "public"."guardar_mesa_sonqo"("p_numero" integer, "p_capacidad" integer, "p_activa" boolean, "p_zona" "text", "p_forma" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."guardar_producto"("p_id" integer, "p_nombre" "text", "p_precio" integer, "p_activo" boolean) RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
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


ALTER FUNCTION "public"."guardar_producto"("p_id" integer, "p_nombre" "text", "p_precio" integer, "p_activo" boolean) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."guardar_producto_sonqo"("p_id" integer, "p_nombre" "text", "p_precio" integer, "p_activo" boolean, "p_categoria" "text") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $_$
begin
  if p_categoria is null or p_categoria !~ '^[a-z0-9-]{1,60}$' then
    raise exception using message = 'DATOS_INVALIDOS', errcode = 'P0001';
  end if;
  perform public.guardar_producto(p_id, p_nombre, p_precio, p_activo);
  update private.productos set categoria = p_categoria where nombre = btrim(p_nombre);
end;
$_$;


ALTER FUNCTION "public"."guardar_producto_sonqo"("p_id" integer, "p_nombre" "text", "p_precio" integer, "p_activo" boolean, "p_categoria" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."guardar_producto_sonqo"("p_id" integer, "p_nombre" "text", "p_precio" integer, "p_activo" boolean, "p_categoria" "text", "p_foto" "text") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $_$
begin
  perform private.exigir_personal();
  if p_foto is not null and (length(p_foto) > 2048 or p_foto !~ '^https?://[^[:space:]]+$') then
    raise exception using message = 'DATOS_INVALIDOS', errcode = 'P0001';
  end if;
  perform public.guardar_producto_sonqo(p_id, p_nombre, p_precio, p_activo, p_categoria);
  update private.productos set foto = p_foto where nombre = btrim(p_nombre);
end;
$_$;


ALTER FUNCTION "public"."guardar_producto_sonqo"("p_id" integer, "p_nombre" "text", "p_precio" integer, "p_activo" boolean, "p_categoria" "text", "p_foto" "text") OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "private"."reservas" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "mesa" integer NOT NULL,
    "nombre" "text" NOT NULL,
    "telefono" "text" NOT NULL,
    "fecha" timestamp with time zone NOT NULL,
    "personas" integer NOT NULL,
    "estado" "text" DEFAULT 'confirmada'::"text" NOT NULL,
    "correo" "text",
    "observaciones" "text",
    CONSTRAINT "reservas_estado_check" CHECK (("estado" = ANY (ARRAY['confirmada'::"text", 'atendida'::"text", 'cancelada'::"text"]))),
    CONSTRAINT "reservas_personas_check" CHECK (("personas" > 0))
);


ALTER TABLE "private"."reservas" OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."listar_reservas_dia"("p_dia" "date") RETURNS SETOF "private"."reservas"
    LANGUAGE "plpgsql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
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


ALTER FUNCTION "public"."listar_reservas_dia"("p_dia" "date") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."marcar_reserva_ausente_sonqo"("p_operacion" "uuid", "p_reserva" "uuid", "p_mesa" integer) RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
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


ALTER FUNCTION "public"."marcar_reserva_ausente_sonqo"("p_operacion" "uuid", "p_reserva" "uuid", "p_mesa" integer) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."obtener_plano"() RETURNS "jsonb"
    LANGUAGE "sql" STABLE
    SET "search_path" TO ''
    AS $$ select public.obtener_plano_horario(null); $$;


ALTER FUNCTION "public"."obtener_plano"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."obtener_plano_horario"("p_fecha" timestamp with time zone DEFAULT NULL::timestamp with time zone) RETURNS "jsonb"
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
  select jsonb_build_object('ahora', statement_timestamp(), 'mesas',
    coalesce(jsonb_agg(to_jsonb(m) || jsonb_build_object('estado', h.estado, 'vence', h.vence) order by m.numero), '[]'::jsonb))
  from public.mesas m cross join lateral private.situacion_mesa(m, p_fecha, statement_timestamp()) h
  where m.activa;
$$;


ALTER FUNCTION "public"."obtener_plano_horario"("p_fecha" timestamp with time zone) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."obtener_plano_sonqo"("p_fecha" timestamp with time zone DEFAULT NULL::timestamp with time zone) RETURNS "jsonb"
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
  select jsonb_build_object('ahora', statement_timestamp(), 'mesas',
    coalesce(jsonb_agg(to_jsonb(m) || jsonb_build_object('estado', h.estado, 'vence', h.vence)
      order by m.numero), '[]'::jsonb))
  from public.mesas m
  cross join lateral private.situacion_mesa_reserva(m, p_fecha, statement_timestamp(), null, true) h
  where m.activa;
$$;


ALTER FUNCTION "public"."obtener_plano_sonqo"("p_fecha" timestamp with time zone) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."operar_pos_sonqo"("p_comando" "text", "p_operacion" "uuid", "p_datos" "jsonb") RETURNS "jsonb"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $_$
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
$_$;


ALTER FUNCTION "public"."operar_pos_sonqo"("p_comando" "text", "p_operacion" "uuid", "p_datos" "jsonb") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."panel_vendedor"() RETURNS "jsonb"
    LANGUAGE "plpgsql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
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


ALTER FUNCTION "public"."panel_vendedor"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."pedir_cuenta"("p_operacion" "uuid", "p_pedido" "uuid", "p_version" integer) RETURNS "jsonb"
    LANGUAGE "sql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$ select private.mutar_venta('pedir', p_operacion, jsonb_build_object('pedido', p_pedido, 'version', p_version)); $$;


ALTER FUNCTION "public"."pedir_cuenta"("p_operacion" "uuid", "p_pedido" "uuid", "p_version" integer) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."reserva_vigente"("p_mesa" integer) RETURNS "uuid"
    LANGUAGE "plpgsql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
begin
  perform private.exigir_personal();
  return (select id from private.reservas where mesa = p_mesa and estado = 'confirmada'
    and fecha <= statement_timestamp() and fecha + interval '1 hour' > statement_timestamp());
end;
$$;


ALTER FUNCTION "public"."reserva_vigente"("p_mesa" integer) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."retener_mesa"("p_operacion" "uuid", "p_mesa" integer, "p_version" integer, "p_credencial" "text") RETURNS "jsonb"
    LANGUAGE "sql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$ select private.mutar_reserva('retener', p_operacion, p_mesa, p_credencial, jsonb_build_object('version', p_version)); $$;


ALTER FUNCTION "public"."retener_mesa"("p_operacion" "uuid", "p_mesa" integer, "p_version" integer, "p_credencial" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."retener_mesa_horario"("p_operacion" "uuid", "p_mesa" integer, "p_fecha" timestamp with time zone, "p_credencial" "text") RETURNS "jsonb"
    LANGUAGE "sql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$ select private.mutar_reserva('retener', p_operacion, p_mesa, p_credencial, jsonb_build_object('fecha', p_fecha)); $$;


ALTER FUNCTION "public"."retener_mesa_horario"("p_operacion" "uuid", "p_mesa" integer, "p_fecha" timestamp with time zone, "p_credencial" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."retener_mesa_sonqo"("p_operacion" "uuid", "p_mesa" integer, "p_fecha" timestamp with time zone, "p_credencial" "text") RETURNS "jsonb"
    LANGUAGE "sql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
  select private.mutar_reserva('retener', p_operacion, p_mesa, p_credencial,
    jsonb_build_object('fecha', p_fecha, 'sonqo', true));
$$;


ALTER FUNCTION "public"."retener_mesa_sonqo"("p_operacion" "uuid", "p_mesa" integer, "p_fecha" timestamp with time zone, "p_credencial" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."salon_sonqo"() RETURNS "jsonb"
    LANGUAGE "plpgsql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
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


ALTER FUNCTION "public"."salon_sonqo"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."turnos_mesa_sonqo"("p_mesa" integer, "p_turnos" timestamp with time zone[]) RETURNS timestamp with time zone[]
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
  select coalesce(array_agg(t.turno order by t.turno), '{}'::timestamptz[])
  from public.mesas m
  cross join lateral (select distinct turno from unnest(p_turnos[1:48]) as c(turno)) t
  cross join lateral private.situacion_mesa_reserva(m, t.turno, statement_timestamp(), null, true) h
  where m.numero = p_mesa and m.activa and t.turno >= statement_timestamp() + interval '1 hour'
    and t.turno < statement_timestamp() + interval '8 days'
    and h.estado = 'libre' and h.vence is null;
$$;


ALTER FUNCTION "public"."turnos_mesa_sonqo"("p_mesa" integer, "p_turnos" timestamp with time zone[]) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."turnos_mesa_sonqo"("p_mesa" integer, "p_turnos" timestamp with time zone[], "p_credencial" "text") RETURNS timestamp with time zone[]
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
  select coalesce(array_agg(t.turno order by t.turno), '{}'::timestamptz[])
  from public.mesas m
  cross join lateral (select distinct turno from unnest(p_turnos[1:48]) as c(turno)) t
  cross join lateral private.situacion_mesa_reserva(m, t.turno, statement_timestamp(), encode(extensions.digest(p_credencial, 'sha256'), 'hex') || ':' || coalesce(auth.uid()::text, 'visitante'), true) h
  where m.numero = p_mesa and m.activa and t.turno >= statement_timestamp() + interval '1 hour'
    and t.turno < statement_timestamp() + interval '8 days'
    and h.estado = 'libre' and h.vence is null;
$$;


ALTER FUNCTION "public"."turnos_mesa_sonqo"("p_mesa" integer, "p_turnos" timestamp with time zone[], "p_credencial" "text") OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "private"."configuracion" (
    "singleton" boolean DEFAULT true NOT NULL,
    "segundos_retencion" integer NOT NULL,
    "zona" "text" NOT NULL,
    "moneda" "text" NOT NULL,
    CONSTRAINT "configuracion_segundos_retencion_check" CHECK (("segundos_retencion" > 0)),
    CONSTRAINT "configuracion_singleton_check" CHECK ("singleton"),
    CONSTRAINT "retencion_maximo_90_segundos" CHECK (("segundos_retencion" <= 90))
);


ALTER TABLE "private"."configuracion" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "private"."lineas_pedido" (
    "pedido" "uuid" NOT NULL,
    "producto" integer NOT NULL,
    "cantidad" integer NOT NULL,
    "precio" integer NOT NULL,
    "nota" "text",
    CONSTRAINT "lineas_pedido_cantidad_check" CHECK (("cantidad" > 0))
);


ALTER TABLE "private"."lineas_pedido" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "private"."movimientos" (
    "id" bigint NOT NULL,
    "fecha" timestamp with time zone DEFAULT "clock_timestamp"() NOT NULL,
    "vendedor" "uuid",
    "tipo" "text" NOT NULL,
    "mesa" integer,
    "pedido" "uuid",
    "detalle" "jsonb" DEFAULT '{}'::"jsonb" NOT NULL
);


ALTER TABLE "private"."movimientos" OWNER TO "postgres";


ALTER TABLE "private"."movimientos" ALTER COLUMN "id" ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME "private"."movimientos_id_seq"
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);



CREATE TABLE IF NOT EXISTS "private"."operaciones" (
    "id" "uuid" NOT NULL,
    "titular" "text" NOT NULL,
    "comando" "text" NOT NULL,
    "huella" "bytea" NOT NULL,
    "resultado" "jsonb"
);


ALTER TABLE "private"."operaciones" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "private"."pedidos" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "mesa" integer NOT NULL,
    "reserva" "uuid",
    "estado" "text" DEFAULT 'abierto'::"text" NOT NULL,
    "version" integer DEFAULT 0 NOT NULL,
    "importe" bigint,
    "abierto_en" timestamp with time zone DEFAULT "clock_timestamp"() NOT NULL,
    "vendedor" "uuid",
    "comensales" integer,
    CONSTRAINT "pedidos_comensales_check" CHECK (("comensales" > 0)),
    CONSTRAINT "pedidos_estado_check" CHECK (("estado" = ANY (ARRAY['abierto'::"text", 'por_pagar'::"text", 'cerrado'::"text"])))
);


ALTER TABLE "private"."pedidos" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "private"."personal" (
    "id" "uuid" NOT NULL,
    "nombre" "text" DEFAULT 'Vendedor'::"text" NOT NULL
);


ALTER TABLE "private"."personal" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "private"."productos" (
    "id" integer NOT NULL,
    "nombre" "text" NOT NULL,
    "precio" integer NOT NULL,
    "activo" boolean DEFAULT true NOT NULL,
    "categoria" "text" DEFAULT 'general'::"text" NOT NULL,
    "foto" "text",
    "orden_carta" integer,
    CONSTRAINT "productos_foto_check" CHECK ((("foto" IS NULL) OR (("length"("foto") <= 2048) AND ("foto" ~ '^https?://[^[:space:]]+$'::"text")))),
    CONSTRAINT "productos_precio_check" CHECK (("precio" >= 0))
);


ALTER TABLE "private"."productos" OWNER TO "postgres";


ALTER TABLE "private"."productos" ALTER COLUMN "id" ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME "private"."productos_id_seq"
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);



CREATE TABLE IF NOT EXISTS "private"."retenciones" (
    "mesa" integer NOT NULL,
    "titular" "text" NOT NULL,
    "vence" timestamp with time zone NOT NULL,
    "fecha" timestamp with time zone,
    "protege_pos" boolean DEFAULT false NOT NULL
);


ALTER TABLE "private"."retenciones" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "private"."ventas" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "pedido" "uuid" NOT NULL,
    "total" bigint NOT NULL,
    "moneda" "text" NOT NULL,
    "fecha" timestamp with time zone DEFAULT "clock_timestamp"() NOT NULL,
    "metodo" "text",
    "pagos" "jsonb",
    "detalle" "jsonb",
    CONSTRAINT "ventas_metodo_check" CHECK (("metodo" = ANY (ARRAY['efectivo'::"text", 'tarjeta'::"text", 'bizum'::"text"])))
);


ALTER TABLE "private"."ventas" OWNER TO "postgres";


ALTER TABLE ONLY "private"."configuracion"
    ADD CONSTRAINT "configuracion_pkey" PRIMARY KEY ("singleton");



ALTER TABLE ONLY "private"."lineas_pedido"
    ADD CONSTRAINT "lineas_pedido_pkey" PRIMARY KEY ("pedido", "producto");



ALTER TABLE ONLY "private"."movimientos"
    ADD CONSTRAINT "movimientos_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "private"."operaciones"
    ADD CONSTRAINT "operaciones_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "private"."pedidos"
    ADD CONSTRAINT "pedidos_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "private"."pedidos"
    ADD CONSTRAINT "pedidos_reserva_key" UNIQUE ("reserva");



ALTER TABLE ONLY "private"."personal"
    ADD CONSTRAINT "personal_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "private"."productos"
    ADD CONSTRAINT "productos_nombre_key" UNIQUE ("nombre");



ALTER TABLE ONLY "private"."productos"
    ADD CONSTRAINT "productos_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "private"."reservas"
    ADD CONSTRAINT "reservas_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "private"."retenciones"
    ADD CONSTRAINT "retenciones_pkey" PRIMARY KEY ("mesa", "titular");



ALTER TABLE ONLY "private"."ventas"
    ADD CONSTRAINT "ventas_pedido_key" UNIQUE ("pedido");



ALTER TABLE ONLY "private"."ventas"
    ADD CONSTRAINT "ventas_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."mesas"
    ADD CONSTRAINT "mesas_pkey" PRIMARY KEY ("numero");



ALTER TABLE ONLY "public"."mesas"
    ADD CONSTRAINT "mesas_x_y_key" UNIQUE ("x", "y");



CREATE INDEX "movimientos_por_vendedor" ON "private"."movimientos" USING "btree" ("vendedor", "id" DESC);



CREATE UNIQUE INDEX "pedido_vigente" ON "private"."pedidos" USING "btree" ("mesa") WHERE ("estado" = ANY (ARRAY['abierto'::"text", 'por_pagar'::"text"]));



CREATE INDEX "pedidos_por_vendedor" ON "private"."pedidos" USING "btree" ("vendedor", "estado");



CREATE INDEX "reservas_confirmadas_por_mesa" ON "private"."reservas" USING "btree" ("mesa", "fecha") WHERE ("estado" = 'confirmada'::"text");



ALTER TABLE ONLY "private"."lineas_pedido"
    ADD CONSTRAINT "lineas_pedido_pedido_fkey" FOREIGN KEY ("pedido") REFERENCES "private"."pedidos"("id");



ALTER TABLE ONLY "private"."lineas_pedido"
    ADD CONSTRAINT "lineas_pedido_producto_fkey" FOREIGN KEY ("producto") REFERENCES "private"."productos"("id");



ALTER TABLE ONLY "private"."movimientos"
    ADD CONSTRAINT "movimientos_mesa_fkey" FOREIGN KEY ("mesa") REFERENCES "public"."mesas"("numero");



ALTER TABLE ONLY "private"."movimientos"
    ADD CONSTRAINT "movimientos_pedido_fkey" FOREIGN KEY ("pedido") REFERENCES "private"."pedidos"("id");



ALTER TABLE ONLY "private"."movimientos"
    ADD CONSTRAINT "movimientos_vendedor_fkey" FOREIGN KEY ("vendedor") REFERENCES "private"."personal"("id") ON DELETE SET NULL;



ALTER TABLE ONLY "private"."pedidos"
    ADD CONSTRAINT "pedidos_mesa_fkey" FOREIGN KEY ("mesa") REFERENCES "public"."mesas"("numero");



ALTER TABLE ONLY "private"."pedidos"
    ADD CONSTRAINT "pedidos_reserva_fkey" FOREIGN KEY ("reserva") REFERENCES "private"."reservas"("id");



ALTER TABLE ONLY "private"."pedidos"
    ADD CONSTRAINT "pedidos_vendedor_fkey" FOREIGN KEY ("vendedor") REFERENCES "private"."personal"("id") ON DELETE SET NULL;



ALTER TABLE ONLY "private"."personal"
    ADD CONSTRAINT "personal_id_fkey" FOREIGN KEY ("id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "private"."reservas"
    ADD CONSTRAINT "reservas_mesa_fkey" FOREIGN KEY ("mesa") REFERENCES "public"."mesas"("numero");



ALTER TABLE ONLY "private"."retenciones"
    ADD CONSTRAINT "retenciones_mesa_fkey" FOREIGN KEY ("mesa") REFERENCES "public"."mesas"("numero");



ALTER TABLE ONLY "private"."ventas"
    ADD CONSTRAINT "ventas_pedido_fkey" FOREIGN KEY ("pedido") REFERENCES "private"."pedidos"("id");



ALTER TABLE "public"."mesas" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "plano_publico" ON "public"."mesas" FOR SELECT TO "authenticated", "anon" USING (true);



GRANT USAGE ON SCHEMA "public" TO "postgres";
GRANT USAGE ON SCHEMA "public" TO "anon";
GRANT USAGE ON SCHEMA "public" TO "authenticated";
GRANT USAGE ON SCHEMA "public" TO "service_role";



REVOKE ALL ON FUNCTION "private"."detalle_pedido"("p_id" "uuid") FROM PUBLIC;



REVOKE ALL ON FUNCTION "private"."exigir_personal"() FROM PUBLIC;



REVOKE ALL ON FUNCTION "private"."mutar_reserva"("comando" "text", "operacion" "uuid", "mesa" integer, "credencial" "text", "datos" "jsonb") FROM PUBLIC;



REVOKE ALL ON FUNCTION "private"."mutar_venta"("p_comando" "text", "p_operacion" "uuid", "p_datos" "jsonb") FROM PUBLIC;



GRANT ALL ON TABLE "public"."mesas" TO "service_role";
GRANT SELECT ON TABLE "public"."mesas" TO "anon";
GRANT SELECT ON TABLE "public"."mesas" TO "authenticated";



REVOKE ALL ON FUNCTION "private"."situacion_mesa"("p_mesa" "public"."mesas", "p_inicio" timestamp with time zone, "p_ahora" timestamp with time zone, "p_excluir_titular" "text") FROM PUBLIC;



REVOKE ALL ON FUNCTION "private"."situacion_mesa_reserva"("p_mesa" "public"."mesas", "p_inicio" timestamp with time zone, "p_ahora" timestamp with time zone, "p_titular" "text", "p_sonqo" boolean) FROM PUBLIC;



REVOKE ALL ON FUNCTION "public"."abrir_mesa"("p_operacion" "uuid", "p_mesa" integer, "p_version" integer, "p_credencial" "text", "p_reserva" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."abrir_mesa"("p_operacion" "uuid", "p_mesa" integer, "p_version" integer, "p_credencial" "text", "p_reserva" "uuid") TO "service_role";
GRANT ALL ON FUNCTION "public"."abrir_mesa"("p_operacion" "uuid", "p_mesa" integer, "p_version" integer, "p_credencial" "text", "p_reserva" "uuid") TO "authenticated";



REVOKE ALL ON FUNCTION "public"."abrir_pedido"("p_operacion" "uuid", "p_mesa" integer, "p_atender" "uuid", "p_forzar" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."abrir_pedido"("p_operacion" "uuid", "p_mesa" integer, "p_atender" "uuid", "p_forzar" "uuid") TO "service_role";
GRANT ALL ON FUNCTION "public"."abrir_pedido"("p_operacion" "uuid", "p_mesa" integer, "p_atender" "uuid", "p_forzar" "uuid") TO "authenticated";



REVOKE ALL ON FUNCTION "public"."ajustar_linea"("p_operacion" "uuid", "p_pedido" "uuid", "p_version" integer, "p_producto" integer, "p_cantidad" integer) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."ajustar_linea"("p_operacion" "uuid", "p_pedido" "uuid", "p_version" integer, "p_producto" integer, "p_cantidad" integer) TO "service_role";
GRANT ALL ON FUNCTION "public"."ajustar_linea"("p_operacion" "uuid", "p_pedido" "uuid", "p_version" integer, "p_producto" integer, "p_cantidad" integer) TO "authenticated";



REVOKE ALL ON FUNCTION "public"."cancelar_retencion"("p_operacion" "uuid", "p_mesa" integer, "p_credencial" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."cancelar_retencion"("p_operacion" "uuid", "p_mesa" integer, "p_credencial" "text") TO "service_role";
GRANT ALL ON FUNCTION "public"."cancelar_retencion"("p_operacion" "uuid", "p_mesa" integer, "p_credencial" "text") TO "anon";
GRANT ALL ON FUNCTION "public"."cancelar_retencion"("p_operacion" "uuid", "p_mesa" integer, "p_credencial" "text") TO "authenticated";



REVOKE ALL ON FUNCTION "public"."catalogo_productos"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."catalogo_productos"() TO "service_role";
GRANT ALL ON FUNCTION "public"."catalogo_productos"() TO "authenticated";



REVOKE ALL ON FUNCTION "public"."cerrar_cuenta"("p_operacion" "uuid", "p_pedido" "uuid", "p_version" integer) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."cerrar_cuenta"("p_operacion" "uuid", "p_pedido" "uuid", "p_version" integer) TO "service_role";
GRANT ALL ON FUNCTION "public"."cerrar_cuenta"("p_operacion" "uuid", "p_pedido" "uuid", "p_version" integer) TO "authenticated";



REVOKE ALL ON FUNCTION "public"."confirmar_reserva"("p_operacion" "uuid", "p_mesa" integer, "p_credencial" "text", "p_nombre" "text", "p_telefono" "text", "p_fecha" timestamp with time zone, "p_personas" integer) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."confirmar_reserva"("p_operacion" "uuid", "p_mesa" integer, "p_credencial" "text", "p_nombre" "text", "p_telefono" "text", "p_fecha" timestamp with time zone, "p_personas" integer) TO "service_role";
GRANT ALL ON FUNCTION "public"."confirmar_reserva"("p_operacion" "uuid", "p_mesa" integer, "p_credencial" "text", "p_nombre" "text", "p_telefono" "text", "p_fecha" timestamp with time zone, "p_personas" integer) TO "anon";
GRANT ALL ON FUNCTION "public"."confirmar_reserva"("p_operacion" "uuid", "p_mesa" integer, "p_credencial" "text", "p_nombre" "text", "p_telefono" "text", "p_fecha" timestamp with time zone, "p_personas" integer) TO "authenticated";



REVOKE ALL ON FUNCTION "public"."confirmar_reserva_novofood"("p_operacion" "uuid", "p_mesa" integer, "p_credencial" "text", "p_nombre" "text", "p_telefono" "text", "p_fecha" timestamp with time zone, "p_personas" integer, "p_correo" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."confirmar_reserva_novofood"("p_operacion" "uuid", "p_mesa" integer, "p_credencial" "text", "p_nombre" "text", "p_telefono" "text", "p_fecha" timestamp with time zone, "p_personas" integer, "p_correo" "text") TO "service_role";
GRANT ALL ON FUNCTION "public"."confirmar_reserva_novofood"("p_operacion" "uuid", "p_mesa" integer, "p_credencial" "text", "p_nombre" "text", "p_telefono" "text", "p_fecha" timestamp with time zone, "p_personas" integer, "p_correo" "text") TO "anon";
GRANT ALL ON FUNCTION "public"."confirmar_reserva_novofood"("p_operacion" "uuid", "p_mesa" integer, "p_credencial" "text", "p_nombre" "text", "p_telefono" "text", "p_fecha" timestamp with time zone, "p_personas" integer, "p_correo" "text") TO "authenticated";



REVOKE ALL ON FUNCTION "public"."confirmar_reserva_sonqo"("p_operacion" "uuid", "p_mesa" integer, "p_credencial" "text", "p_nombre" "text", "p_telefono" "text", "p_fecha" timestamp with time zone, "p_personas" integer, "p_correo" "text", "p_observaciones" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."confirmar_reserva_sonqo"("p_operacion" "uuid", "p_mesa" integer, "p_credencial" "text", "p_nombre" "text", "p_telefono" "text", "p_fecha" timestamp with time zone, "p_personas" integer, "p_correo" "text", "p_observaciones" "text") TO "service_role";
GRANT ALL ON FUNCTION "public"."confirmar_reserva_sonqo"("p_operacion" "uuid", "p_mesa" integer, "p_credencial" "text", "p_nombre" "text", "p_telefono" "text", "p_fecha" timestamp with time zone, "p_personas" integer, "p_correo" "text", "p_observaciones" "text") TO "anon";
GRANT ALL ON FUNCTION "public"."confirmar_reserva_sonqo"("p_operacion" "uuid", "p_mesa" integer, "p_credencial" "text", "p_nombre" "text", "p_telefono" "text", "p_fecha" timestamp with time zone, "p_personas" integer, "p_correo" "text", "p_observaciones" "text") TO "authenticated";



REVOKE ALL ON FUNCTION "public"."consultar_pedido"("p_pedido" "uuid", "p_mesa" integer) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."consultar_pedido"("p_pedido" "uuid", "p_mesa" integer) TO "service_role";
GRANT ALL ON FUNCTION "public"."consultar_pedido"("p_pedido" "uuid", "p_mesa" integer) TO "authenticated";



REVOKE ALL ON FUNCTION "public"."elegir_mesa_sonqo"("p_operacion" "uuid", "p_mesa" integer, "p_credencial" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."elegir_mesa_sonqo"("p_operacion" "uuid", "p_mesa" integer, "p_credencial" "text") TO "anon";
GRANT ALL ON FUNCTION "public"."elegir_mesa_sonqo"("p_operacion" "uuid", "p_mesa" integer, "p_credencial" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."elegir_mesa_sonqo"("p_operacion" "uuid", "p_mesa" integer, "p_credencial" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."fijar_turno_sonqo"("p_operacion" "uuid", "p_mesa" integer, "p_fecha" timestamp with time zone, "p_credencial" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."fijar_turno_sonqo"("p_operacion" "uuid", "p_mesa" integer, "p_fecha" timestamp with time zone, "p_credencial" "text") TO "anon";
GRANT ALL ON FUNCTION "public"."fijar_turno_sonqo"("p_operacion" "uuid", "p_mesa" integer, "p_fecha" timestamp with time zone, "p_credencial" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."fijar_turno_sonqo"("p_operacion" "uuid", "p_mesa" integer, "p_fecha" timestamp with time zone, "p_credencial" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."guardar_mesa"("p_numero" integer, "p_capacidad" integer, "p_activa" boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."guardar_mesa"("p_numero" integer, "p_capacidad" integer, "p_activa" boolean) TO "service_role";
GRANT ALL ON FUNCTION "public"."guardar_mesa"("p_numero" integer, "p_capacidad" integer, "p_activa" boolean) TO "authenticated";



REVOKE ALL ON FUNCTION "public"."guardar_mesa_sonqo"("p_numero" integer, "p_capacidad" integer, "p_activa" boolean, "p_zona" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."guardar_mesa_sonqo"("p_numero" integer, "p_capacidad" integer, "p_activa" boolean, "p_zona" "text") TO "service_role";
GRANT ALL ON FUNCTION "public"."guardar_mesa_sonqo"("p_numero" integer, "p_capacidad" integer, "p_activa" boolean, "p_zona" "text") TO "authenticated";



REVOKE ALL ON FUNCTION "public"."guardar_mesa_sonqo"("p_numero" integer, "p_capacidad" integer, "p_activa" boolean, "p_zona" "text", "p_forma" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."guardar_mesa_sonqo"("p_numero" integer, "p_capacidad" integer, "p_activa" boolean, "p_zona" "text", "p_forma" "text") TO "anon";
GRANT ALL ON FUNCTION "public"."guardar_mesa_sonqo"("p_numero" integer, "p_capacidad" integer, "p_activa" boolean, "p_zona" "text", "p_forma" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."guardar_mesa_sonqo"("p_numero" integer, "p_capacidad" integer, "p_activa" boolean, "p_zona" "text", "p_forma" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."guardar_producto"("p_id" integer, "p_nombre" "text", "p_precio" integer, "p_activo" boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."guardar_producto"("p_id" integer, "p_nombre" "text", "p_precio" integer, "p_activo" boolean) TO "service_role";
GRANT ALL ON FUNCTION "public"."guardar_producto"("p_id" integer, "p_nombre" "text", "p_precio" integer, "p_activo" boolean) TO "authenticated";



REVOKE ALL ON FUNCTION "public"."guardar_producto_sonqo"("p_id" integer, "p_nombre" "text", "p_precio" integer, "p_activo" boolean, "p_categoria" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."guardar_producto_sonqo"("p_id" integer, "p_nombre" "text", "p_precio" integer, "p_activo" boolean, "p_categoria" "text") TO "service_role";
GRANT ALL ON FUNCTION "public"."guardar_producto_sonqo"("p_id" integer, "p_nombre" "text", "p_precio" integer, "p_activo" boolean, "p_categoria" "text") TO "authenticated";



REVOKE ALL ON FUNCTION "public"."guardar_producto_sonqo"("p_id" integer, "p_nombre" "text", "p_precio" integer, "p_activo" boolean, "p_categoria" "text", "p_foto" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."guardar_producto_sonqo"("p_id" integer, "p_nombre" "text", "p_precio" integer, "p_activo" boolean, "p_categoria" "text", "p_foto" "text") TO "anon";
GRANT ALL ON FUNCTION "public"."guardar_producto_sonqo"("p_id" integer, "p_nombre" "text", "p_precio" integer, "p_activo" boolean, "p_categoria" "text", "p_foto" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."guardar_producto_sonqo"("p_id" integer, "p_nombre" "text", "p_precio" integer, "p_activo" boolean, "p_categoria" "text", "p_foto" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."listar_reservas_dia"("p_dia" "date") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."listar_reservas_dia"("p_dia" "date") TO "service_role";
GRANT ALL ON FUNCTION "public"."listar_reservas_dia"("p_dia" "date") TO "authenticated";



REVOKE ALL ON FUNCTION "public"."marcar_reserva_ausente_sonqo"("p_operacion" "uuid", "p_reserva" "uuid", "p_mesa" integer) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."marcar_reserva_ausente_sonqo"("p_operacion" "uuid", "p_reserva" "uuid", "p_mesa" integer) TO "service_role";
GRANT ALL ON FUNCTION "public"."marcar_reserva_ausente_sonqo"("p_operacion" "uuid", "p_reserva" "uuid", "p_mesa" integer) TO "authenticated";



REVOKE ALL ON FUNCTION "public"."obtener_plano"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."obtener_plano"() TO "service_role";
GRANT ALL ON FUNCTION "public"."obtener_plano"() TO "anon";
GRANT ALL ON FUNCTION "public"."obtener_plano"() TO "authenticated";



REVOKE ALL ON FUNCTION "public"."obtener_plano_horario"("p_fecha" timestamp with time zone) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."obtener_plano_horario"("p_fecha" timestamp with time zone) TO "service_role";
GRANT ALL ON FUNCTION "public"."obtener_plano_horario"("p_fecha" timestamp with time zone) TO "anon";
GRANT ALL ON FUNCTION "public"."obtener_plano_horario"("p_fecha" timestamp with time zone) TO "authenticated";



REVOKE ALL ON FUNCTION "public"."obtener_plano_sonqo"("p_fecha" timestamp with time zone) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."obtener_plano_sonqo"("p_fecha" timestamp with time zone) TO "anon";
GRANT ALL ON FUNCTION "public"."obtener_plano_sonqo"("p_fecha" timestamp with time zone) TO "authenticated";
GRANT ALL ON FUNCTION "public"."obtener_plano_sonqo"("p_fecha" timestamp with time zone) TO "service_role";



REVOKE ALL ON FUNCTION "public"."operar_pos_sonqo"("p_comando" "text", "p_operacion" "uuid", "p_datos" "jsonb") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."operar_pos_sonqo"("p_comando" "text", "p_operacion" "uuid", "p_datos" "jsonb") TO "service_role";
GRANT ALL ON FUNCTION "public"."operar_pos_sonqo"("p_comando" "text", "p_operacion" "uuid", "p_datos" "jsonb") TO "authenticated";



REVOKE ALL ON FUNCTION "public"."panel_vendedor"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."panel_vendedor"() TO "service_role";
GRANT ALL ON FUNCTION "public"."panel_vendedor"() TO "authenticated";



REVOKE ALL ON FUNCTION "public"."pedir_cuenta"("p_operacion" "uuid", "p_pedido" "uuid", "p_version" integer) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."pedir_cuenta"("p_operacion" "uuid", "p_pedido" "uuid", "p_version" integer) TO "service_role";
GRANT ALL ON FUNCTION "public"."pedir_cuenta"("p_operacion" "uuid", "p_pedido" "uuid", "p_version" integer) TO "authenticated";



REVOKE ALL ON FUNCTION "public"."reserva_vigente"("p_mesa" integer) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."reserva_vigente"("p_mesa" integer) TO "service_role";
GRANT ALL ON FUNCTION "public"."reserva_vigente"("p_mesa" integer) TO "authenticated";



REVOKE ALL ON FUNCTION "public"."retener_mesa"("p_operacion" "uuid", "p_mesa" integer, "p_version" integer, "p_credencial" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."retener_mesa"("p_operacion" "uuid", "p_mesa" integer, "p_version" integer, "p_credencial" "text") TO "service_role";
GRANT ALL ON FUNCTION "public"."retener_mesa"("p_operacion" "uuid", "p_mesa" integer, "p_version" integer, "p_credencial" "text") TO "anon";
GRANT ALL ON FUNCTION "public"."retener_mesa"("p_operacion" "uuid", "p_mesa" integer, "p_version" integer, "p_credencial" "text") TO "authenticated";



REVOKE ALL ON FUNCTION "public"."retener_mesa_horario"("p_operacion" "uuid", "p_mesa" integer, "p_fecha" timestamp with time zone, "p_credencial" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."retener_mesa_horario"("p_operacion" "uuid", "p_mesa" integer, "p_fecha" timestamp with time zone, "p_credencial" "text") TO "service_role";
GRANT ALL ON FUNCTION "public"."retener_mesa_horario"("p_operacion" "uuid", "p_mesa" integer, "p_fecha" timestamp with time zone, "p_credencial" "text") TO "anon";
GRANT ALL ON FUNCTION "public"."retener_mesa_horario"("p_operacion" "uuid", "p_mesa" integer, "p_fecha" timestamp with time zone, "p_credencial" "text") TO "authenticated";



REVOKE ALL ON FUNCTION "public"."retener_mesa_sonqo"("p_operacion" "uuid", "p_mesa" integer, "p_fecha" timestamp with time zone, "p_credencial" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."retener_mesa_sonqo"("p_operacion" "uuid", "p_mesa" integer, "p_fecha" timestamp with time zone, "p_credencial" "text") TO "anon";
GRANT ALL ON FUNCTION "public"."retener_mesa_sonqo"("p_operacion" "uuid", "p_mesa" integer, "p_fecha" timestamp with time zone, "p_credencial" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."retener_mesa_sonqo"("p_operacion" "uuid", "p_mesa" integer, "p_fecha" timestamp with time zone, "p_credencial" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."salon_sonqo"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."salon_sonqo"() TO "service_role";
GRANT ALL ON FUNCTION "public"."salon_sonqo"() TO "authenticated";



REVOKE ALL ON FUNCTION "public"."turnos_mesa_sonqo"("p_mesa" integer, "p_turnos" timestamp with time zone[]) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."turnos_mesa_sonqo"("p_mesa" integer, "p_turnos" timestamp with time zone[]) TO "anon";
GRANT ALL ON FUNCTION "public"."turnos_mesa_sonqo"("p_mesa" integer, "p_turnos" timestamp with time zone[]) TO "authenticated";
GRANT ALL ON FUNCTION "public"."turnos_mesa_sonqo"("p_mesa" integer, "p_turnos" timestamp with time zone[]) TO "service_role";



REVOKE ALL ON FUNCTION "public"."turnos_mesa_sonqo"("p_mesa" integer, "p_turnos" timestamp with time zone[], "p_credencial" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."turnos_mesa_sonqo"("p_mesa" integer, "p_turnos" timestamp with time zone[], "p_credencial" "text") TO "anon";
GRANT ALL ON FUNCTION "public"."turnos_mesa_sonqo"("p_mesa" integer, "p_turnos" timestamp with time zone[], "p_credencial" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."turnos_mesa_sonqo"("p_mesa" integer, "p_turnos" timestamp with time zone[], "p_credencial" "text") TO "service_role";



ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "service_role";






ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "service_role";






ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "service_role";
