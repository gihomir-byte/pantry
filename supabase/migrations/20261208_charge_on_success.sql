-- 냉큼: 무료 횟수는 "성공했을 때만" 빠지게 바꾸기 (2026-12-08)
-- · 전에는 AI를 부르기 전에 먼저 1번을 빼고, 실패하면 돌려줬어요.
--   그래서 [그만하기]를 눌러도 서버는 끝까지 일해서 1번이 빠졌고,
--   서버가 중간에 멈추면(시간 초과 등) 돌려주지 못했어요.
-- · 이제는 "일하는 중" 표시만 해 두고, 결과를 앱에 보내기 바로 전에만 1번을 빼요.
--   [그만하기]를 누르거나, 실패하거나, 서버가 멈추면 빠지지 않아요.
-- · "일하는 중" 표시는 3분이 지나면 저절로 없는 것으로 쳐요.
--
-- 순서: recipe-from-link, receipt-ocr 함수를 먼저 다시 올린 다음 이 파일을 실행해요.
-- Supabase 대시보드 > SQL Editor 에 이 파일 전체를 붙여 넣고 Run 해요. 여러 번 실행해도 괜찮아요.
-- (20261202_free_limits.sql 의 함수는 그대로 두고, 새 함수만 더해요.)

create table if not exists public.ai_requests (
  id uuid primary key,
  household_id uuid not null references public.households(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  kind text not null,
  status text not null default 'working' check (status in ('working', 'done', 'stopped')),
  result jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.ai_requests add column if not exists result jsonb;
create index if not exists ai_requests_household_idx on public.ai_requests(household_id, kind, status, created_at);
alter table public.ai_requests enable row level security;
-- 정책(policy)이 없어서 앱에서 바로 읽거나 쓸 수 없어요. 아래 함수로만 써요.
revoke all on public.ai_requests from anon, authenticated;

-- 1) 시작: 횟수가 남았는지 보고 "일하는 중"으로 적어 둬요. 아직 빼지 않아요.
create or replace function public.ai_credit_start(p_household_id uuid, p_kind text, p_request_id uuid)
returns json language plpgsql security definer set search_path = public as $$
declare
  lim int;
  used_now int;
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

  -- 가족이 동시에 눌러도 한 줄로 세요
  perform pg_advisory_xact_lock(hashtext('nk_ai:' || p_household_id::text || ':' || p_kind));

  -- 같은 번호가 이미 있으면: [그만하기]를 먼저 눌렀거나 다시 보낸 거예요
  select * into r from public.ai_requests where id = p_request_id;
  if found then
    if r.user_id <> auth.uid() or r.household_id <> p_household_id or r.kind <> p_kind then raise exception 'BAD_REQUEST'; end if;
    if r.status = 'stopped' then return json_build_object('ok', false, 'stopped', true); end if;
    if r.status = 'done' then raise exception 'BAD_REQUEST'; end if;
  end if;

  -- 오래된 기록은 치워요
  delete from public.ai_requests where household_id = p_household_id and created_at < now() - interval '40 days';

  select coalesce(max(used), 0) into used_now from public.ai_usage
   where household_id = p_household_id and kind = p_kind and month = m;
  select count(*) into busy from public.ai_requests
   where household_id = p_household_id and kind = p_kind and status = 'working'
     and updated_at > now() - interval '3 minutes' and id <> p_request_id;

  if used_now + busy >= lim then
    return json_build_object('ok', false, 'used', used_now, 'limit', lim, 'left', 0,
                             'resets', to_char(public.nk_period_next(p_household_id), 'YYYY-MM-DD'));
  end if;

  insert into public.ai_requests(id, household_id, user_id, kind)
  values (p_request_id, p_household_id, auth.uid(), p_kind)
  on conflict (id) do update set updated_at = now();

  return json_build_object('ok', true, 'used', used_now, 'limit', lim,
                           'left', greatest(lim - used_now - busy - 1, 0));
end; $$;

-- 2) 성공: 결과를 보내기 바로 전에 1번을 빼요. 이미 [그만하기]를 눌렀으면 빼지 않아요.
--    결과(p_result)도 적어 둬요. 앱을 잠깐 나갔다 와서 연결이 끊겨도 다시 가져갈 수 있어요.
drop function if exists public.ai_credit_finish(uuid);
create or replace function public.ai_credit_finish(p_request_id uuid, p_result jsonb default null)
returns json language plpgsql security definer set search_path = public as $$
declare
  r public.ai_requests%rowtype;
  lim int;
  cur int;
  m text;
