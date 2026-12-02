-- 냉큼: 무료 횟수 바꾸기 (2026-12-02 사용자 결정)
-- · 영수증(사진으로 넣기) 한 달 5번, 레시피 담기(링크로 가져오기) 한 달 10번
-- · 매달 1일이 아니라 냉장고를 만든 날 기준으로 다시 채워져요 (15일에 만들었으면 매달 15일, 31일이면 짧은 달은 말일)
-- · 앱에 "다시 채워지는 날"을 보여 줄 수 있게 get_ai_credits 가 _resets(YYYY-MM-DD), _unlimited 를 같이 돌려줘요
-- Supabase 대시보드 > SQL Editor 에 이 파일 전체를 붙여 넣고 Run 해요. 여러 번 실행해도 괜찮아요.

update public.ai_limits set monthly_limit = 5  where kind = 'receipt';
update public.ai_limits set monthly_limit = 10 where kind = 'recipe';

-- 이 냉장고의 이번 기간이 시작한 날 (한국 시간)
create or replace function public.nk_period_start(p_household_id uuid)
returns date language plpgsql stable security definer set search_path = public as $$
declare
  made date;
  today date := (now() at time zone 'Asia/Seoul')::date;
  anchor int;
  this_start date;
  m date;
begin
  select (created_at at time zone 'Asia/Seoul')::date into made from public.households where id = p_household_id;
  if made is null then return date_trunc('month', today)::date; end if;
  anchor := extract(day from made)::int;
  m := date_trunc('month', today)::date;
  -- 짧은 달은 말일로 맞춰요
  this_start := m + (least(anchor, extract(day from (m + interval '1 month - 1 day'))::int) - 1);
  if today >= this_start then return this_start; end if;
  m := (m - interval '1 month')::date;
  return m + (least(anchor, extract(day from (m + interval '1 month - 1 day'))::int) - 1);
end; $$;

-- 다음에 다시 채워지는 날
create or replace function public.nk_period_next(p_household_id uuid)
returns date language plpgsql stable security definer set search_path = public as $$
declare
  made date;
  s date := public.nk_period_start(p_household_id);
  anchor int;
  m date := (date_trunc('month', s) + interval '1 month')::date;
begin
  select (created_at at time zone 'Asia/Seoul')::date into made from public.households where id = p_household_id;
  anchor := coalesce(extract(day from made)::int, 1);
  return m + (least(anchor, extract(day from (m + interval '1 month - 1 day'))::int) - 1);
end; $$;

-- 기록 칸(month)에는 기간이 시작한 날을 적어요 (예: '2026-12-15')
create or replace function public.nk_period_key(p_household_id uuid)
returns text language sql stable security definer set search_path = public as $$
  select to_char(public.nk_period_start(p_household_id), 'YYYY-MM-DD');
$$;

create or replace function public.use_ai_credit(p_household_id uuid, p_kind text)
returns json language plpgsql security definer set search_path = public as $$
declare
  lim int;
  cur int;
  m text := public.nk_period_key(p_household_id);
begin
  if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
  if not exists (select 1 from public.household_members
                  where household_id = p_household_id and user_id = auth.uid()) then
    raise exception 'NOT_A_MEMBER';
  end if;
  select monthly_limit into lim from public.ai_limits where kind = p_kind;
  if lim is null then raise exception 'UNKNOWN_KIND'; end if;
  if public.nk_household_unlimited(p_household_id) then lim := 1000000; end if;

  insert into public.ai_usage(household_id, kind, month, used)
  values (p_household_id, p_kind, m, 0)
  on conflict (household_id, kind, month) do nothing;

  update public.ai_usage
     set used = used + 1, updated_at = now()
   where household_id = p_household_id and kind = p_kind and month = m and used < lim
  returning used into cur;

  if cur is null then
    select used into cur from public.ai_usage
     where household_id = p_household_id and kind = p_kind and month = m;
    return json_build_object('ok', false, 'used', cur, 'limit', lim, 'left', 0,
                             'resets', to_char(public.nk_period_next(p_household_id), 'YYYY-MM-DD'));
  end if;
  return json_build_object('ok', true, 'used', cur, 'limit', lim, 'left', greatest(lim - cur, 0));
end; $$;

create or replace function public.refund_ai_credit(p_household_id uuid, p_kind text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
  if not exists (select 1 from public.household_members
                  where household_id = p_household_id and user_id = auth.uid()) then
    raise exception 'NOT_A_MEMBER';
  end if;
  update public.ai_usage
     set used = greatest(used - 1, 0), updated_at = now()
   where household_id = p_household_id and kind = p_kind and month = public.nk_period_key(p_household_id);
end; $$;

create or replace function public.get_ai_credits(p_household_id uuid)
returns json language plpgsql stable security definer set search_path = public as $$
declare
  unl boolean;
  m text := public.nk_period_key(p_household_id);
  res jsonb;
begin
  if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
  if not exists (select 1 from public.household_members
                  where household_id = p_household_id and user_id = auth.uid()) then
    raise exception 'NOT_A_MEMBER';
  end if;
  unl := public.nk_household_unlimited(p_household_id);
  select coalesce(jsonb_object_agg(l.kind, jsonb_build_object(
           'used', coalesce(u.used, 0),
           'limit', case when unl then 1000000 else l.monthly_limit end,
           'left', case when unl then 1000000 - coalesce(u.used, 0)
                        else greatest(l.monthly_limit - coalesce(u.used, 0), 0) end)), '{}'::jsonb)
    into res
    from public.ai_limits l
    left join public.ai_usage u
      on u.kind = l.kind and u.household_id = p_household_id and u.month = m;
  return (res || jsonb_build_object('_resets', to_char(public.nk_period_next(p_household_id), 'YYYY-MM-DD'),
                                    '_unlimited', unl))::json;
end; $$;

revoke all on function public.nk_period_start(uuid) from public, anon, authenticated;
revoke all on function public.nk_period_next(uuid) from public, anon, authenticated;
revoke all on function public.nk_period_key(uuid) from public, anon, authenticated;
revoke all on function public.use_ai_credit(uuid, text) from public, anon;
revoke all on function public.refund_ai_credit(uuid, text) from public, anon;
revoke all on function public.get_ai_credits(uuid) from public, anon;
grant execute on function public.use_ai_credit(uuid, text) to authenticated;
grant execute on function public.refund_ai_credit(uuid, text) to authenticated;
grant execute on function public.get_ai_credits(uuid) to authenticated;
