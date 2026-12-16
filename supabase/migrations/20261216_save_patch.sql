-- 냉큼: 저장할 때 바뀐 칸만 보내기 (2026-12-16, 출시 전 점검 67번)
-- · 예전에는 재료 하나만 바꿔도 냉장고 내용 전체(레시피 사진·가계부·활동 기록까지)를 통째로 보냈어요.
--   몇 달 쓰면 저장할 때마다 몇 MB씩 가서 느려지고 무료 서버 한도도 빨리 차요.
-- · 이제 앱은 바뀐 칸(재료, 장보기, 레시피북 …)만 보내고, 서버가 원래 내용에 덮어 붙여요.
-- · 가족이 먼저 저장했으면(버전이 다르면) 예전과 똑같이 최신 내용을 돌려줘서 앱이 합쳐요.
--
-- Supabase 대시보드 > SQL Editor 에 이 파일 전체를 붙여 넣고 Run 해요. 여러 번 실행해도 괜찮아요.
-- 이 함수가 없어도 앱은 예전 방식(통째로 저장)으로 잘 돌아가요. 데이터는 바뀌지 않아요.

create or replace function public.save_household_patch(
  p_household_id uuid,
  p_base_version bigint,
  p_name text,
  p_patch jsonb
)
returns json language plpgsql security definer set search_path = public as $$
declare
  new_version bigint;
  cur record;
begin
  if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
  if not exists (select 1 from public.household_members
                  where household_id = p_household_id and user_id = auth.uid()) then
    raise exception 'NOT_A_MEMBER';
  end if;
  if p_patch is null or jsonb_typeof(p_patch) <> 'object' then
    raise exception 'BAD_PATCH';
  end if;

  update public.households
     set state = coalesce(state::jsonb, '{}'::jsonb) || p_patch,
         name = coalesce(nullif(trim(p_name), ''), name),
         state_version = state_version + 1
   where id = p_household_id and state_version = p_base_version
  returning state_version into new_version;

  if new_version is not null then
    return json_build_object('ok', true, 'version', new_version);
  end if;

  -- 그 사이 가족이 먼저 저장했어요. 최신 내용을 돌려줘요.
  select name, state, state_version into cur from public.households where id = p_household_id;
  return json_build_object('ok', false, 'version', cur.state_version, 'name', cur.name, 'state', cur.state);
end; $$;

revoke all on function public.save_household_patch(uuid, bigint, text, jsonb) from public, anon;
grant execute on function public.save_household_patch(uuid, bigint, text, jsonb) to authenticated;

-- 확인: 아래가 한 줄 나오면 설치된 거예요.
select 'save_household_patch 설치됨' as ok
  from pg_proc where proname = 'save_household_patch';
