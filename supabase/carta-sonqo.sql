-- Fuente: https://www.sonqoventas.com/carta_sonqo.php
do $$
begin
  lock table private.pedidos in share row exclusive mode;
  if exists (select 1 from private.pedidos where estado <> 'cerrado') then
    raise exception 'Cierra los pedidos activos antes de cambiar la moneda del catálogo';
  end if;
update private.productos set activo = false, categoria = 'demo'
where categoria = 'general' and (nombre, precio) in (('Agua mineral',500), ('Chicha morada',850), ('Lomo saltado',3200));
insert into private.productos (nombre, precio, categoria, foto, orden_carta)
values
  ('Cuarto pollo', 1050, 'brasa', 'https://www.sonqoventas.com/images/productos/cuarto_pollo.png', 1),
  ('Medio pollo', 1899, 'brasa', 'https://www.sonqoventas.com/images/productos/medio_pollo_completo.png', 2),
  ('Pollo entero', 3099, 'brasa', 'https://www.sonqoventas.com/images/productos/pollo_brasa_completo.png', 3),
  ('Que Mostrito', 1650, 'brasa', 'https://www.sonqoventas.com/images/productos/mostrito.png', 4),
  ('Alitas acevichadas', 999, 'alaracosos', 'https://www.sonqoventas.com/images/productos/alitas_anticucheras.png', 5),
  ('Alitas Anticucheras', 999, 'alaracosos', 'https://www.sonqoventas.com/images/productos/alitas_anticucheras.png', 6),
  ('Alitas Exóticas', 999, 'alaracosos', 'https://www.sonqoventas.com/images/productos/alitas_exoticas.png', 7),
  ('Anticuchos en su Salsa', 1099, 'picotear', 'https://www.sonqoventas.com/images/productos/anticuchos.png', 8),
  ('Causa a la Brasa', 1199, 'picotear', 'https://www.sonqoventas.com/images/productos/causa_brasa.png', 9),
  ('Chorizo Anticuchero', 999, 'picotear', 'https://www.sonqoventas.com/images/productos/chorizo_anticuchero.png', 10),
  ('Croquetas de Ají de Gallina', 899, 'picotear', 'https://www.sonqoventas.com/images/productos/croquetas.png', 11),
  ('Mollejitas a la Parrilla', 1199, 'picotear', 'https://www.sonqoventas.com/images/productos/mollejas_parrilla.png', 12),
  ('Papas a la Huancaína Serrana', 999, 'picotear', 'https://www.sonqoventas.com/images/productos/papa_huancaina.png', 13),
  ('Ronda Parrillera', 1799, 'picotear', 'https://www.sonqoventas.com/images/productos/ronda_parrillera.png', 14),
  ('Tequeños Primavera a la Brasa', 899, 'picotear', 'https://www.sonqoventas.com/images/productos/tequenios_primavera.png', 15),
  ('Causa Acevichada', 1699, 'mar', 'https://www.sonqoventas.com/images/productos/causa_acevichada.png', 16),
  ('Ceviche Mixto en Leche de Tigre', 2099, 'mar', 'https://www.sonqoventas.com/images/productos/ceviche_mixto.png', 17),
  ('Ceviche Pescado en Leche de Tigre', 1899, 'mar', 'https://www.sonqoventas.com/images/productos/ceviche.png', 18),
  ('Leche de Tigre la Poderosa', 1499, 'mar', 'https://www.sonqoventas.com/images/productos/leche_tigre.png', 19),
  ('Tiradito de Pescado al Ají Amarillo', 1999, 'mar', 'https://www.sonqoventas.com/images/productos/tiradito_pescado.png', 20),
  ('Arroz Chaufa a la Brasa', 1399, 'wok', 'https://www.sonqoventas.com/images/productos/arroz_chaufa.png', 21),
  ('Arroz Chaufa SONQO', 1699, 'wok', 'https://www.sonqoventas.com/images/productos/arroz_chaufa_sonqo.png', 22),
  ('Lomo Saltado', 1799, 'wok', 'https://www.sonqoventas.com/images/productos/lomo_saltado.png', 23),
  ('Aji gallina', 1699, 'calentones', 'https://www.sonqoventas.com/images/productos/aji_gallina.png', 24),
  ('Arroz con Mariscos de Barrio', 1799, 'calentones', 'https://www.sonqoventas.com/images/productos/arroz_marisco.png', 25),
  ('Arroz con Pato a la Chiclayana', 1799, 'calentones', 'https://www.sonqoventas.com/images/productos/arroz_pato.png', 26),
  ('Jalea Misti', 1999, 'calentones', 'https://www.sonqoventas.com/images/productos/jalea_misti.png', 27),
  ('Seco de Cabrito a la Norteña', 1899, 'calentones', 'https://www.sonqoventas.com/images/productos/seco_cabrito.png', 28),
  ('Fetuccini a la Brasa', 1399, 'pasta', 'https://www.sonqoventas.com/images/productos/fetuccini_brasa.png', 29),
  ('Fetuccini con Lomo Saltado', 1799, 'pasta', 'https://www.sonqoventas.com/images/productos/fetuccini_lomo.png', 30),
  ('Salteado Yasai', 1699, 'pasta', 'https://www.sonqoventas.com/images/productos/tallarin_saltado.png', 31),
  ('Café Menu', 100, 'extras', 'https://www.sonqoventas.com/images/productos/default.jpeg', 32),
  ('ChessKake Maracuyá Menú', 100, 'extras', 'https://www.sonqoventas.com/images/productos/default.jpeg', 33),
  ('Extra Arroz blanco', 300, 'extras', 'https://www.sonqoventas.com/images/productos/default.jpeg', 34),
  ('Extra arroz grande', 500, 'extras', 'https://www.sonqoventas.com/images/productos/default.jpeg', 35),
  ('Extra Ensalada', 300, 'extras', 'https://www.sonqoventas.com/images/productos/default.jpeg', 36),
  ('Extra Ensalada Gran', 500, 'extras', 'https://www.sonqoventas.com/images/productos/default.jpeg', 37),
  ('Extra Patata', 500, 'extras', 'https://www.sonqoventas.com/images/productos/default.jpeg', 38),
  ('Extra Salsa', 100, 'extras', 'https://www.sonqoventas.com/images/productos/default.jpeg', 39),
  ('Maracumango Menú', 100, 'extras', 'https://www.sonqoventas.com/images/productos/default.jpeg', 40),
  ('Servicio', 100, 'extras', 'https://www.sonqoventas.com/images/productos/default.jpeg', 41),
  ('Tarta 4 leches menú', 100, 'extras', 'https://www.sonqoventas.com/images/productos/default.jpeg', 42),
  ('Tarta Chocolate Menú', 100, 'extras', 'https://www.sonqoventas.com/images/productos/default.jpeg', 43),
  ('Tarta Chocolúcuma menú', 100, 'extras', 'https://www.sonqoventas.com/images/productos/default.jpeg', 44),
  ('Tarta Selva Negra menú', 100, 'extras', 'https://www.sonqoventas.com/images/productos/default.jpeg', 45),
  ('Tarta Tres Leches Menu', 100, 'extras', 'https://www.sonqoventas.com/images/productos/default.jpeg', 46)
on conflict (nombre) do update set precio = excluded.precio,
  categoria = excluded.categoria, foto = excluded.foto, orden_carta = excluded.orden_carta, activo = true;
update private.configuracion set moneda = 'EUR';
end;
$$;
