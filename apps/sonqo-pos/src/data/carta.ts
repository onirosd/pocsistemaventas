// Carta de Sonqo (misma fuente que la web de reservas). En producción viene de la tabla `productos` de Supabase.
// Las fotos se cargan desde el servidor actual de Sonqo. Para producción conviene copiarlas a /public/productos.

const IMG = 'https://www.sonqoventas.com/images/productos/'

export interface Plato {
  nombre: string
  descripcion: string
  precio: string
  foto: string
}

export interface Categoria {
  id: string
  nombre: string
  platos: Plato[]
}

export const carta: Categoria[] = [
  {
    id: 'brasa',
    nombre: 'Brasa',
    platos: [
      { nombre: 'Cuarto pollo', precio: '10,50 €', foto: IMG + 'cuarto_pollo.png', descripcion: '1/4 de pollo, papas fritas caseras, ensalada de temporada, cremas de pollería y vinagreta.' },
      { nombre: 'Medio pollo', precio: '18,99 €', foto: IMG + 'medio_pollo_completo.png', descripcion: '1/2 pollo de 950 g aprox., papas fritas caseras, ensalada de temporada, cremas de pollería y vinagreta.' },
      { nombre: 'Pollo entero', precio: '30,99 €', foto: IMG + 'pollo_brasa_completo.png', descripcion: 'Pollo entero de 1850 g aprox., papas fritas familiares caseras, ensalada de temporada, cremas de pollería y vinagreta.' },
      { nombre: 'Qué mostrito', precio: '16,50 €', foto: IMG + 'mostrito.png', descripcion: '1/4 de pollo, ración de arroz chaufa, papas fritas caseras, ensalada de temporada, cremas de pollería y vinagreta.' },
    ],
  },
  {
    id: 'alaracosos',
    nombre: 'Alaracosos',
    platos: [
      { nombre: 'Alitas acevichadas', precio: '9,99 €', foto: IMG + 'alitas_anticucheras.png', descripcion: 'Alitas rebozadas y fritas, bañadas en salsa cevichera con su punto de ají.' },
      { nombre: 'Alitas anticucheras', precio: '9,99 €', foto: IMG + 'alitas_anticucheras.png', descripcion: 'Alitas marinadas en aliño anticuchero, pasadas por la parrilla, con picante carretillero.' },
      { nombre: 'Alitas exóticas', precio: '9,99 €', foto: IMG + 'alitas_exoticas.png', descripcion: 'Alitas rebozadas y fritas, bañadas en salsa agridulce de fruta de la pasión (maracuyá).' },
    ],
  },
  {
    id: 'picotear',
    nombre: 'Para picotear',
    platos: [
      { nombre: 'Anticuchos en su salsa', precio: '10,99 €', foto: IMG + 'anticuchos.png', descripcion: 'Brochetas de corazón de ternera marinado en ají panca, cerveza negra y especias andinas, con patatas grilladas y un toque de huancaína.' },
      { nombre: 'Causa a la brasa', precio: '11,99 €', foto: IMG + 'causa_brasa.png', descripcion: 'Causa limeña rellena de pollo a la brasa, verduritas crunch, aguacate cremoso, salsa acevichada y su toque de olivo.' },
      { nombre: 'Chorizo anticuchero', precio: '9,99 €', foto: IMG + 'chorizo_anticuchero.png', descripcion: 'Creación de la casa, 100% cerdo con aliño anticuchero, a la parrilla con patatas, chimichurri casero y crema de rocoto.' },
      { nombre: 'Croquetas de ají de gallina', precio: '8,99 €', foto: IMG + 'croquetas.png', descripcion: 'Las típicas croquetas, rellenas de ají de gallina y con su toque a Perú.' },
      { nombre: 'Mollejitas a la parrilla', precio: '11,99 €', foto: IMG + 'mollejas_parrilla.png', descripcion: 'Mollejitas cocidas a baja temperatura con ajíes andinos y cerveza negra, a la parrilla con papas grilladas y rocoto carretillero.' },
      { nombre: 'Papas a la huancaína serrana', precio: '9,99 €', foto: IMG + 'papa_huancaina.png', descripcion: 'Crema de ají amarillo y queso serrano sobre papas cocidas, coronada con más queso serrano, huevo y salsa de olivo.' },
      { nombre: 'Ronda parrillera', precio: '17,99 €', foto: IMG + 'ronda_parrillera.png', descripcion: '2 anticuchos, 2 alitas acevichadas, 1/2 ración de mollejitas y 2 tequeños primavera a la brasa.' },
      { nombre: 'Tequeños primavera a la brasa', precio: '8,99 €', foto: IMG + 'tequenios_primavera.png', descripcion: 'Pasta filo rellena de verduritas salteadas y pollo a la brasa, con salsa agridulce exótica.' },
    ],
  },
  {
    id: 'mar',
    nombre: 'Sabor a mar',
    platos: [
      { nombre: 'Causa acevichada', precio: '16,99 €', foto: IMG + 'causa_acevichada.png', descripcion: 'Causa tradicional limeña coronada con un jugoso ceviche en su punto de leche de tigre.' },
      { nombre: 'Ceviche mixto en leche de tigre', precio: '20,99 €', foto: IMG + 'ceviche_mixto.png', descripcion: 'Pescado y mariscos marinados en lima, cilantro, ají limo y leche de tigre, con camote glaseado, cancha y choclo.' },
      { nombre: 'Ceviche de pescado en leche de tigre', precio: '18,99 €', foto: IMG + 'ceviche.png', descripcion: 'Pescado fresco marinado en lima, ají limo, cilantro y leche de tigre, con camote glaseado, cancha y choclo.' },
      { nombre: 'Leche de tigre La Poderosa', precio: '14,99 €', foto: IMG + 'leche_tigre.png', descripcion: 'Pescado fresco, lima, chilcano y mix cevichero, coronada con chicharrón de pota.' },
      { nombre: 'Tiradito de pescado al ají amarillo', precio: '19,99 €', foto: IMG + 'tiradito_pescado.png', descripcion: 'Tiras de pescado fresco en salsa cevichera de ají amarillo, con camote glaseado y choclo desgranado.' },
    ],
  },
  {
    id: 'wok',
    nombre: 'Wok y arroz',
    platos: [
      { nombre: 'Arroz chaufa a la brasa', precio: '13,99 €', foto: IMG + 'arroz_chaufa.png', descripcion: 'Pollo a la brasa salteado al wok con pachikay, soja y arroz jazmín, coronado con huevo, cebollita china y wantán frito.' },
      { nombre: 'Arroz chaufa Sonqo', precio: '16,99 €', foto: IMG + 'arroz_chaufa_sonqo.png', descripcion: 'Pollo, cerdo y gambas al wok con pachikay, soja, arroz jazmín y tallarines chinos, coronado con huevo y wantán frito.' },
      { nombre: 'Lomo saltado', precio: '17,99 €', foto: IMG + 'lomo_saltado.png', descripcion: 'Lomo de ternera al wok con cebolla morada, tomate y cilantro, sobre papas fritas caseras y con arroz jazmín.' },
    ],
  },
  {
    id: 'calentones',
    nombre: 'Los calentones',
    platos: [
      { nombre: 'Ají de gallina', precio: '16,99 €', foto: IMG + 'aji_gallina.png', descripcion: 'Crema de ají amarillo con gallina braseada deshilachada, papas, arroz jazmín y guarniciones.' },
      { nombre: 'Arroz con mariscos de barrio', precio: '17,99 €', foto: IMG + 'arroz_marisco.png', descripcion: 'Mariscos salteados en salsa madre reducida en chicha de jora, arroz suelto y sarsa criolla.' },
      { nombre: 'Arroz con pato a la chiclayana', precio: '17,99 €', foto: IMG + 'arroz_pato.png', descripcion: 'Pato a baja temperatura en aderezo de cilantro, ajíes andinos y chicha de jora, con huancaína, palta y sarsa criolla.' },
      { nombre: 'Jalea Misti', precio: '19,99 €', foto: IMG + 'jalea_misti.png', descripcion: 'Pescado y mariscos rebozados con bastones de yuca, acompañados de una copa de leche de tigre para mojar.' },
      { nombre: 'Seco de cabrito a la norteña', precio: '18,99 €', foto: IMG + 'seco_cabrito.png', descripcion: 'Cabrito macerado en chicha de jora con ajíes andinos, cilantro y zapallo loche, cocido a baja temperatura.' },
    ],
  },
  {
    id: 'pasta',
    nombre: 'Los de la pasta',
    platos: [
      { nombre: 'Fetuccini a la brasa', precio: '13,99 €', foto: IMG + 'fetuccini_brasa.png', descripcion: 'Fetuccini en salsa huancaína con ají amarillo y queso serrano, con un cuarto de pollo a la brasa al carbón.' },
      { nombre: 'Fetuccini con lomo saltado', precio: '17,99 €', foto: IMG + 'fetuccini_lomo.png', descripcion: 'Fetuccini en salsa huancaína con queso serrano y lomo de ternera salteado al wok.' },
      { nombre: 'Salteado Yasai', precio: '16,99 €', foto: IMG + 'tallarin_saltado.png', descripcion: 'Verduras mixtas, cerdo y pollo salteados al wok con pachikay, salsas orientales y espaguetis.' },
    ],
  },
]

