-- 냉큼: 친구 초대하면 포인트 (2026-12-26 사용자 결정)
-- Supabase 대시보드 > SQL Editor 에 이 파일 전체를 붙여 넣고 Run 하면 돼요. 여러 번 실행해도 괜찮아요.
-- 먼저 보너스 포인트 SQL(20261226_bonus_points.sql)을 실행한 뒤에 실행해요.
--
-- 이 파일을 다시 실행했으면 20261228_friend_signup.sql(가입만 해도 바로 1,000P)도 이어서 다시 실행해요.
--
-- 규칙 (12-28에 미션 7일 조건은 없어졌어요)
--   - 냉큼을 처음 쓰는 친구가 새 냉장고를 만들고 미션을 7일 하면, 친구 냉장고와 초대한 냉장고에 1,000P씩.
--     (미션을 한 날 = 미션 3개를 다 해서 100P를 받은 날. 7일이 이어지지 않아도 돼요)
--   - 초대한 냉장고는 한 달(한국 시간)에 3명 몫까지. 넘어도 친구는 1,000P를 받아요.
--   - 가입만으로는 포인트가 없어요.
--   - 가족 초대 번호(6자리, 같은 냉장고를 함께 써요)와 달라요. 친구 번호는 8자리이고, 냉장고 내용은 서로 볼 수 없어요.
--
-- 막은 것
--   1) 자기 자신 초대: 가입한 지 7일이 지났거나, 다른 냉장고에 들어가 있거나, 다른 냉장고에서 미션을 한 계정은 친구가 될 수 없어요.
--   2) 한 사람·한 냉장고는 초대를 한 번만 받아요. 서로 초대하기도 안 돼요.
--   3) 두 냉장고를 함께 쓰는 사람이 있으면 그동안은 포인트를 주지 않아요.
--   4) 같은 초대로 두 번 주지 않아요 (초대 줄을 잠그고 + 보너스 열쇠 두 겹).

create or replace function public.nk_friend_points() returns int language sql immutable as $$ select 1000 $$;
create or replace function public.nk_friend_days() returns int language sql immutable as $$ select 7 $$;
create or replace function public.nk_friend_month_cap() returns int language sql immutable as $$ select 3 $$;

-- ─────────────────────────────────────────────
-- 1) 표
-- ─────────────────────────────────────────────

-- 친구 초대 번호: 냉장고와 사람마다 하나 (초대장에 보낸 사람 이름이 맞게 나오도록). 기한은 없어요.
create table if not exists public.friend_codes (
  code text primary key,
  household_id uuid not null references public.households(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  unique (household_id, user_id)
);

-- 초대로 시작한 친구: 친구 한 명에 한 줄
create table if not exists public.friend_invites (
  id uuid primary key default gen_random_uuid(),
  inviter_household_id uuid references public.households(id) on delete set null,
  inviter_user_id uuid references auth.users(id) on delete set null,
  friend_household_id uuid unique references public.households(id) on delete set null,
  friend_user_id uuid unique references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  done_at timestamptz,          -- 친구가 7일을 채워 포인트를 받은 때
  inviter_paid_at timestamptz   -- 초대한 냉장고도 받은 때 (그 달 3명을 넘었으면 빈칸)
);
create index if not exists friend_invites_inviter_idx on public.friend_invites(inviter_household_id);

alter table public.friend_codes enable row level security;
alter table public.friend_invites enable row level security;
revoke all on public.friend_codes, public.friend_invites from anon, authenticated;

-- ─────────────────────────────────────────────
-- 2) 안에서만 쓰는 함수
-- ─────────────────────────────────────────────

-- 친구 초대를 받을 수 있는지. 받을 수 있으면 빈칸(null), 아니면 이유.
create or replace function public.nk_friend_block(p_household_id uuid, p_user uuid)
returns text language plpgsql stable security definer set search_path = public as $$
begin
  if exists (select 1 from public.friend_invites
              where friend_user_id = p_user or friend_household_id = p_household_id) then
    return 'ALREADY';
  end if;
  if not exists (select 1 from auth.users where id = p_user and created_at > now() - interval '7 days')
     -- 냉장고도 가입한 뒤에 만든 새것이어야 해요 (오래 쓰던 냉장고를 새 계정에 넘겨 바로 받는 것을 막아요)
     or not exists (select 1 from public.households h join auth.users u on u.id = p_user
                     where h.id = p_household_id and h.created_by = p_user and h.created_at >= u.created_at)
     or exists (select 1 from public.household_members where user_id = p_user and household_id <> p_household_id)
     or exists (select 1 from public.mission_steps where user_id = p_user and household_id <> p_household_id) then
    return 'NOT_NEW';
  end if;
  return null;
end; $$;

-- 두 냉장고를 함께 쓰는 사람이 있는지
create or replace function public.nk_friend_shared(p_a uuid, p_b uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.household_members a
                   join public.household_members b on b.user_id = a.user_id
                  where a.household_id = p_a and b.household_id = p_b)
