-- 냉큼: 포인트 대신 AI 횟수를 더 줘요 (2026-12-31 사용자 결정: 구독 없이 출시, 한 달 기본 10번씩, 미션 다 하면 1번씩, 각각 20번까지)
-- Supabase 대시보드 > SQL Editor 에 이 파일 전체를 붙여 넣고 Run 하면 돼요. 여러 번 실행해도 괜찮아요.
-- 다른 옛 SQL(미션, 포인트, 무료 횟수, 친구 초대, 의견)을 다시 실행하면 옛 규칙으로 돌아가요. 그때는 이 파일을 맨 마지막에 다시 실행해요.
--
-- 바뀌는 것
--   - 오늘 미션 3개를 다 하면 냉장고에 100P 대신 레시피 1번, 영수증 1번을 더 줘요 (냉장고마다 하루 한 번).
--   - 친구 추천·의견 보내기 선물도 1,000P 대신 횟수로 줘요.
--   - 매달 주는 횟수(레시피 10번, 영수증 10번. 영수증은 5번에서 늘려요)를 먼저 쓰고, 다 쓰면 모은 횟수를 써요.
--   - 모은 횟수는 다음 달로 넘어가요. 미션으로는 레시피 20번, 영수증 20번까지만 모여요 (친구·의견 선물은 넘어도 다 줘요).
-- 그대로인 것: 이미 모은 포인트 표와 구독 표는 지우지 않아요. 앱에서만 안 보여요.
--
-- 숫자 바꾸는 법
--   매달 주는 횟수: 아래 2)의 insert into public.ai_limits 줄의 숫자를 바꾸고 다시 실행해요.
--   선물과 모으는 끝: 아래 nk_gift, nk_extra_cap 의 숫자를 바꾸고 다시 실행해요.

-- 1) 숫자 정하는 곳
create or replace function public.nk_gift(p_name text) returns json language sql immutable as $$
  select case p_name
    when 'mission'  then json_build_object('recipe', 1,  'receipt', 1)
    when 'friend'   then json_build_object('recipe', 5,  'receipt', 5)
    when 'feedback' then json_build_object('recipe', 3,  'receipt', 3)
  end $$;
create or replace function public.nk_extra_cap() returns json language sql immutable as $$
  select json_build_object('recipe', 20, 'receipt', 20) $$;

-- 2) 표: 모은 횟수(ai_extra)와 받은 기록(ai_gifts). 앱에서 직접 읽거나 쓸 수 없고 서버 함수로만 바뀌어요.
-- 한 달 횟수: 둘 다 10번 (영수증은 예전에 5번이었어요). 줄이 없으면 만들고, 있으면 이 숫자로 맞춰요.
insert into public.ai_limits(kind, monthly_limit) values ('recipe', 10), ('receipt', 10)
on conflict (kind) do update set monthly_limit = excluded.monthly_limit;
create table if not exists public.ai_extra (
  household_id uuid not null references public.households(id) on delete cascade,
  kind text not null references public.ai_limits(kind),
  left_count int not null default 0 check (left_count >= 0),
  updated_at timestamptz not null default now(),
  primary key (household_id, kind)
);
create table if not exists public.ai_gifts (
  id bigint generated always as identity primary key,
  household_id uuid not null references public.households(id) on delete cascade,
  source text not null check (source in ('mission', 'friend_join', 'friend_invite', 'feedback')),
  key text not null,                     -- 겹침을 막는 열쇠: 미션은 날짜, 친구는 초대 번호, 의견은 'first'
  recipe int not null default 0,
  receipt int not null default 0,
  user_id uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  unique (household_id, source, key)     -- 같은 선물은 한 번만
);
alter table public.ai_extra enable row level security;
alter table public.ai_gifts enable row level security;
revoke all on public.ai_extra from anon, authenticated;
revoke all on public.ai_gifts from anon, authenticated;

