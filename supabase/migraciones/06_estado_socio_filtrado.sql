-- 06 · El socio recibe del servidor SOLO su historial.
--
-- Antes: cargar_estado_patron devolvía estado_json() completo, con las
-- líneas de todos los barcos en cada pedido del historial.
-- Ahora: el historial llega filtrado a los pedidos con líneas propias y,
-- dentro de cada uno, solo esas líneas. Polígonos, barcos, bateas
-- (posición en lista), cierres y exclusiones no cambian.
-- Identificación de línea propia: barcoId = barco; si la línea no tiene
-- barcoId (líneas antiguas), barcoNombre = nombre actual del barco.
-- El estado filtrado lleva "_soloBarco": guardar_estado lo rechaza, porque
-- un historial parcial borraría filas (guardar_estado poda el historial).

create or replace function public.estado_para_patron(p_data jsonb, p_barco_id text)
returns jsonb language sql stable set search_path to 'public' as $$
  with b as (select nombre from public.barcos where id = p_barco_id)
  select p_data
    || jsonb_build_object('_soloBarco', true)
    || jsonb_build_object('historial', coalesce((
         select jsonb_agg(h || jsonb_build_object('lineas', m.mias) order by ord)
           from jsonb_array_elements(coalesce(p_data->'historial', '[]'::jsonb)) with ordinality as x(h, ord)
           cross join lateral (
             select jsonb_agg(l) mias
               from jsonb_array_elements(coalesce(h->'lineas', '[]'::jsonb)) l
              where l->>'barcoId' = p_barco_id
                 or (l->>'barcoId' is null and l->>'barcoNombre' = (select nombre from b))
           ) m
          where m.mias is not null
       ), '[]'::jsonb));
$$;
revoke all on function public.estado_para_patron(jsonb, text) from public, anon, authenticated;

create or replace function public.cargar_estado_patron(p_barco_id text, p_pin text)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
begin
  if not public.pin_valido(p_barco_id, p_pin) then
    raise exception 'acceso denegado' using errcode = '42501';
  end if;
  return public.estado_para_patron(public.estado_json(), p_barco_id);
end; $$;
grant execute on function public.cargar_estado_patron(text, text) to anon, authenticated;

-- guardar_estado: mismo cuerpo que en producción + rechazo de estado parcial.
create or replace function public.guardar_estado(p_pass text, p_data jsonb)
returns boolean language plpgsql security definer set search_path to 'public', 'extensions' as $function$
begin
  if public.rol_de_pass(p_pass) is distinct from 'oficinista' then
    raise exception 'acceso denegado' using errcode = '42501';
  end if;
  if p_data ? '_soloBarco' then
    raise exception 'estado parcial de socio: no se guarda' using errcode = '22023';
  end if;

  insert into public.estado_historial (data) values (public.estado_json());
  delete from public.estado_historial
   where id not in (select id from public.estado_historial order by id desc limit 50);

  insert into public.poligonos (id, nombre)
  select x->>'id', x->>'nombre' from jsonb_array_elements(p_data->'poligonos') x
  on conflict (id) do update set nombre = excluded.nombre;

  insert into public.barcos (id, nombre, activo, pin_hash)
  select x->>'id', x->>'nombre', coalesce((x->>'activo')::boolean, true),
         case when coalesce(x->>'pin','') <> '' then crypt(x->>'pin', gen_salt('bf')) else null end
    from jsonb_array_elements(p_data->'barcos') x
  on conflict (id) do update set
       nombre   = excluded.nombre,
       activo   = excluded.activo,
       pin_hash = coalesce(excluded.pin_hash, public.barcos.pin_hash);

  insert into public.bateas (id, barco_id, poligono_id, posicion, viajes_acum, rechazos_acum, media, media_salta)
  select x->>'id', x->>'barcoId', x->>'poligonoId', (x->>'posicion')::int,
         coalesce((x->>'viajesAcum')::int,0), coalesce((x->>'rechazosAcum')::int,0),
         coalesce((x->>'media')::boolean,false), coalesce((x->>'mediaSalta')::boolean,false)
    from jsonb_array_elements(p_data->'bateas') x
  on conflict (id) do update set
       barco_id = excluded.barco_id, poligono_id = excluded.poligono_id,
       posicion = excluded.posicion, viajes_acum = excluded.viajes_acum,
       rechazos_acum = excluded.rechazos_acum, media = excluded.media,
       media_salta = excluded.media_salta;

  insert into public.cierres (id, poligono_id, fecha_inicio, fecha_fin, created_ts)
  select x->>'id', x->>'poligonoId', (x->>'fechaInicio')::date,
         nullif(x->>'fechaFin','')::date, (x->>'createdTs')::bigint
    from jsonb_array_elements(p_data->'cierres') x
  on conflict (id) do update set
       poligono_id = excluded.poligono_id, fecha_inicio = excluded.fecha_inicio,
       fecha_fin = excluded.fecha_fin, created_ts = excluded.created_ts;

  insert into public.exclusiones (id, barco_id, fecha_inicio, fecha_fin)
  select x->>'id', x->>'barcoId', (x->>'fechaInicio')::date, nullif(x->>'fechaFin','')::date
    from jsonb_array_elements(p_data->'exclusiones') x
  on conflict (id) do update set
       barco_id = excluded.barco_id, fecha_inicio = excluded.fecha_inicio,
       fecha_fin = excluded.fecha_fin;

  insert into public.historial (id, fecha, descripcion, ts, lineas)
  select x->>'id', (x->>'fecha')::date, x->>'desc', (x->>'ts')::bigint,
         coalesce(x->'lineas','[]'::jsonb)
    from jsonb_array_elements(p_data->'historial') x
  on conflict (id) do update set
       fecha = excluded.fecha, descripcion = excluded.descripcion,
       ts = excluded.ts, lineas = excluded.lineas;

  delete from public.bateas      where id not in (select x->>'id' from jsonb_array_elements(p_data->'bateas') x);
  delete from public.cierres     where id not in (select x->>'id' from jsonb_array_elements(p_data->'cierres') x);
  delete from public.exclusiones where id not in (select x->>'id' from jsonb_array_elements(p_data->'exclusiones') x);
  delete from public.historial   where id not in (select x->>'id' from jsonb_array_elements(p_data->'historial') x);
  delete from public.barcos      where id not in (select x->>'id' from jsonb_array_elements(p_data->'barcos') x);
  delete from public.poligonos   where id not in (select x->>'id' from jsonb_array_elements(p_data->'poligonos') x);

  return true;
end; $function$;
grant execute on function public.guardar_estado(text, jsonb) to anon, authenticated;

-- DESHACER: volver a la versión anterior de cargar_estado_patron.
-- create or replace function public.cargar_estado_patron(p_barco_id text, p_pin text)
-- returns jsonb language plpgsql security definer set search_path to 'public' as $$
-- begin
--   if not public.pin_valido(p_barco_id, p_pin) then
--     raise exception 'acceso denegado' using errcode = '42501';
--   end if;
--   return public.estado_json();
-- end; $$;
-- (El guarda de guardar_estado puede quedarse: solo rechaza estados con "_soloBarco".)
-- drop function public.estado_para_patron(jsonb, text);
