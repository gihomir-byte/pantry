-- 냉큼: [새 냉장고 만들기]가 안 되는 오류 고치기 (2026-12-17)
--
-- 무엇이 문제였나요?
-- · 처음 서버를 만들 때 "한 사람은 냉장고 하나만" 규칙(household_members 의 user_id 하나짜리 중복 금지)이
--   들어가 있으면, 새 냉장고는 만들어져도 나를 그 냉장고 가족으로 넣는 줄이 조용히 빠졌어요
--   (on conflict do nothing 이 오류 없이 넘어감). 그래서 앱은 원래 냉장고로 돌아가고 아무 일도 안 일어난 것처럼 보였어요.
-- · 이 파일은 그 규칙을 찾아서 지우고, create_fridge 가 가족 넣기에 실패하면 조용히 넘어가지 않고 오류를 내게 고쳐요.
--
-- Supabase 대시보드 > SQL Editor 에 이 파일 전체를 붙여 넣고 Run 해요. 여러 번 실행해도 괜찮아요.
-- 기존 재료·레시피·가족은 그대로예요.

-- ─────────────────────────────────────────────
-- 1) "한 사람은 냉장고 하나만" 규칙 지우기 (user_id 하나로만 된 중복 금지 규칙·색인)
-- ─────────────────────────────────────────────
do $$
declare r record;
begin
  -- 중복 금지 규칙(constraint)
  for r in
    select c.conname
      from pg_constraint c
     where c.conrelid = 'public.household_members'::regclass
       and c.contype in ('u', 'p')
       and array_length(c.conkey, 1) = 1
       and c.conkey[1] = (select attnum from pg_attribute
                           where attrelid = 'public.household_members'::regclass and attname = 'user_id')
  loop
    if r.conname is not null then
      execute format('alter table public.household_members drop constraint %I', r.conname);
      raise notice '지운 규칙: %', r.conname;
    end if;
  end loop;

  -- 중복 금지 색인(unique index)
  for r in
    select i.indexrelid::regclass::text as idx
      from pg_index i
     where i.indrelid = 'public.household_members'::regclass
       and i.indisunique
       and i.indnatts = 1
       and i.indkey[0] = (select attnum from pg_attribute
                           where attrelid = 'public.household_members'::regclass and attname = 'user_id')
  loop
    execute format('drop index if exists %s', r.idx);
    raise notice '지운 색인: %', r.idx;
  end loop;
end $$;

-- 같은 냉장고에 같은 사람이 두 번 들어가지 않게 하는 규칙은 꼭 있어야 해요 (없으면 만들어요)
do $$
begin
  if not exists (
    select 1 from pg_index i
     where i.indrelid = 'public.household_members'::regclass and i.indisunique and i.indnatts = 2
       and (select array_agg(a.attname::text order by a.attname::text) from pg_attribute a
             where a.attrelid = i.indrelid and a.attnum = any(i.indkey)) = array['household_id', 'user_id']
  ) then
    create unique index if not exists household_members_hid_uid_key on public.household_members(household_id, user_id);
  end if;
end $$;

-- ─────────────────────────────────────────────
-- 2) 새 냉장고 만들기 함수 다시 넣기
--    · 가족 넣기는 (냉장고, 사람) 짝이 겹칠 때만 넘어가요
--    · 마지막에 정말 가족으로 들어갔는지 확인하고, 아니면 오류를 내요
-- ─────────────────────────────────────────────
create or replace function public.create_fridge(p_name text)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  me uuid := auth.uid();
  nm text := left(coalesce(nullif(trim(p_name), ''), '우리 집 냉장고'), 20);
  hid uuid;
  has_role boolean;
  n int;
  before_ids uuid[];