-- 3) 횟수 선물하기 (서버 함수 안에서만 불러요)
--    돌려주는 값: 이번에 정말 늘어난 횟수. 이미 줬으면 null
create or replace function public.nk_give_uses(p_household_id uuid, p_source text, p_key text, p_gift text, p_user uuid default null)
returns json language plpgsql security definer set search_path = public as $$
declare
  g json := public.nk_gift(p_gift);
  cap json := public.nk_extra_cap();
  gid bigint;
  k text;
  n int;
  cur int;
  got jsonb := '{}'::jsonb;
begin
  if g is null then raise exception 'BAD_GIFT'; end if;
  insert into public.ai_gifts(household_id, source, key, user_id)
  values (p_household_id, p_source, p_key, p_user)
  on conflict (household_id, source, key) do nothing
  returning id into gid;
  if gid is null then return null; end if;

  foreach k in array array['receipt', 'recipe'] loop   -- 늘 같은 순서로 잠가요
    insert into public.ai_extra(household_id, kind) values (p_household_id, k) on conflict do nothing;
    select left_count into cur from public.ai_extra where household_id = p_household_id and kind = k for update;
    n := (g->>k)::int;
    if p_source = 'mission' then n := greatest(least(n, (cap->>k)::int - cur), 0); end if;
    update public.ai_extra set left_count = left_count + n, updated_at = now()
     where household_id = p_household_id and kind = k;
    got := got || jsonb_build_object(k, n);
  end loop;
  update public.ai_gifts set recipe = (got->>'recipe')::int, receipt = (got->>'receipt')::int where id = gid;
  return got::json;
end; $$;
revoke all on function public.nk_give_uses(uuid, text, text, text, uuid) from public, anon, authenticated;

create or replace function public.nk_feedback_earned(p_household_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.ai_gifts where household_id = p_household_id and source = 'feedback')
      or exists (select 1 from public.point_ledger where household_id = p_household_id and kind = 'bonus' and memo = 'feedback:first') $$;
revoke all on function public.nk_feedback_earned(uuid) from public, anon, authenticated;

-- 1번 쓰기: 매달 주는 횟수를 먼저, 다 썼으면 모은 횟수를 써요. 둘 다 없으면 false
create or replace function public.nk_take_use(p_household_id uuid, p_kind text, p_limit int)
returns boolean language plpgsql security definer set search_path = public as $$
declare m text := public.nk_period_key(p_household_id);
begin
  insert into public.ai_usage(household_id, kind, month, used) values (p_household_id, p_kind, m, 0)
  on conflict (household_id, kind, month) do nothing;
  update public.ai_usage set used = used + 1, updated_at = now()
   where household_id = p_household_id and kind = p_kind and month = m and used < p_limit;
  if found then return true; end if;
  update public.ai_extra set left_count = left_count - 1, updated_at = now()
   where household_id = p_household_id and kind = p_kind and left_count > 0;
  return found;
end; $$;
revoke all on function public.nk_take_use(uuid, text, int) from public, anon, authenticated;

-- 지금 남은 횟수를 서버 답 모양으로
create or replace function public.nk_uses_left(p_household_id uuid, p_kind text, p_limit int)
returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object('used', u.n, 'limit', p_limit, 'extra', e.n, 'left', greatest(p_limit - u.n, 0) + e.n)
    from (select coalesce(max(used), 0) as n from public.ai_usage
           where household_id = p_household_id and kind = p_kind and month = public.nk_period_key(p_household_id)) u,
         (select coalesce(max(left_count), 0) as n from public.ai_extra
           where household_id = p_household_id and kind = p_kind) e $$;
revoke all on function public.nk_uses_left(uuid, text, int) from public, anon, authenticated;

-- 4) 남은 횟수 보기: 모은 횟수(extra)와 선물 숫자도 같이 알려 줘요
create or replace function public.get_ai_credits(p_household_id uuid)
returns json language plpgsql stable security definer set search_path = public as $$
declare
  me uuid := public.nk_require_member(p_household_id);
  unl boolean := public.nk_household_unlimited(p_household_id);
  res jsonb;
