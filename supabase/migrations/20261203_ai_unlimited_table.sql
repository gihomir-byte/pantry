-- 냉큼: 무료 횟수 숫자가 안 보이던 문제 고치기 (2026-12-03)
-- 원인: 무료 횟수 함수(get_ai_credits, use_ai_credit)가 "운영자 계정 표(ai_unlimited)"를 찾는데, 그 표가 서버에 없었어요.
--       그래서 횟수를 묻는 함수가 오류를 내고, 앱은 숫자를 숨겼어요.
-- Supabase 대시보드 > SQL Editor 에 이 파일 전체를 붙여 넣고 Run 하세요. 여러 번 실행해도 괜찮아요.
-- 표만 만들고 비워 둬요. 비어 있으면 모든 냉장고가 무료 횟수(영수증 5번, 레시피 10번)를 따라요.

create table if not exists public.ai_unlimited (
  email text primary key,
  memo text,
  created_at timestamptz not null default now()
);
alter table public.ai_unlimited enable row level security;

create or replace function public.nk_household_unlimited(p_household_id uuid)
returns boolean language sql stable security definer set search_path = public, auth as $$
  select exists (
    select 1 from public.household_members m
      join auth.users u on u.id = m.user_id
      join public.ai_unlimited a on lower(a.email) = lower(u.email)
     where m.household_id = p_household_id);
$$;
revoke all on function public.nk_household_unlimited(uuid) from public, anon, authenticated;