begin
  if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
  select * into r from public.ai_requests where id = p_request_id and user_id = auth.uid() for update;
  if not found then raise exception 'BAD_REQUEST'; end if;
  if r.status = 'stopped' then return json_build_object('ok', false, 'stopped', true); end if;

  select monthly_limit into lim from public.ai_limits where kind = r.kind;
  if public.nk_household_unlimited(r.household_id) then lim := 1000000; end if;
  m := public.nk_period_key(r.household_id);

  if r.status = 'done' then
    select used into cur from public.ai_usage where household_id = r.household_id and kind = r.kind and month = m;
    return json_build_object('ok', true, 'used', coalesce(cur, 0), 'limit', lim, 'left', greatest(lim - coalesce(cur, 0), 0));
  end if;

  update public.ai_requests set status = 'done', result = p_result, updated_at = now() where id = r.id;
  insert into public.ai_usage(household_id, kind, month, used)
  values (r.household_id, r.kind, m, 1)
  on conflict (household_id, kind, month) do update set used = public.ai_usage.used + 1, updated_at = now()
  returning used into cur;
  return json_build_object('ok', true, 'used', cur, 'limit', lim, 'left', greatest(lim - cur, 0));
end; $$;

-- 3) 그만하기·실패: "일하는 중"을 멈춤으로 바꿔요. 빠진 횟수가 없으니 돌려줄 것도 없어요.
--    이미 성공해서 뺀 것(done)은 바꾸지 않아요.
--    서버가 시작하기 전에 [그만하기]를 눌렀을 수도 있어서, 기록이 없으면 "멈춤"으로 먼저 적어 둬요.
create or replace function public.ai_credit_stop(p_request_id uuid, p_household_id uuid default null, p_kind text default null)
returns void language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
  update public.ai_requests set status = 'stopped', updated_at = now()
   where id = p_request_id and user_id = auth.uid() and status = 'working';
  if not found and p_household_id is not null and p_kind is not null
     and exists (select 1 from public.household_members
                  where household_id = p_household_id and user_id = auth.uid()) then
    insert into public.ai_requests(id, household_id, user_id, kind, status)
    values (p_request_id, p_household_id, auth.uid(), p_kind, 'stopped')
    on conflict (id) do nothing;
  end if;
end; $$;

-- 4) 결과 다시 가져오기: 앱이 연결이 끊겨 답을 못 받았을 때 써요. 내가 하루 안에 보낸 것만 보여요.
create or replace function public.ai_request_result(p_request_id uuid)
returns json language plpgsql stable security definer set search_path = public as $$
declare
  r public.ai_requests%rowtype;
begin
  if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
  select * into r from public.ai_requests
   where id = p_request_id and user_id = auth.uid() and created_at > now() - interval '1 day';
  if not found then return json_build_object('status', 'none'); end if;
  if r.status = 'working' and r.updated_at < now() - interval '3 minutes' then
    return json_build_object('status', 'stopped');
  end if;
  return json_build_object('status', r.status, 'result', case when r.status = 'done' then r.result end);
end; $$;

revoke all on function public.ai_credit_start(uuid, text, uuid) from public, anon;
revoke all on function public.ai_credit_finish(uuid, jsonb) from public, anon;
revoke all on function public.ai_request_result(uuid) from public, anon;
revoke all on function public.ai_credit_stop(uuid, uuid, text) from public, anon;
grant execute on function public.ai_credit_start(uuid, text, uuid) to authenticated;
grant execute on function public.ai_credit_finish(uuid, jsonb) to authenticated;
grant execute on function public.ai_request_result(uuid) to authenticated;
grant execute on function public.ai_credit_stop(uuid, uuid, text) to authenticated;

-- 옛 "돌려주기" 함수는 누구나 불러서 횟수를 되돌릴 수 있었어요. 새 함수를 쓰니 앱에서는 막아요.
revoke execute on function public.refund_ai_credit(uuid, text) from authenticated;
