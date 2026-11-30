-- Item H - check-in por localização como pré-requisito para avaliar um
-- restaurante (substitui a ideia inicial de "só pode avaliar depois de um
-- rolê" - levantamento confirmou que essa trava nunca existiu de verdade;
-- isso aqui é uma trava NOVA, não uma remoção de uma existente).
--
-- Decisão aprovada: só restaurantes "do Google Maps" (`google_place_id`
-- não nulo, mesmo critério de F12) exigem check-in - restaurantes
-- cadastrados manualmente (sem Google Place ID, logo sem garantia de
-- coordenadas reais) continuam exatamente como antes, sem nenhuma trava.
-- Raio de 150m (aprovado), mesma fórmula de haversine já usada em
-- `get_nearby_restaurants`/`get_group_restaurant_ranking` - sem PostGIS.

create table public.check_ins (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  restaurant_id uuid not null references public.restaurants (id) on delete cascade,
  created_at timestamptz not null default now(),

  constraint check_ins_user_restaurant_unique unique (user_id, restaurant_id)
);

alter table public.check_ins enable row level security;

-- SELECT: só o próprio usuário - usado pelo app só para saber "eu já fiz
-- check-in neste restaurante?" (decisão aprovada: sem contador público).
create policy "check_ins_select_own"
  on public.check_ins for select
  to authenticated
  using (auth.uid() = user_id);

-- Sem policy de INSERT/UPDATE/DELETE de propósito - a única forma de
-- criar um check-in é via create_check_in() abaixo (SECURITY DEFINER,
-- que roda com o privilégio do dono da tabela e por isso contorna RLS
-- mesmo sem nenhuma policy liberando - nega por padrão qualquer tentativa
-- de inserir direto via PostgREST sem passar pela validação de distância).

-- Valida no SERVIDOR (nunca confiando só no cliente) que [p_lat]/[p_lng]
-- estão a no máximo 150m do restaurante antes de registrar o check-in -
-- um cliente malicioso não pode simplesmente inserir a linha direto
-- alegando estar no lugar certo.
create function public.create_check_in(
  p_restaurant_id uuid,
  p_lat double precision,
  p_lng double precision
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  r_lat numeric;
  r_lng numeric;
  r_google_place_id text;
  distance_km double precision;
begin
  select latitude, longitude, google_place_id
    into r_lat, r_lng, r_google_place_id
    from public.restaurants
    where id = p_restaurant_id
      and deleted_at is null
      and status = 'active';

  if not found then
    raise exception 'Restaurante não encontrado.';
  end if;

  if r_google_place_id is null then
    raise exception 'Este restaurante não exige check-in.';
  end if;

  if r_lat is null or r_lng is null then
    raise exception 'Este restaurante não tem localização cadastrada.';
  end if;

  distance_km := 6371 * acos(
    least(1, greatest(-1,
      cos(radians(p_lat)) * cos(radians(r_lat)) * cos(radians(r_lng) - radians(p_lng))
        + sin(radians(p_lat)) * sin(radians(r_lat))
    ))
  );

  if distance_km > 0.15 then
    raise exception 'Você precisa estar no restaurante para fazer check-in.';
  end if;

  insert into public.check_ins (user_id, restaurant_id)
  values (auth.uid(), p_restaurant_id)
  on conflict (user_id, restaurant_id) do nothing;
end;
$$;

revoke execute on function public.create_check_in(
  uuid, double precision, double precision
) from public;
grant execute on function public.create_check_in(
  uuid, double precision, double precision
) to authenticated;

-- Amplia a policy de INSERT de `reviews` (DV-04, 20260718230512): exige
-- check-in prévio SÓ quando o restaurante tem google_place_id - para os
-- demais, `not exists (...)` já resolve a condição como verdadeira e o
-- comportamento permanece idêntico ao de antes desta migration.
drop policy if exists "reviews_insert_own" on public.reviews;

create policy "reviews_insert_own"
  on public.reviews for insert
  to authenticated
  with check (
    auth.uid() = user_id
    and (
      not exists (
        select 1 from public.restaurants r
        where r.id = restaurant_id and r.google_place_id is not null
      )
      or exists (
        select 1 from public.check_ins c
        where c.user_id = auth.uid() and c.restaurant_id = restaurant_id
      )
    )
  );
