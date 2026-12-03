insert into public.mesas (numero, capacidad, x, y)
values (5, 4, 1, 1), (6, 2, 2, 1), (11, 6, 1, 2), (12, 4, 2, 2)
on conflict (numero) do nothing;

insert into private.productos (nombre, precio)
values ('Agua mineral', 500), ('Chicha morada', 850), ('Lomo saltado', 3200)
on conflict (nombre) do nothing;
