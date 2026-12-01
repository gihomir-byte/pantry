-- 냉큼: 운영자 계정은 AI 횟수 제한 없이 쓰기
-- Supabase 대시보드 > SQL Editor 에 이 파일 전체를 붙여 넣고 Run 해요. 여러 번 실행해도 괜찮아요.
--
-- 제한 없이 쓸 계정은 Table Editor > ai_unlimited 표에 이메일을 한 줄씩 넣으면 돼요.
-- 이 계정이 들어 있는 냉장고는 가족 모두 제한 없이 써요. 줄을 지우면 다시 제한이 생겨요.

create table if not exists public.ai_unlimited (
  email text primary key,
  memo text,
  created_at timestamptz not null default now()
);
-- 표는 함수로만 읽어요 (앱에서 직접 볼 수 없어요).
alter table public.ai_unlimited enable row level security;

-- 이 냉장고에 제한 없는 계정이 있나요?
create or replace function public.nk_household_unlimited(p_household_id uuid)
returns boolean language sql stable security definer set search_path = public, auth as $$
  select exists (
    select 1 from public.household_members m
      join auth.users u on u.id = m.user_id
      join public.ai_unlimited a on lower(a.email) = lower(u.email)
     where m.household_id = p_household_id);
$$;
revoke all on function public.nk_household_unlimited(uuid) from public, anon, authenticated;

create or replace function public.use_ai_credit(p_household_id uuid, p_kind text)
returns json language plpgsql security definer set search_path = public as $$
declare
  lim int;
  cur int;
  m text := public.nk_month();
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
    return json_build_object('ok', false, 'used', cur, 'limit', lim, 'left', 0);
  end if;
  return json_build_object('ok', true, 'used', cur, 'limit', lim, 'left', greatest(lim - cur, 0));
end; $$;

create or replace function public.get_ai_credits(p_household_id uuid)
returns json language plpgsql stable security definer set search_path = public as $$
declare unl boolean;
begin
  if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
  if not exists (select 1 from public.household_members
                  where household_id = p_household_id and user_id = auth.uid()) then
    raise exception 'NOT_A_MEMBER';
  end if;
  unl := public.nk_household_unlimited(p_household_id);
  return (
    select coalesce(json_object_agg(l.kind, json_build_object(
             'used', coalesce(u.used, 0),
             'limit', case when unl then 1000000 else l.monthly_limit end,
             'left', case when unl then 1000000 - coalesce(u.used, 0)
                          else greatest(l.monthly_limit - coalesce(u.used, 0), 0) end)), '{}'::json)
      from public.ai_limits l
      left join public.ai_usage u
        on u.kind = l.kind and u.household_id = p_household_id and u.month = public.nk_month()
  );
end; $$;

revoke all on function public.use_ai_credit(uuid, text) from public, anon;
revoke all on function public.get_ai_credits(uuid) from public, anon;
grant execute on function public.use_ai_credit(uuid, text) to authenticated;
grant execute on function public.get_ai_credits(uuid) to authenticated;
