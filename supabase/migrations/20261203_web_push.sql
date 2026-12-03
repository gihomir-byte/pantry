-- 웹 알림(웹 푸시) — fridzip.com·홈 화면에 추가한 냉큼에서도 알림이 오게 해요 (2026-12-03)
--
-- 하는 일
--   - 알림을 켠 브라우저의 "푸시 주소"를 저장해요 (한 브라우저 = 한 줄).
--   - 밤 9시(한국 시간): 그 냉장고에서 오늘 미션 3개를 아직 다 안 한 사람에게만 보내요.
--   - 저녁 6시(한국 시간): 오늘·내일까지 먹어야 하는 재료가 있는 냉장고에만 보내요.
--   - 실제 발송은 Edge Function push-send가 해요. 이 파일 맨 아래 예약(pg_cron)이 매일 부릅니다.
--
-- 스토어 앱은 지금처럼 휴대폰 안에서 알림을 예약해요. 이 표는 웹에서만 써요.

-- ─────────────────────────────────────────────
-- 1) 표
-- ─────────────────────────────────────────────
create table if not exists public.push_subscriptions (
  endpoint     text primary key,
  user_id      uuid not null references auth.users(id) on delete cascade,
  household_id uuid not null references public.households(id) on delete cascade,
  p256dh       text not null,
  auth         text not null,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);
create index if not exists push_subscriptions_household_idx on public.push_subscriptions(household_id);

-- 앱에서 표를 바로 읽거나 쓰지 못하게 막고, 아래 함수로만 다뤄요.
alter table public.push_subscriptions enable row level security;
revoke all on public.push_subscriptions from anon, authenticated;

-- ─────────────────────────────────────────────
-- 2) 앱이 부르는 함수
-- ─────────────────────────────────────────────

-- 알림을 켰거나 앱을 열 때: 이 브라우저 주소를 지금 냉장고에 붙여요.
create or replace function public.save_push_subscription(
  p_household_id uuid, p_endpoint text, p_p256dh text, p_auth text)
returns json language plpgsql security definer set search_path = public as $$
declare
  me uuid := public.nk_require_member(p_household_id);
begin
  if coalesce(p_endpoint, '') !~ '^https://' or length(p_endpoint) > 1000
     or coalesce(p_p256dh, '') = '' or coalesce(p_auth, '') = '' then
    raise exception 'BAD_SUBSCRIPTION';
  end if;
  insert into public.push_subscriptions(endpoint, user_id, household_id, p256dh, auth)
  values (p_endpoint, me, p_household_id, p_p256dh, p_auth)
  on conflict (endpoint) do update
     set user_id = excluded.user_id, household_id = excluded.household_id,
         p256dh = excluded.p256dh, auth = excluded.auth, updated_at = now();
  return json_build_object('ok', true);
end; $$;

-- 로그아웃할 때: 이 브라우저로는 더 안 보내요.
create or replace function public.delete_push_subscription(p_endpoint text)
returns json language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
  delete from public.push_subscriptions where endpoint = p_endpoint and user_id = auth.uid();
  return json_build_object('ok', true);
end; $$;

revoke all on function public.save_push_subscription(uuid, text, text, text) from public, anon;
revoke all on function public.delete_push_subscription(text) from public, anon;
grant execute on function public.save_push_subscription(uuid, text, text, text) to authenticated;
grant execute on function public.delete_push_subscription(text) to authenticated;

-- ─────────────────────────────────────────────
-- 3) 서버(push-send)만 부르는 함수
-- ─────────────────────────────────────────────

-- 오늘 알림을 받을 브라우저 목록.
--   daily  : 그 냉장고에서 오늘(한국 날짜) 미션을 3개 다 하지 않은 사람.
--            empty=true면 냉장고가 비어 있어요 → "오늘 장 보셨나요?"로 보내요
--   expiry : 오늘·내일까지 먹어야 하는 재료(남은 양 > 0)가 있는 냉장고. names에 재료 이름
drop function if exists public.push_targets(text);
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
       where (select count(*) from public.mission_steps ms
               where ms.household_id = s.household_id and ms.user_id = s.user_id and ms.day = today) < 3;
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

revoke all on function public.push_targets(text) from public, anon, authenticated;
grant execute on function public.push_targets(text) to service_role;
grant select, delete on public.push_subscriptions to service_role;

-- ─────────────────────────────────────────────
-- 4) 매일 예약 (pg_cron은 UTC 기준: 12시 = 한국 밤 9시, 9시 = 한국 저녁 6시)
--    <CRON_SECRET>은 Edge Function 비밀값 PUSH_CRON_SECRET과 같은 값으로 바꿔서 실행해요.
-- ─────────────────────────────────────────────
create extension if not exists pg_cron;
create extension if not exists pg_net;

select cron.unschedule(jobname) from cron.job where jobname in ('nk-push-daily', 'nk-push-expiry');

select cron.schedule('nk-push-daily', '0 12 * * *', $cron$
  select net.http_post(
    url := 'https://suigjjecubdwhzgyqfss.supabase.co/functions/v1/push-send',
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-cron-secret', '<CRON_SECRET>'),
    body := '{"kind":"daily"}'::jsonb,
    timeout_milliseconds := 60000)
$cron$);

select cron.schedule('nk-push-expiry', '0 9 * * *', $cron$
  select net.http_post(
    url := 'https://suigjjecubdwhzgyqfss.supabase.co/functions/v1/push-send',
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-cron-secret', '<CRON_SECRET>'),
    body := '{"kind":"expiry"}'::jsonb,
    timeout_milliseconds := 60000)
$cron$);