$$;

create or replace function public.nk_friend_days_done(p_household_id uuid)
returns int language sql stable security definer set search_path = public as $$
  select count(*)::int from public.point_ledger where household_id = p_household_id and kind = 'mission_day'
$$;

-- 이 냉장고가 초대로 시작했고 7일을 채웠으면 두 냉장고에 포인트를 줘요. 여러 번 불러도 한 번만 줘요.
create or replace function public.nk_friend_settle(p_friend_household uuid)
returns boolean language plpgsql security definer set search_path = public as $$
declare
  r public.friend_invites;
  n int;
begin
  if not exists (select 1 from public.friend_invites
                  where friend_household_id = p_friend_household and done_at is null) then
    return false;
  end if;
  if public.nk_friend_days_done(p_friend_household) < public.nk_friend_days() then return false; end if;

  -- 잠그는 순서는 늘 같아요: 친구 지갑 → 초대 줄 → 초대한 냉장고
  perform public.nk_lock_wallet(p_friend_household);
  select * into r from public.friend_invites
   where friend_household_id = p_friend_household and done_at is null for update;
  if r.id is null then return false; end if;
  if r.inviter_household_id is not null
     and public.nk_friend_shared(r.inviter_household_id, p_friend_household) then
    return false;
  end if;

  update public.friend_invites set done_at = now() where id = r.id;
  perform public.nk_give_bonus(p_friend_household, 'friend_join', r.id::text, public.nk_friend_points(), r.friend_user_id);

  if r.inviter_household_id is not null then
    perform pg_advisory_xact_lock(hashtext('nk_friend:' || r.inviter_household_id::text));
    select count(*) into n from public.friend_invites
     where inviter_household_id = r.inviter_household_id
       and (inviter_paid_at at time zone 'Asia/Seoul') >= date_trunc('month', now() at time zone 'Asia/Seoul');
    if n < public.nk_friend_month_cap() then
      update public.friend_invites set inviter_paid_at = now() where id = r.id;
      perform public.nk_give_bonus(r.inviter_household_id, 'friend_invite', r.id::text, public.nk_friend_points(), r.inviter_user_id);
    end if;
  end if;
  return true;
end; $$;

-- 미션 100P가 들어올 때마다 7일을 채웠는지 봐요.
-- 여기서 문제가 생겨도 미션 100P는 그대로 들어가요. 초대 포인트는 다음 미션 때나 초대 창을 열 때 다시 넣어요.
create or replace function public.nk_friend_on_mission()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  begin
    perform public.nk_friend_settle(new.household_id);
  exception when others then
    raise warning 'nk_friend_settle: %', sqlerrm;
  end;
  return null;
end; $$;
drop trigger if exists nk_friend_on_mission on public.point_ledger;
create trigger nk_friend_on_mission after insert on public.point_ledger
for each row when (new.kind = 'mission_day') execute function public.nk_friend_on_mission();

revoke all on function public.nk_friend_block(uuid, uuid) from public, anon, authenticated;
revoke all on function public.nk_friend_shared(uuid, uuid) from public, anon, authenticated;
revoke all on function public.nk_friend_days_done(uuid) from public, anon, authenticated;
revoke all on function public.nk_friend_settle(uuid) from public, anon, authenticated;
revoke all on function public.nk_friend_on_mission() from public, anon, authenticated;

-- ─────────────────────────────────────────────
-- 3) 앱이 부르는 함수
-- ─────────────────────────────────────────────

-- 친구 초대 창: 내 번호와 지금까지의 결과. 친구 냉장고 내용이나 이름은 보내지 않고 사람 수만 보내요.
create or replace function public.get_friend_invite(p_household_id uuid)
returns json language plpgsql volatile security definer set search_path = public as $$
declare
  me uuid := public.nk_require_member(p_household_id);
  my_code text;
  tries int := 0;
  f public.friend_invites;
begin
  loop
    select code into my_code from public.friend_codes where household_id = p_household_id and user_id = me;
    exit when my_code is not null;
    tries := tries + 1;
    if tries > 10 then raise exception 'CODE_FAILED'; end if;
    insert into public.friend_codes(code, household_id, user_id)
    values (public.nk_random_code() || left(public.nk_random_code(), 2), p_household_id, me)
    on conflict do nothing;
  end loop;

  perform public.nk_friend_settle(p_household_id);
  select * into f from public.friend_invites where friend_household_id = p_household_id;

  return json_build_object(
    'code', my_code,
    'points', public.nk_friend_points(),
    'days', public.nk_friend_days(),
    'month_cap', public.nk_friend_month_cap(),
    'month_paid', (select count(*) from public.friend_invites
                    where inviter_household_id = p_household_id
                      and (inviter_paid_at at time zone 'Asia/Seoul') >= date_trunc('month', now() at time zone 'Asia/Seoul')),
    'started', (select count(*) from public.friend_invites where inviter_household_id = p_household_id),
    'done', (select count(*) from public.friend_invites where inviter_household_id = p_household_id and done_at is not null),
    -- 이 냉장고가 친구 초대로 시작했으면
    'joined', case when f.id is null then null else json_build_object(
                'days_done', least(public.nk_friend_days_done(p_household_id), public.nk_friend_days()),
                'done', f.done_at is not null,
                'shared', f.done_at is null and f.inviter_household_id is not null
                          and public.nk_friend_shared(f.inviter_household_id, p_household_id)) end
  );
