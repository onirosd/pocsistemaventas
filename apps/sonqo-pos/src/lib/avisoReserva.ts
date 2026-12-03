const minuto = 60_000

export function avisoReserva(fecha: string, ahora: number) {
  const faltan = Date.parse(fecha) - ahora
  return {
    visible: faltan > -60 * minuto && faltan <= 60 * minuto,
    bloquea: faltan > -60 * minuto && faltan <= 30 * minuto,
  }
}
