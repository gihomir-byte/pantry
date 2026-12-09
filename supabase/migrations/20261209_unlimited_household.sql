-- 냉큼: 냉장고 하나만 콕 집어서 "횟수 제한 없이" 쓰게 하기 (2026-12-09)
-- · 전에는 ai_unlimited 표에 "이메일"을 넣어야 했어요. 그러면 그 사람이 들어간 냉장고가 모두 풀렸어요.
-- · 이제 ai_unlimited_households 표에 "냉장고"를 넣으면 그 냉장고만 영수증·유튜브 레시피를 횟수 제한 없이 써요.
--   (냉장고마다 따로: 다른 냉장고에는 영향이 없어요)
-- · 영수증(receipt-ocr)·레시피(recipe-from-link) 함수는 이미 nk_household_unlimited 로 확인하니 다시 올릴 필요 없어요.
--   앱도 제한 없는 냉장고면 남은 횟수 숫자를 숨겨요.
-- Supabase 대시보드 > SQL Editor 에 이 파일 전체를 붙여 넣고 Run 해요. 여러 번 실행해도 괜찮아요.

create table if not exists public.ai_unlimited_households (
  household_id uuid primary key references public.households(id) on delete cascade,
  memo text,
  created_at timestamptz not null default now()
);
alter table public.ai_unlimited_households enable row level security;
revoke all on public.ai_unlimited_households from anon, authenticated;

-- 이메일 표(ai_unlimited)도 그대로 봐요. 둘 중 하나라도 있으면 제한 없음.
create or replace function public.nk_household_unlimited(p_household_id uuid)
returns boolean language sql stable security definer set search_path = public, auth as $$
  select exists (select 1 from public.ai_unlimited_households h where h.household_id = p_household_id)
      or exists (
    select 1 from public.household_members m
      join auth.users u on u.id = m.user_id
      join public.ai_unlimited a on lower(a.email) = lower(u.email)
     where m.household_id = p_household_id);
$$;
revoke all on function public.nk_household_unlimited(uuid) from public, anon, authenticated;