end; $$;

-- 초대장 미리보기 (로그인 전에도 "기호님이 냉큼을 추천했어요"를 보여 주려고 이름만 보내요)
create or replace function public.peek_friend_invite(p_code text)
returns json language plpgsql stable security definer set search_path = public as $$
declare
  c public.friend_codes;
begin
  select * into c from public.friend_codes
   where code = upper(regexp_replace(coalesce(p_code, ''), '[^A-Za-z0-9]', '', 'g'));
  if c.code is null or not exists (select 1 from public.household_members
                                    where household_id = c.household_id and user_id = c.user_id) then
    return json_build_object('status', 'invalid');
  end if;
  return json_build_object(
    'status', 'ok',
    'inviter_name', (select nullif(trim(raw_user_meta_data->>'name'), '') from auth.users where id = c.user_id),
    'points', public.nk_friend_points(),
    'days', public.nk_friend_days());
end; $$;

-- 친구 초대로 시작하기: 새로 가입한 사람이 새 냉장고를 만든 뒤 앱이 불러요.
create or replace function public.claim_friend_invite(p_household_id uuid, p_code text)
returns json language plpgsql security definer set search_path = public as $$
declare
  me uuid := public.nk_require_member(p_household_id);
  c public.friend_codes;
  mine public.friend_invites;
  why text;
  new_id uuid;
begin
  select * into c from public.friend_codes
   where code = upper(regexp_replace(coalesce(p_code, ''), '[^A-Za-z0-9]', '', 'g'));
  if c.code is null or not exists (select 1 from public.household_members
                                    where household_id = c.household_id and user_id = c.user_id) then
    return json_build_object('ok', false, 'reason', 'INVALID');
  end if;
  if c.user_id = me or public.nk_friend_shared(c.household_id, p_household_id) then
    return json_build_object('ok', false, 'reason', 'SELF');
  end if;
  -- 이미 이 초대로 시작했으면 그대로 됐다고 알려요 (인터넷이 느려 같은 요청이 두 번 온 경우).
  -- 시작한 냉장고를 지우고 새로 만들었으면 새 냉장고로 이어 줘요.
  select * into mine from public.friend_invites where friend_user_id = me for update;
  if mine.done_at is null and mine.inviter_household_id = c.household_id
     and (mine.friend_household_id = p_household_id
          or (mine.friend_household_id is null
              and exists (select 1 from public.households where id = p_household_id and created_by = me and created_at >= mine.created_at)
              and not exists (select 1 from public.friend_invites where friend_household_id = p_household_id))) then
    update public.friend_invites set friend_household_id = p_household_id where id = mine.id;
    return json_build_object('ok', true, 'again', true, 'points', public.nk_friend_points(), 'days', public.nk_friend_days());
  end if;
  why := public.nk_friend_block(p_household_id, me);
  if why is null and exists (select 1 from public.friend_invites
                              where inviter_household_id = p_household_id and friend_household_id = c.household_id) then
    why := 'NOT_NEW';   -- 내가 초대한 친구가 다시 나를 초대할 수는 없어요
  end if;
  if why is not null then return json_build_object('ok', false, 'reason', why); end if;

  insert into public.friend_invites(inviter_household_id, inviter_user_id, friend_household_id, friend_user_id)
  values (c.household_id, c.user_id, p_household_id, me)
  on conflict do nothing
  returning id into new_id;
  if new_id is null then return json_build_object('ok', false, 'reason', 'ALREADY'); end if;

  perform public.nk_friend_settle(p_household_id);
  return json_build_object('ok', true, 'points', public.nk_friend_points(), 'days', public.nk_friend_days());
end; $$;

revoke all on function public.get_friend_invite(uuid) from public, anon;
revoke all on function public.peek_friend_invite(text) from public;
revoke all on function public.claim_friend_invite(uuid, text) from public, anon;
grant execute on function public.get_friend_invite(uuid) to authenticated;
grant execute on function public.peek_friend_invite(text) to anon, authenticated;
grant execute on function public.claim_friend_invite(uuid, text) to authenticated;

-- 확인: 맨 아래에 ok 한 줄이 보이면 설치 완료예요.
select 'ok' as "친구 초대 설치";
