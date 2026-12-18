-- 미션을 냉장고 기준으로 세요 (사용자 결정 2026-12-18)
-- "가족 중 한 명이 하면 다 같이 끝난 거로. 냉장고 기준이니까"
-- 전에는 한 사람이 미션 3개를 다 해야 100P였어요.
-- 이제는 같은 냉장고 가족이 나눠서 해도(내가 ①, 가족이 ②③) 3가지가 모이면 그날 100P예요.
-- 밤 9시 미션 알림도 냉장고 미션 3가지가 다 끝났으면 가족 모두에게 안 보내요.
-- 여러 번 실행해도 괜찮아요(create or replace).

-- 1) 미션 하나 했어요 → 냉장고에서 그날 끝낸 미션 종류(new/used/check)를 세요
create or replace function public.record_mission_step(p_household_id uuid, p_step text, p_day date default null)
returns json language plpgsql security definer set search_path = public as $$
declare
  me uuid := public.nk_require_member(p_household_id);
  today date := public.nk_kst_today();
  d date := coalesce(p_day, today);
  n int;
  earned int := 0;
  nb int;
  w public.point_wallets;
begin
  if p_step not in ('new', 'used', 'check') then raise exception 'UNKNOWN_STEP'; end if;
  if d > today or d < today - 1 then
    return json_build_object('ok', false, 'reason', 'DAY_CLOSED', 'day', d, 'today', today);
  end if;

  insert into public.mission_steps(household_id, day, user_id, step)
  values (p_household_id, d, me, p_step)
  on conflict do nothing;

  -- 누가 했든 냉장고 기준으로 종류만 세요
  select count(distinct step) into n from public.mission_steps
   where household_id = p_household_id and day = d;

  if n >= 3 then
    w := public.nk_lock_wallet(p_household_id);   -- 가족이 동시에 끝내도 한 명씩
    if not exists (select 1 from public.point_ledger
                    where household_id = p_household_id and kind = 'mission_day' and day = d) then
      nb := public.nk_points_move(p_household_id, public.nk_day_points(), 'mission_day', d, null, me, null);
      earned := public.nk_day_points();
    end if;
  end if;

  return json_build_object(
    'ok', true, 'day', d, 'steps_done', n, 'earned', earned,
    'day_earned', exists (select 1 from public.point_ledger
                           where household_id = p_household_id and kind = 'mission_day' and day = d),
    'balance', coalesce((select balance from public.point_wallets where household_id = p_household_id), 0));
end; $$;

revoke all on function public.record_mission_step(uuid, text, date) from public, anon;
grant execute on function public.record_mission_step(uuid, text, date) to authenticated;

-- 2) 밤 9시 미션 알림: 냉장고 미션 3가지가 다 끝났으면 안 보내요 (소비기한 알림은 그대로)
create or replace function public.push_targets(p_kind text)
returns table(endpoint text, p256dh text, auth text, names text[], empty boolean)
language plpgsql stable security definer set search_path = public as $$
declare
  today date := public.nk_kst_today();
begin
  if p_kind = 'daily' then
    return query
      select s.endpoint, s.p256dh, s.auth, null::text[],
             coalesce(jsonb_array_length(case when jsonb_typeof(h.state->'inventory') = 'array' then h.state->'inventory' end), 0) = 0
        from public.push_subscriptions s
        join public.household_members m on m.household_id = s.household_id and m.user_id = s.user_id
        join public.households h on h.id = s.household_id
       where (select count(distinct ms.step) from public.mission_steps ms
               where ms.household_id = s.household_id and ms.day = today) < 3;
  elsif p_kind = 'expiry' then
    return query
      with soon as (
        select h.id as household_id,
               array_agg(it->>'name' order by it->>'expiry', it->>'name') as names
          from public.households h
          cross join lateral jsonb_array_elements(
            case when jsonb_typeof(h.state->'inventory') = 'array' then h.state->'inventory' else '[]'::jsonb end) it
         where coalesce(it->>'expiry', '') ~ '^\d{4}-\d{2}-\d{2}$'
           and (it->>'expiry')::date between today and today + 1
           and coalesce(it->>'qty', '') ~ '^-?\d+(\.\d+)?$'
           and (it->>'qty')::numeric > 0
           and exists (select 1 from public.push_subscriptions s where s.household_id = h.id)
         group by h.id
      )
      select s.endpoint, s.p256dh, s.auth, soon.names, false
        from public.push_subscriptions s
        join soon on soon.household_id = s.household_id
        join public.household_members m on m.household_id = s.household_id and m.user_id = s.user_id;
  else
    raise exception 'UNKNOWN_KIND';
  end if;
end; $$;
