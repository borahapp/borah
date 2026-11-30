-- Item I - "Sugestões da galera" em Explorar: restaurantes favoritados ou
-- avaliados por quem o usuário atual segue, excluindo o que ele mesmo já
-- favoritou/avaliou. Mesmo padrão arquitetural de `suggest_group_restaurants`
-- (20260809130000) - `security definer` obrigatório porque `favorites` só
-- é legível pelo próprio dono (`favorites_select_own`); `reviews` já é
-- pública, mas como a função cruza as duas tabelas numa única consulta,
-- o definer vale para a função inteira.
--
-- Resolve o grafo de `followers` inteiramente DENTRO da função (nunca
-- recebe a lista de ids como parâmetro) - mesmo princípio de
-- `suggest_group_restaurants` resolver `group_members` internamente.

create function public.suggest_followed_restaurants(p_limit integer default 10)
returns setof public.restaurants
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
begin
  return query
    select r.*
    from public.restaurants r
    where r.deleted_at is null
      and r.status = 'active'
      and r.id in (
        select f.restaurant_id
        from public.favorites f
        join public.followers fo on fo.following_id = f.user_id
        where fo.follower_id = auth.uid()

        union

        select rv.restaurant_id
        from public.reviews rv
        join public.followers fo on fo.following_id = rv.user_id
        where fo.follower_id = auth.uid() and rv.deleted_at is null
      )
      and r.id not in (
        select f.restaurant_id from public.favorites f where f.user_id = auth.uid()
        union
        select rv.restaurant_id from public.reviews rv
        where rv.user_id = auth.uid() and rv.deleted_at is null
      )
    order by r.average_rating desc nulls last
    limit p_limit;
end;
$$;

revoke execute on function public.suggest_followed_restaurants(integer) from public;
grant execute on function public.suggest_followed_restaurants(integer) to authenticated;