begin
  if me is null then raise exception 'LOGIN_REQUIRED'; end if;
  select count(*) into n from public.household_members where user_id = me;
  if n >= 10 then raise exception 'TOO_MANY_FRIDGES'; end if;
  select coalesce(array_agg(household_id), '{}') into before_ids from public.household_members where user_id = me;

  -- 앱이 처음 냉장고를 만들 때 쓰는 함수를 먼저 써요. 그 함수가 막으면 직접 만들어요.
  begin
    hid := (public.create_household(nm, jsonb_build_object('inventory', '[]'::jsonb, 'shopping', '[]'::jsonb, 'mealPlan', '{}'::jsonb)))::text::uuid;
  exception when others then
    hid := null;
  end;
  if hid is not null and hid = any(before_ids) then hid := null; end if;

  if hid is null then
    insert into public.households(name, state)
    values (nm, jsonb_build_object('inventory', '[]'::jsonb, 'shopping', '[]'::jsonb, 'mealPlan', '{}'::jsonb))
    returning id into hid;
  end if;

  -- create_household 가 가족 넣기를 못 했어도 여기서 꼭 넣어요
  if not exists (select 1 from public.household_members where household_id = hid and user_id = me) then
    select exists (select 1 from information_schema.columns
                    where table_schema = 'public' and table_name = 'household_members'
                      and column_name = 'role') into has_role;
    if has_role then
      execute 'insert into public.household_members(household_id, user_id, role) values ($1, $2, ''owner'') on conflict (household_id, user_id) do nothing' using hid, me;
    else
      insert into public.household_members(household_id, user_id) values (hid, me) on conflict (household_id, user_id) do nothing;
    end if;
  end if;

  if not exists (select 1 from public.household_members where household_id = hid and user_id = me) then
    raise exception 'MEMBER_INSERT_FAILED';
  end if;

  update public.households set created_by = me where id = hid and created_by is distinct from me;
  return hid;
end; $$;
revoke all on function public.create_fridge(text) from public, anon;
grant execute on function public.create_fridge(text) to authenticated;

-- ─────────────────────────────────────────────
-- 3) 지금까지 실패하면서 생긴 "가족이 아무도 없는 빈 냉장고" 정리
--    (아무도 열 수 없는 냉장고라 지워도 보이는 것은 바뀌지 않아요)
-- ─────────────────────────────────────────────
delete from public.households h
 where not exists (select 1 from public.household_members m where m.household_id = h.id)
   and h.created_at > timestamptz '2026-12-16';

-- ─────────────────────────────────────────────
-- 4) 시험해 보기: 가족이 있는 계정 하나로 새 냉장고를 만들어 보고, 바로 되돌려요 (실제로는 아무것도 안 남아요)
-- ─────────────────────────────────────────────
create temp table if not exists nk_fix_result(msg text);
truncate nk_fix_result;
do $$
declare
  v_uid uuid;
  v_hid uuid;
  v_ok boolean;
  v_msg text;
begin
  select user_id into v_uid from public.household_members limit 1;
  if v_uid is null then insert into nk_fix_result values ('ok (시험할 계정이 아직 없어요)'); return; end if;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', v_uid, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_uid::text, true);
    v_hid := public.create_fridge('시험 냉장고');
    select exists (select 1 from public.household_members where household_id = v_hid and user_id = v_uid) into v_ok;
    v_msg := case when v_ok then 'ok' else '아직 안 돼요: 가족으로 안 들어가요' end;
    raise exception 'NK_ROLLBACK';   -- 시험으로 만든 냉장고를 되돌려요
  exception when others then
    if sqlerrm <> 'NK_ROLLBACK' then v_msg := '아직 안 돼요: ' || sqlerrm; end if;
  end;
  perform set_config('request.jwt.claims', '', true);
  perform set_config('request.jwt.claim.sub', '', true);
  insert into nk_fix_result values (v_msg);
end $$;

-- 확인: 맨 아래에 ok 한 줄이 보이면 고치기 완료예요. "아직 안 돼요"가 보이면 그 글을 그대로 알려 주세요.
select msg as "새 냉장고 고치기" from nk_fix_result;