begin
  select coalesce(jsonb_object_agg(l.kind, public.nk_uses_left(p_household_id, l.kind, case when unl then 1000000 else l.monthly_limit end)), '{}'::jsonb)
    into res from public.ai_limits l;
  return (res || jsonb_build_object(
    '_resets', to_char(public.nk_period_next(p_household_id), 'YYYY-MM-DD'),
    '_unlimited', unl,
    '_cap', public.nk_extra_cap(),
    '_mission', public.nk_gift('mission'),
    '_friend', public.nk_gift('friend'),
    '_feedback', public.nk_gift('feedback')::jsonb || jsonb_build_object('earned', public.nk_feedback_earned(p_household_id)),
    -- 오늘(한국 날짜) 미션 선물로 받은 횟수. 아직이면 null
    '_today', (select json_build_object('recipe', recipe, 'receipt', receipt) from public.ai_gifts
                where household_id = p_household_id and source = 'mission' and key = public.nk_kst_today()::text)
  ))::json;
end; $$;
revoke all on function public.get_ai_credits(uuid) from public, anon;
grant execute on function public.get_ai_credits(uuid) to authenticated;

-- 5) AI 시작: 모은 횟수까지 더해서 남았는지 봐요 (그 밖은 그대로)
create or replace function public.ai_credit_start(p_household_id uuid, p_kind text, p_request_id uuid)
returns json language plpgsql security definer set search_path = public as $$
declare
  lim int;
  used_now int;
  ext int;
  busy int;
  m text := public.nk_period_key(p_household_id);
  r public.ai_requests%rowtype;
begin
  if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
  if p_request_id is null then raise exception 'BAD_REQUEST'; end if;
  if not exists (select 1 from public.household_members
                  where household_id = p_household_id and user_id = auth.uid()) then
    raise exception 'NOT_A_MEMBER';
  end if;
  select monthly_limit into lim from public.ai_limits where kind = p_kind;
  if lim is null then raise exception 'UNKNOWN_KIND'; end if;
  if public.nk_household_unlimited(p_household_id) then lim := 1000000; end if;

  perform pg_advisory_xact_lock(hashtext('nk_ai:' || p_household_id::text || ':' || p_kind));

  select * into r from public.ai_requests where id = p_request_id;
  if found then
    if r.user_id <> auth.uid() or r.household_id <> p_household_id or r.kind <> p_kind then raise exception 'BAD_REQUEST'; end if;
    if r.status = 'stopped' then return json_build_object('ok', false, 'stopped', true); end if;
    if r.status = 'done' then raise exception 'BAD_REQUEST'; end if;
  end if;

  delete from public.ai_requests where household_id = p_household_id and created_at < now() - interval '40 days';

  select coalesce(max(used), 0) into used_now from public.ai_usage
   where household_id = p_household_id and kind = p_kind and month = m;
  select count(*) into busy from public.ai_requests
   where household_id = p_household_id and kind = p_kind and status = 'working'
     and updated_at > now() - interval '5 minutes' and id <> p_request_id;

  -- 남은 횟수 = 매달 주는 횟수에서 쓴 만큼 뺀 것 + 미션·선물로 모은 횟수
  select coalesce(max(left_count), 0) into ext from public.ai_extra
   where household_id = p_household_id and kind = p_kind;

  if greatest(lim - used_now, 0) + ext - busy <= 0 then
    return json_build_object('ok', false, 'used', used_now, 'limit', lim, 'left', 0,
                             'resets', to_char(public.nk_period_next(p_household_id), 'YYYY-MM-DD'));
  end if;

  insert into public.ai_requests(id, household_id, user_id, kind)
  values (p_request_id, p_household_id, auth.uid(), p_kind)
  on conflict (id) do update set updated_at = now();

  return json_build_object('ok', true, 'used', used_now, 'limit', lim,
                           'left', greatest(greatest(lim - used_now, 0) + ext - busy - 1, 0));
end; $$;

-- 6) AI 성공: 매달 주는 횟수 먼저, 다 썼으면 모은 횟수에서 1번 빼요 (그 밖은 그대로)
create or replace function public.ai_credit_finish(p_request_id uuid, p_result jsonb default null)
returns json language plpgsql security definer set search_path = public as $$
declare
  r public.ai_requests%rowtype;
  lim int;
