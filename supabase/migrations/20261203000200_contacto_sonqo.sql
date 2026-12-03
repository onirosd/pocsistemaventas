alter table private.reservas add column observaciones text;

create function public.confirmar_reserva_sonqo(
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
      'personas', p_personas, 'correo', nullif(btrim(p_correo), ''), 'observaciones', notas)));
  update private.reservas set observaciones = notas where id = (resultado->>'reserva')::uuid
    and observaciones is distinct from notas;
  return resultado;
end;
$$;

revoke all on function public.confirmar_reserva_sonqo(uuid, integer, text, text, text, timestamptz, integer, text, text)
  from public, anon, authenticated;
grant execute on function public.confirmar_reserva_sonqo(uuid, integer, text, text, text, timestamptz, integer, text, text)
  to anon, authenticated;
