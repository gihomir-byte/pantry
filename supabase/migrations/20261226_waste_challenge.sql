-- 냉큼: 7일 냉장고 파먹기 챌린지 (2026-12-26)
-- Supabase 대시보드 > SQL Editor 에 이 파일 전체를 붙여 넣고 Run 하면 돼요. 여러 번 실행해도 괜찮아요.
-- 먼저 보너스 포인트 SQL(20261226_bonus_points.sql)을 실행해 주세요. 거기 있는 nk_give_bonus 로 포인트를 줘요.
--
-- 규칙
--   - 재료가 5개 이상인 냉장고만 시작할 수 있어요 (빈 냉장고가 저절로 성공하지 않게).
--   - 시작한 날을 1일째로 세서 7일. 날짜는 서버 시계의 한국 날짜예요.
--   - 성공 조건 3가지: 버린 재료 0개 / 다 먹은 재료 3가지 이상 / 오늘의 미션 3개를 다 한 날 5일 이상.
--     미션 날짜는 서버가 적어 둔 mission_steps로 세요 (앱을 안 쓰면 성공할 수 없어요).
--     버린 재료·다 먹은 재료는 냉장고 기록(households.state.activity)으로 세요. [되돌리기]를 누르면 기록도 빠져요.
--   - 성공하면 500P. 냉장고 하나가 한 달에 한 번만 받아요 (시작한 날의 달 기준).
--   - 버린 재료가 생기면 바로 다시 시작할 수 있어요. 성공한 달에는 다음 달 1일부터 다시 할 수 있어요.

create or replace function public.nk_challenge_points()   returns int language sql immutable as $$ select 500 $$;
create or replace function public.nk_challenge_items()    returns int language sql immutable as $$ select 5 $$;
create or replace function public.nk_challenge_ate()      returns int language sql immutable as $$ select 3 $$;
create or replace function public.nk_challenge_missions() returns int language sql immutable as $$ select 5 $$;

create table if not exists public.waste_challenges (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households(id) on delete cascade,
  start_day date not null,
  end_day date not null,                -- 마지막 날 (start_day + 6)
  started_at timestamptz not null default now(),
  started_by uuid references auth.users(id) on delete set null,
  status text not null default 'running' check (status in ('running', 'won', 'lost', 'stopped')),  -- stopped: 버린 재료가 생겨 다시 시작함
  waste int, ate int, mission_days int, -- 끝났을 때의 결과
  ate_names text[],
  settled_at timestamptz,
  check (end_day = start_day + 6),
  check ((status = 'running') = (settled_at is null))
);
-- 냉장고 하나에 진행 중인 챌린지는 하나만
create unique index if not exists waste_challenges_one_running
  on public.waste_challenges(household_id) where status = 'running';
create index if not exists waste_challenges_household_idx
  on public.waste_challenges(household_id, started_at desc);

-- 앱에서 표를 직접 읽거나 쓸 수 없어요. 아래 함수로만.
alter table public.waste_challenges enable row level security;
revoke all on public.waste_challenges from anon, authenticated;

-- ── 안에서만 쓰는 함수 ──

-- 이 챌린지 7일 동안의 기록을 세요
create or replace function public.nk_challenge_count(p_id uuid)
returns table(waste int, ate int, mission_days int, ate_names text[])
language sql stable security definer set search_path = public as $$
  with c as (select * from public.waste_challenges where id = p_id),
  acts as (
    select a->>'type' as type, a->>'item' as item, coalesce(nullif(a->>'base', ''), a->>'item') as base
      from c
      join public.households h on h.id = c.household_id
      cross join lateral jsonb_array_elements(
        case when jsonb_typeof(h.state->'activity') = 'array' then h.state->'activity' else '[]'::jsonb end) a
     where a->>'type' in ('discard', 'used_up')
       and case when coalesce(a->>'t', '') ~ '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d+)?Z$'
                then (a->>'t')::timestamptz >= c.started_at
                 and (a->>'t')::timestamptz < ((c.end_day + 1)::timestamp at time zone 'Asia/Seoul')
                else false end
  ),
  days as (
    select m.day from public.mission_steps m join c on c.household_id = m.household_id
     where m.day between c.start_day and c.end_day
     group by m.day having count(distinct m.step) >= 3
  )
  select (select count(*) from acts where type = 'discard')::int,
         (select count(distinct base) from acts where type = 'used_up')::int,
         (select count(*) from days)::int,
         (select coalesce(array_agg(item order by item), '{}') from (select distinct on (base) base, item from acts where type = 'used_up' and item is not null order by base, item) x);
$$;

-- 냉장고에 지금 있는 재료 수
create or replace function public.nk_fridge_items(p_household_id uuid)
returns int language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_array_length(case when jsonb_typeof(state->'inventory') = 'array' then state->'inventory' end), 0)
    from public.households where id = p_household_id
$$;

-- ── 앱에서 부르는 함수 ──

-- 지금 상태: 진행 중인 것(current), 마지막으로 끝난 것(last), 이번 달에 이미 성공했는지(won_month)
create or replace function public.get_waste_challenge(p_household_id uuid)
returns json language plpgsql stable security definer set search_path = public as $$
declare
  me uuid := public.nk_require_member(p_household_id);
  today date := public.nk_kst_today();