/** Cartas y menús que hoy viven en sonqoventas.com */
export const menus = [
  { nombre: 'Menú Navideño 2026', url: 'https://sonqoventas.com/menu-navidad.php', destacado: true },
  { nombre: 'Menú del Día', url: 'https://sonqoventas.com/menu_diario.php' },
  { nombre: 'Menú Parrillero', url: 'https://sonqoventas.com/menu_parrillero.php' },
  { nombre: 'Cocktails', url: 'https://www.sonqoventas.com/cocktails.php' },
  { nombre: 'Desayunos', url: 'https://www.sonqoventas.com/desayunos.php' },
  { nombre: 'Bebidas y Vinos', url: 'https://www.sonqoventas.com/bebidas.php' },
  { nombre: 'Postres', url: 'https://www.sonqoventas.com/postres.php' },
]

export const enlaces = {
  cartaCompleta: 'https://www.sonqoventas.com/carta_sonqo.php',
  promociones: 'https://www.sonqoventas.com/promociones.php',
}

/** day: 0 = domingo … 6 = sábado. abre/cierra en horas (24 = medianoche). */
export const horarios = [
  { day: 1, nombre: 'Lunes', abre: 10, cierra: 23 },
  { day: 2, nombre: 'Martes', abre: 10, cierra: 23 },
  { day: 3, nombre: 'Miércoles', abre: 10, cierra: 23 },
  { day: 4, nombre: 'Jueves', abre: 10, cierra: 23 },
  { day: 5, nombre: 'Viernes', abre: 10, cierra: 24 },
  { day: 6, nombre: 'Sábado', abre: 10, cierra: 24 },
  { day: 0, nombre: 'Domingo', abre: 10, cierra: 24 },
]

