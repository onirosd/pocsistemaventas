alter table public.mesas add column forma text not null default 'cuadrada'
  check (forma in ('cuadrada', 'rectangular', 'redonda'));
alter table private.productos add column orden_carta integer;

create function public.guardar_mesa_sonqo(
  p_numero integer, p_capacidad integer, p_activa boolean, p_zona text, p_forma text
)
returns void language plpgsql security definer set search_path = ''
as $$
begin
  if p_forma is null or p_forma not in ('cuadrada', 'rectangular', 'redonda') then
    raise exception using message = 'DATOS_INVALIDOS', errcode = 'P0001';
  end if;
  perform public.guardar_mesa_sonqo(p_numero, p_capacidad, p_activa, p_zona);
  update public.mesas set forma = p_forma where numero = p_numero and forma is distinct from p_forma;
end;
$$;

revoke all on function public.guardar_mesa_sonqo(integer, integer, boolean, text, text) from public;
grant execute on function public.guardar_mesa_sonqo(integer, integer, boolean, text, text) to authenticated;
