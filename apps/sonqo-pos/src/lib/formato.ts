export const ZONA_HORARIA = 'Europe/Madrid'

let fmt = new Intl.NumberFormat('es-ES', { style: 'currency', currency: 'PEN' })
export function configurarMoneda(moneda: string) {
  fmt = new Intl.NumberFormat('es-ES', { style: 'currency', currency: moneda })
}
export const dinero = (n: number, moneda?: string) =>
  (moneda ? new Intl.NumberFormat('es-ES', { style: 'currency', currency: moneda }) : fmt).format(n)

export const hora = (d: Date | number) =>
  new Intl.DateTimeFormat('es-ES', { hour: '2-digit', minute: '2-digit', timeZone: ZONA_HORARIA }).format(d)

export const fechaLarga = (d: Date | number) =>
  new Intl.DateTimeFormat('es-ES', { weekday: 'long', day: 'numeric', month: 'long', timeZone: ZONA_HORARIA }).format(d)

/** "12 min", "1 h 05 min" */
export function transcurrido(desde: number, ahora = Date.now()) {
  const min = Math.max(0, Math.floor((ahora - desde) / 60000))
  if (min < 60) return `${min} min`
  return `${Math.floor(min / 60)} h ${String(min % 60).padStart(2, '0')} min`
}
