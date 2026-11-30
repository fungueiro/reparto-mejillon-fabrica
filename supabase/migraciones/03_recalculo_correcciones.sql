-- 03 · Datos para el recálculo EXACTO al corregir un pedido del historial.
--
-- Antes de cada pedido la app guarda una foto compacta de la lista y las
-- decisiones del pedido (solo en los últimos 30 pedidos). Sin esta migración
-- esas fotos se pierden al recargar desde Supabase y la corrección usa el
-- ajuste aproximado. La app funciona igual con o sin ella.
--
-- Es aditiva: no toca guardar_estado ni estado_json, así que los socios no
-- descargan estas fotos en su refresco de cada 15 s.
-- Deshacer: ver el bloque comentado al final.

alter table public.historial add column if not exists recalculo jsonb;

-- Guarda las fotos de los pedidos recientes. p_data = [{ "id": ..., "recalculo": {...} }, ...]
-- Es el conjunto completo: a los pedidos que no vienen se les borra la foto (poda).
create or replace function public.guardar_recalculo(p_pass text, p_data jsonb)
returns boolean language plpgsql security definer set search_path to 'public' as $$
begin
  if public.rol_de_pass(p_pass) is distinct from 'oficinista' then
    raise exception 'acceso denegado' using errcode = '42501';
  end if;
  update public.historial h
     set recalculo = x->'recalculo'
    from jsonb_array_elements(coalesce(p_data, '[]'::jsonb)) x
   where h.id = x->>'id';
  update public.historial
     set recalculo = null
   where recalculo is not null
     and id not in (select x->>'id' from jsonb_array_elements(coalesce(p_data, '[]'::jsonb)) x);
  return true;
end; $$;

create or replace function public.cargar_recalculo(p_pass text)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
begin
  if public.rol_de_pass(p_pass) is distinct from 'oficinista' then
    raise exception 'acceso denegado' using errcode = '42501';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', id, 'recalculo', recalculo))
                     from public.historial where recalculo is not null), '[]'::jsonb);
end; $$;

revoke all on function public.guardar_recalculo(text, jsonb) from public;
revoke all on function public.cargar_recalculo(text)         from public;
grant execute on function public.guardar_recalculo(text, jsonb) to anon, authenticated;
grant execute on function public.cargar_recalculo(text)         to anon, authenticated;

-- Deshacer (la app sigue funcionando, con corrección aproximada):
-- drop function if exists public.guardar_recalculo(text, jsonb);
-- drop function if exists public.cargar_recalculo(text);
-- alter table public.historial drop column if exists recalculo;
