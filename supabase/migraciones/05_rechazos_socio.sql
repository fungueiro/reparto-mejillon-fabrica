-- 05 · El socio ve SUS rechazos en su vista de barco.
--
-- Devuelve solo los rechazos del barco que inicia sesión (barco + PIN),
-- filtrados en el servidor: un socio nunca recibe los de otros barcos.
-- Aditiva: no toca guardar_estado, estado_json ni la migración 04.
-- Sin ella la app funciona igual; el socio no ve la tarjeta de rechazos.

create or replace function public.cargar_rechazos_patron(p_barco_id text, p_pin text)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
begin
  if not public.pin_valido(p_barco_id, p_pin) then
    raise exception 'acceso denegado' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', h.id, 'fecha', h.fecha, 'desc', h.descripcion, 'rechazos', m.mios)
                     order by h.fecha desc, h.ts desc)
      from public.historial h
      cross join lateral (
        select jsonb_agg(r) mios from jsonb_array_elements(h.rechazos) r where r->>'barcoId' = p_barco_id
      ) m
     where m.mios is not null
  ), '[]'::jsonb);
end; $$;

revoke all on function public.cargar_rechazos_patron(text, text) from public;
grant execute on function public.cargar_rechazos_patron(text, text) to anon, authenticated;

-- Deshacer:
-- drop function if exists public.cargar_rechazos_patron(text, text);
