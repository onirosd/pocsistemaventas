create or replace function private.situacion_mesa_reserva(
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
  end, greatest(h.vence, case when p_sonqo then (
    select max(r.vence) from private.retenciones r
    where r.mesa = (p_mesa).numero and r.protege_pos
      and r.vence > p_ahora and r.titular is distinct from p_titular
  ) end)
  from private.situacion_mesa(p_mesa, p_inicio, p_ahora, p_titular) h;
$$;