begin
  if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
  select * into r from public.ai_requests where id = p_request_id and user_id = auth.uid() for update;
  if not found then raise exception 'BAD_REQUEST'; end if;
  if r.status = 'stopped' then return json_build_object('ok', false, 'stopped', true); end if;

  select monthly_limit into lim from public.ai_limits where kind = r.kind;
  if public.nk_household_unlimited(r.household_id) then lim := 1000000; end if;

  if r.status <> 'done' then
    update public.ai_requests set status = 'done', result = p_result, updated_at = now() where id = r.id;
    -- 시작할 때 남아 있었으니 결과는 꼭 줘요. 그 사이 다른 가족이 마지막 한 번을 썼으면 그냥 넘어가요.
    perform public.nk_take_use(r.household_id, r.kind, lim);
  end if;
  return (public.nk_uses_left(r.household_id, r.kind, lim) || '{"ok": true}'::jsonb)::json;
end; $$;

-- 옛 방식(한 번에 빼기)도 모은 횟수를 같이 써요
create or replace function public.use_ai_credit(p_household_id uuid, p_kind text)
returns json language plpgsql security definer set search_path = public as $$
declare
  me uuid := public.nk_require_member(p_household_id);
  lim int;
  took boolean;
begin
  select monthly_limit into lim from public.ai_limits where kind = p_kind;
  if lim is null then raise exception 'UNKNOWN_KIND'; end if;
  if public.nk_household_unlimited(p_household_id) then lim := 1000000; end if;
  took := public.nk_take_use(p_household_id, p_kind, lim);
  return (public.nk_uses_left(p_household_id, p_kind, lim) || jsonb_build_object('ok', took,
           'resets', to_char(public.nk_period_next(p_household_id), 'YYYY-MM-DD')))::json;
end; $$;

revoke all on function public.ai_credit_start(uuid, text, uuid) from public, anon;
revoke all on function public.ai_credit_finish(uuid, jsonb) from public, anon;
revoke all on function public.use_ai_credit(uuid, text) from public, anon;
grant execute on function public.ai_credit_start(uuid, text, uuid) to authenticated;
grant execute on function public.ai_credit_finish(uuid, jsonb) to authenticated;
grant execute on function public.use_ai_credit(uuid, text) to authenticated;

-- 7) 미션 3가지를 다 하면 100P 대신 횟수를 줘요. 누가 했든 냉장고 기준, 하루 한 번.
create or replace function public.record_mission_step(p_household_id uuid, p_step text, p_day date default null)
returns json language plpgsql security definer set search_path = public as $$
declare
  me uuid := public.nk_require_member(p_household_id);
  today date := public.nk_kst_today();
  d date := coalesce(p_day, today);
  n int;
  g json;
begin
  if p_step not in ('new', 'used', 'check') then raise exception 'UNKNOWN_STEP'; end if;
  if d > today or d < today - 1 then
    return json_build_object('ok', false, 'reason', 'DAY_CLOSED', 'day', d, 'today', today);
  end if;

  -- 가족이 같은 순간에 2번째·3번째를 끝내도 한 명씩 세요
  perform pg_advisory_xact_lock(hashtext('nk_mission:' || p_household_id::text));
  insert into public.mission_steps(household_id, day, user_id, step)
  values (p_household_id, d, me, p_step)
  on conflict do nothing;
  select count(distinct step) into n from public.mission_steps
   where household_id = p_household_id and day = d;

  if n >= 3 then g := public.nk_give_uses(p_household_id, 'mission', d::text, 'mission', me); end if;

  return json_build_object(
    'ok', true, 'day', d, 'steps_done', n, 'earned', 0,   -- earned는 옛 앱이 읽던 포인트 칸
    'gift', g,                                            -- 이번에 새로 받은 횟수 (이미 받았으면 null)
    'day_earned', exists (select 1 from public.ai_gifts
                           where household_id = p_household_id and source = 'mission' and key = d::text));
