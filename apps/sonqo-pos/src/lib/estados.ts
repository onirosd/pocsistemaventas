import type { EstadoMesa } from '@/stores/pos'

export const ESTADOS: Record<EstadoMesa, { label: string; tarjeta: string; punto: string; chip: string }> = {
  libre: { label: 'Libre', tarjeta: 'bg-libre-bg border-libre-bd text-libre-tx', punto: 'bg-libre-bd', chip: 'bg-libre-bg text-libre-tx' },
  seleccion: { label: 'En selección', tarjeta: 'bg-seleccion-bg border-seleccion-bd text-seleccion-tx', punto: 'bg-seleccion-bd', chip: 'bg-seleccion-bg text-seleccion-tx' },
  reservada: { label: 'Reservada', tarjeta: 'bg-reservada-bg border-reservada-bd text-reservada-tx', punto: 'bg-reservada-bd', chip: 'bg-reservada-bg text-reservada-tx' },
  ocupada: { label: 'Ocupada', tarjeta: 'bg-ocupada-bg border-ocupada-bd text-ocupada-tx', punto: 'bg-ocupada-bd', chip: 'bg-ocupada-bg text-ocupada-tx' },
  por_pagar: { label: 'Por pagar', tarjeta: 'bg-pagar-bg border-pagar-bd text-pagar-tx', punto: 'bg-pagar-bd', chip: 'bg-pagar-bg text-pagar-tx' },
}

export const ORDEN_ESTADOS: EstadoMesa[] = ['libre', 'seleccion', 'reservada', 'ocupada', 'por_pagar']
