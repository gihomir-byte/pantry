-- 냉큼: 레시피 정리를 서버에서 따로 끝까지 하기 (2026-12-08)
-- · 앱을 나가거나 화면을 꺼도, 서버는 앱과 상관없이 정리를 끝내요.
-- · 실패했을 때도 이유를 적어 두어서, 앱으로 돌아오면 왜 안 됐는지 보여 줘요. 무료 횟수는 빠지지 않아요.
-- 먼저 실행해야 하는 것: 무료횟수_성공때만_빼기.sql (2026-12-08 실행 완료)
-- Supabase 대시보드 > SQL Editor 에 이 파일 전체를 붙여 넣고 Run 해요. 여러 번 실행해도 괜찮아요.

-- 실패: "일하는 중"을 멈춤으로 바꾸고 실패 이유(p_result)를 적어요. 횟수는 빼지 않아요.
create or replace function public.ai_credit_fail(p_request_id uuid, p_result jsonb default null)
returns void language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
  update public.ai_requests set status = 'stopped', result = p_result, updated_at = now()
   where id = p_request_id and user_id = auth.uid() and status = 'working';
end; $$;

-- 결과 가져오기: 끝났으면 레시피를, 실패했으면 실패 이유를 돌려줘요. 내가 하루 안에 보낸 것만 보여요.
-- 서버에서 따로 정리하면 5분까지 기다려요(영상은 2분 가까이 걸릴 수 있어요).
create or replace function public.ai_request_result(p_request_id uuid)
returns json language plpgsql stable security definer set search_path = public as $$
declare
  r public.ai_requests%rowtype;
begin
  if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
  select * into r from public.ai_requests
   where id = p_request_id and user_id = auth.uid() and created_at > now() - interval '1 day';
  if not found then return json_build_object('status', 'none'); end if;
  if r.status = 'working' and r.updated_at < now() - interval '5 minutes' then
    return json_build_object('status', 'stopped');
  end if;
  return json_build_object('status', r.status, 'result', case when r.status = 'working' then null else r.result end);
end; $$;

-- "일하는 중"이 남은 횟수를 막아 두는 시간도 5분으로 맞춰요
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

revoke all on function public.ai_credit_fail(uuid, jsonb) from public, anon;
grant execute on function public.ai_credit_fail(uuid, jsonb) to authenticated;
revoke all on function public.ai_request_result(uuid) from public, anon;
grant execute on function public.ai_request_result(uuid) to authenticated;
