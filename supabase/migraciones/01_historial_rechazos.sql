-- 01 · Registro permanente de los rechazos de cada pedido.
--
-- La app guarda en cada pedido del historial la lista de barcos/bateas que
-- rechazaron (barco, polígono, posición, viajes acumulados, nº de rechazos
-- seguidos y si se borró el acumulado). Aditiva: no toca datos existentes.
-- Sin esta columna la app sigue funcionando, pero los rechazos solo quedan
-- en el navegador (localStorage), no en Supabase.

alter table public.historial
  add column if not exists rechazos jsonb not null default '[]'::jsonb;

-- Deshacer:
-- alter table public.historial drop column if exists rechazos;
