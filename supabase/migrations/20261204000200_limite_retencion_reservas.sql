update private.configuracion set segundos_retencion = 90;

alter table private.configuracion add constraint retencion_maximo_90_segundos
  check (segundos_retencion <= 90);
