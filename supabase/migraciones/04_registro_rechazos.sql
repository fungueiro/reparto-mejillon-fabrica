-- 04 · Registro PERMANENTE de los rechazos de los socios.
--
-- Cada pedido guarda la lista de bateas que la oficina marcó como RECHAZA
-- (barco, polígono, posición, viajes acumulados, nº de rechazos seguidos y
-- si se borró el acumulado). Las bateas «no ofrecidas» no se registran.
-- A diferencia de las fotos de recálculo (03), no se poda.
--
-- Es aditiva y sigue el patrón de la 03: no toca guardar_estado ni
-- estado_json, así que los socios no descargan este registro. Solo oficina.
-- La app funciona igual sin ella (los rechazos quedan solo en el navegador).

alter table public.historial
  add column if not exists rechazos jsonb not null default '[]'::jsonb;

-- p_data = [{ "id": <pedido>, "rechazos": [...] }, ...]. Solo actualiza los pedidos que vienen.
create or replace function public.guardar_rechazos(p_pass text, p_data jsonb)
returns boolean language plpgsql security definer set search_path to 'public' as $$
begin
  if public.rol_de_pass(p_pass) is distinct from 'oficinista' then
    raise exception 'acceso denegado' using errcode = '42501';
  end if;
  update public.historial h
     set rechazos = coalesce(x->'rechazos', '[]'::jsonb)
    from jsonb_array_elements(coalesce(p_data, '[]'::jsonb)) x
   where h.id = x->>'id'
     and h.rechazos is distinct from coalesce(x->'rechazos', '[]'::jsonb);
  return true;
end; $$;

create or replace function public.cargar_rechazos(p_pass text)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
begin
  if public.rol_de_pass(p_pass) is distinct from 'oficinista' then
    raise exception 'acceso denegado' using errcode = '42501';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', id, 'rechazos', rechazos))
                     from public.historial where rechazos <> '[]'::jsonb), '[]'::jsonb);
end; $$;

revoke all on function public.guardar_rechazos(text, jsonb) from public;
revoke all on function public.cargar_rechazos(text)         from public;
grant execute on function public.guardar_rechazos(text, jsonb) to anon, authenticated;
grant execute on function public.cargar_rechazos(text)         to anon, authenticated;

-- Deshacer (la app sigue funcionando; los rechazos quedan solo en el navegador):
-- drop function if exists public.guardar_rechazos(text, jsonb);
-- drop function if exists public.cargar_rechazos(text);
-- alter table public.historial drop column if exists rechazos;