end; $$;
revoke all on function public.record_mission_step(uuid, text, date) from public, anon;
grant execute on function public.record_mission_step(uuid, text, date) to authenticated;

-- 8) 친구 추천: 1,000P 대신 횟수 (누가 받는지, 한 달 3명까지는 그대로)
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
  perform public.nk_give_uses(p_friend_household, 'friend_join', r.id::text, 'friend', r.friend_user_id);

  if r.inviter_household_id is not null then
    perform pg_advisory_xact_lock(hashtext('nk_friend:' || r.inviter_household_id::text));
    select count(*) into n from public.friend_invites
     where inviter_household_id = r.inviter_household_id
       and (inviter_paid_at at time zone 'Asia/Seoul') >= date_trunc('month', now() at time zone 'Asia/Seoul');
    if n < public.nk_friend_month_cap() then
      update public.friend_invites set inviter_paid_at = now() where id = r.id;
      perform public.nk_give_uses(r.inviter_household_id, 'friend_invite', r.id::text, 'friend', r.inviter_user_id);
    end if;
  end if;
  return true;
end; $$;
revoke all on function public.nk_friend_settle(uuid) from public, anon, authenticated;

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
    'days', public.nk_friend_days(),
    'gift', public.nk_gift('friend'));
end; $$;
revoke all on function public.peek_friend_invite(text) from public;
grant execute on function public.peek_friend_invite(text) to anon, authenticated;

-- 9) 의견 보내기: 처음 한 번 1,000P 대신 횟수. app_feedback.earned 는 선물을 준 의견이면 1, 아니면 0이에요.
create or replace function public.send_feedback(p_household_id uuid, p_request_id uuid, p_body text)
returns json language plpgsql security definer set search_path = public as $$
declare
  me uuid := public.nk_require_member(p_household_id);
  t text := btrim(coalesce(p_body, ''), E' \t\r\n');
  w public.point_wallets;
  f public.app_feedback;
  g json;
begin
  if p_request_id is null then raise exception 'REQUEST_ID_REQUIRED'; end if;
  if char_length(regexp_replace(t, '\s', '', 'g')) < 10 then return json_build_object('ok', false, 'reason', 'TOO_SHORT'); end if;
  if char_length(t) > 1000 then return json_build_object('ok', false, 'reason', 'TOO_LONG'); end if;

  w := public.nk_lock_wallet(p_household_id);   -- 가족이 동시에 보내도 한 명씩

  select * into f from public.app_feedback where request_id = p_request_id;
  if f.id is not null then
    if f.user_id <> me then raise exception 'REQUEST_ID_REUSED'; end if;
    return json_build_object('ok', true, 'again', true, 'earned', f.earned, 'balance', w.balance,
                             'gift', case when f.earned > 0 then public.nk_gift('feedback') end);
  end if;

  if (select count(*) from public.app_feedback
       where user_id = me and created_at > now() - interval '24 hours') >= 5 then
    return json_build_object('ok', false, 'reason', 'TOO_MANY');
  end if;

  -- 처음 한 번만. 전에 의견 포인트(1,000P)를 받은 냉장고도 이미 받은 거예요.
  if not public.nk_feedback_earned(p_household_id) then
    g := public.nk_give_uses(p_household_id, 'feedback', 'first', 'feedback', me);
  end if;
  insert into public.app_feedback(body, earned, household_id, user_id, request_id)
  values (t, case when g is null then 0 else 1 end, p_household_id, me, p_request_id);

  return json_build_object('ok', true, 'earned', case when g is null then 0 else 1 end, 'balance', w.balance, 'gift', g);
end; $$;
revoke all on function public.send_feedback(uuid, uuid, text) from public, anon;
grant execute on function public.send_feedback(uuid, uuid, text) to authenticated;

notify pgrst, 'reload schema';
-- 확인: 맨 아래에 ok 한 줄이 보이면 설치 완료예요.
select 'ok' as "횟수로 바꾸기";
