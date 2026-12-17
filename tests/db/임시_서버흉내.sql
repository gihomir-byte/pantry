-- ⚠️ 임시 파일이에요. 진짜 서버 구조(schema.sql)를 받으면 지워요.
--
-- 저장소의 SQL(supabase-setup.sql + migrations)만으로는 앱이 돌아가지 않았어요.
-- 진짜 서버에는 있는데 저장소에는 없는 것들이 있기 때문이에요.
--   · households.state 칸 (재료·장보기·식단을 담는 곳)
--   · households.invite_code 칸 (옛 초대 코드)
--   · create_household 함수 (첫 냉장고 만들기)
--   · join_household 함수 (옛 초대 코드로 들어가기)
-- 아래는 앱 코드가 기대하는 모양대로 짐작해서 만든 흉내예요. 진짜와 다를 수 있어요.

alter table public.households add column if not exists state jsonb not null default '{}'::jsonb;
alter table public.households add column if not exists invite_code text;

create or replace function public.create_household(p_name text, p_state jsonb)
returns uuid language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); hid uuid;
begin
  if me is null then raise exception 'LOGIN_REQUIRED'; end if;
  insert into public.households(name, state, created_by)
  values (left(coalesce(nullif(trim(p_name), ''), '우리 집 냉장고'), 20), coalesce(p_state, '{}'::jsonb), me)
  returning id into hid;
  insert into public.household_members(household_id, user_id, role) values (hid, me, 'owner');
  return hid;
end; $$;
revoke all on function public.create_household(text, jsonb) from public, anon;
grant execute on function public.create_household(text, jsonb) to authenticated;
