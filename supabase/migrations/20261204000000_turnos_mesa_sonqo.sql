create function public.turnos_mesa_sonqo(p_mesa integer, p_turnos timestamptz[])
returns timestamptz[] language sql stable security definer set search_path = ''
as $$
  select coalesce(array_agg(t.turno order by t.turno), '{}'::timestamptz[])
  from public.mesas m
  cross join lateral (select distinct turno from unnest(p_turnos[1:48]) as c(turno)) t
  cross join lateral private.situacion_mesa_reserva(m, t.turno, statement_timestamp(), null, true) h
  where m.numero = p_mesa and m.activa and t.turno >= statement_timestamp() + interval '1 hour'
    and t.turno < statement_timestamp() + interval '8 days'
    and h.estado = 'libre' and h.vence is null;
$$;

revoke all on function public.turnos_mesa_sonqo(integer, timestamptz[]) from public;
grant execute on function public.turnos_mesa_sonqo(integer, timestamptz[]) to anon, authenticated;