export const horasReserva = ['13:00', '13:30', '14:00', '14:30', '15:00', '20:00', '20:30', '21:00', '21:30', '22:00']

export const contacto = {
  direccion: 'Calle de Francisco Silvela, 50',
  ciudad: '28028 Madrid, España',
  telefono: '919 48 68 15',
  telefonoHref: 'tel:+34919486815',
  mapaEmbed: 'https://www.google.com/maps/embed?pb=!1m18!1m12!1m3!1d3036.8839257635677!2d-3.6766023240212085!3d40.43577587144868!2m3!1f0!2f0!3f0!3m2!1i1024!2i768!4f13.1!3m3!1m2!1s0xd42289eb6e22f25%3A0xf67027c35520a7b!2sC.%20de%20Francisco%20Silvela%2C%2050%2C%2028028%20Madrid!5e0!3m2!1ses!2ses!4v1700000000000!5m2!1ses!2ses',
  mapaUrl: 'https://maps.google.com/?q=Calle+de+Francisco+Silvela+50,+28028+Madrid',
  redes: [
    { nombre: 'Facebook', url: 'https://www.facebook.com/pollosalabrasasonqo/' },
    { nombre: 'Instagram', url: 'https://www.instagram.com/sonqo.pollosalabrasa/' },
    { nombre: 'TikTok', url: 'https://www.tiktok.com/@sonqo.chirapa' },
  ],
}

/** Hora actual en Madrid (el restaurante), sin depender de la zona del visitante. */
export function ahoraEnMadrid() {
  const partes = new Intl.DateTimeFormat('en-GB', { timeZone: 'Europe/Madrid', weekday: 'short', hour: 'numeric', hour12: false }).formatToParts(new Date())
  const dias: Record<string, number> = { Sun: 0, Mon: 1, Tue: 2, Wed: 3, Thu: 4, Fri: 5, Sat: 6 }
  return {
    dia: dias[partes.find((p) => p.type === 'weekday')!.value] ?? 0,
    hora: Number(partes.find((p) => p.type === 'hour')!.value) % 24,
  }
}