begin
  return json_build_object(
    'today', today,
    'points', public.nk_challenge_points(),
    'need_items', public.nk_challenge_items(),
    'need_ate', public.nk_challenge_ate(),
    'need_missions', public.nk_challenge_missions(),
    'won_month', exists (select 1 from public.waste_challenges
                          where household_id = p_household_id and status = 'won'
                            and date_trunc('month', start_day) = date_trunc('month', today)),
    'current', (select json_build_object('id', c.id, 'start_day', c.start_day, 'end_day', c.end_day, 'started_at', c.started_at,
                         'waste', n.waste, 'ate', n.ate, 'mission_days', n.mission_days)
                  from public.waste_challenges c cross join lateral public.nk_challenge_count(c.id) n
                 where c.household_id = p_household_id and c.status = 'running'),
    'last', (select json_build_object('id', c.id, 'start_day', c.start_day, 'end_day', c.end_day, 'status', c.status,
                      'waste', c.waste, 'ate', c.ate, 'mission_days', c.mission_days, 'ate_names', c.ate_names)
               from public.waste_challenges c
              where c.household_id = p_household_id and c.status in ('won', 'lost')
              order by c.started_at desc limit 1));
end; $$;

-- [도전하기]
create or replace function public.start_waste_challenge(p_household_id uuid)
returns json language plpgsql security definer set search_path = public as $$
declare
  me uuid := public.nk_require_member(p_household_id);
  today date := public.nk_kst_today();
  c public.waste_challenges;
  n record;
begin
  perform public.nk_lock_wallet(p_household_id);    -- 가족이 동시에 눌러도 한 명씩

  select * into c from public.waste_challenges where household_id = p_household_id and status = 'running' for update;
  if c.id is not null then
    if today > c.end_day then return json_build_object('ok', false, 'reason', 'NEED_SETTLE'); end if;
    select * into n from public.nk_challenge_count(c.id);
    if n.waste = 0 then return json_build_object('ok', true, 'again', true); end if;   -- 이미 하는 중
  end if;

  if exists (select 1 from public.waste_challenges
              where household_id = p_household_id and status = 'won'
                and date_trunc('month', start_day) = date_trunc('month', today)) then
    return json_build_object('ok', false, 'reason', 'WON_THIS_MONTH');
  end if;
  if public.nk_fridge_items(p_household_id) < public.nk_challenge_items() then
    return json_build_object('ok', false, 'reason', 'NOT_ENOUGH_ITEMS', 'need', public.nk_challenge_items());
  end if;

  if c.id is not null then
    update public.waste_challenges
       set status = 'stopped', settled_at = now(), waste = n.waste, ate = n.ate, mission_days = n.mission_days, ate_names = n.ate_names
     where id = c.id;
  end if;
  insert into public.waste_challenges(household_id, start_day, end_day, started_by)
  values (p_household_id, today, today + 6, me);
  return json_build_object('ok', true);
end; $$;

-- 7일이 지난 챌린지의 결과를 정해요. 성공이면 포인트도 여기서 줘요. 두 번 불러도 한 번만 처리해요.
create or replace function public.settle_waste_challenge(p_household_id uuid)
returns json language plpgsql security definer set search_path = public as $$
declare
  me uuid := public.nk_require_member(p_household_id);
  c public.waste_challenges;
  n record;
  won boolean;
begin
  perform public.nk_lock_wallet(p_household_id);
  select * into c from public.waste_challenges where household_id = p_household_id and status = 'running' for update;
  if c.id is null then return json_build_object('ok', false, 'reason', 'NO_CHALLENGE'); end if;
  if public.nk_kst_today() <= c.end_day then return json_build_object('ok', false, 'reason', 'NOT_YET'); end if;

  select * into n from public.nk_challenge_count(c.id);
  won := n.waste = 0 and n.ate >= public.nk_challenge_ate() and n.mission_days >= public.nk_challenge_missions();
  -- 미션은 다음 날까지 늦게 들어올 수 있어요(인터넷 끊김). 아직 모자라면 하루 더 기다렸다가 정해요
  if not won and n.waste = 0 and public.nk_kst_today() = c.end_day + 1 then
    return json_build_object('ok', false, 'reason', 'WAIT_LATE');
  end if;
  update public.waste_challenges
     set status = case when won then 'won' else 'lost' end, settled_at = now(),
         waste = n.waste, ate = n.ate, mission_days = n.mission_days, ate_names = n.ate_names
   where id = c.id;
  if won then
    -- 열쇠가 달마다 하나라서 같은 달에 두 번 줄 수 없어요
    perform public.nk_give_bonus(p_household_id, 'waste_challenge', to_char(c.start_day, 'YYYY-MM'), public.nk_challenge_points(), me);
  end if;
  return json_build_object('ok', true, 'won', won);
end; $$;

revoke all on function public.nk_challenge_count(uuid) from public, anon, authenticated;
revoke all on function public.nk_fridge_items(uuid) from public, anon, authenticated;
revoke all on function public.get_waste_challenge(uuid) from public, anon;
revoke all on function public.start_waste_challenge(uuid) from public, anon;
revoke all on function public.settle_waste_challenge(uuid) from public, anon;
grant execute on function public.get_waste_challenge(uuid) to authenticated;
grant execute on function public.start_waste_challenge(uuid) to authenticated;
grant execute on function public.settle_waste_challenge(uuid) to authenticated;
