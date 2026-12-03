export interface Producto {
  id: string
  nombre: string
  precio: number // en la moneda configurada (céntimos no, decimales)
  categoria: string
  categoriaNombre: string
  foto?: string
  disponible: boolean
}

export const categorias = [
  { id: 'general', nombre: 'General' },
  { id: 'brasa', nombre: 'Brasa' },
  { id: 'alaracosos', nombre: 'Alaracosos' },
  { id: 'picotear', nombre: 'Para picotear' },
  { id: 'mar', nombre: 'Sabor a mar' },
  { id: 'wok', nombre: 'Wok y arroz' },
  { id: 'calentones', nombre: 'Los calentones' },
  { id: 'pasta', nombre: 'Los de la pasta' },
  { id: 'extras', nombre: 'Extra' },
]
