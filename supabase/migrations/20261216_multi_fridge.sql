-- 냉큼: 냉장고 여러 개 쓰기 · 나가기 · 내보내기 (2026-12-16 사용자 결정)
-- · 한 계정이 냉장고를 여러 개 가지고 바꿔 가며 써요. 냉장고마다 데이터·무료 횟수·포인트가 따로예요.
-- · 냉장고에서 나가기는 누구나 할 수 있어요. 혼자 쓰던 냉장고에서 나가면 그 냉장고는 지워져요.
-- · 다른 사람 내보내기는 냉장고를 만든 사람만 할 수 있어요. 내보내면 그 냉장고의 초대 번호도 끝나요
--   (내보낸 사람이 예전 번호로 다시 들어오지 못하게. 만든 사람이 [가족 초대하기]를 누르면 새 번호가 나와요).
-- · 만든 사람이 나가면 가장 먼저 들어온 가족이 만든 사람이 돼요.
-- · 구독은 나중에 냉장고별로 붙일 예정이라, 모든 것을 냉장고 번호(household_id) 기준으로 둬요.
--
-- Supabase 대시보드 > SQL Editor 에 이 파일 전체를 붙여 넣고 Run 해요. 여러 번 실행해도 괜찮아요.
-- 기존 재료·레시피·가족은 그대로예요. 표 하나에 칸(created_by)이 없으면 새로 만들고 채워요.

-- ─────────────────────────────────────────────
-- 1) 냉장고를 만든 사람 칸 (없을 때만 만들어요)
-- ─────────────────────────────────────────────
alter table public.households add column if not exists created_by uuid references auth.users(id) on delete set null;

-- 새 냉장고는 만든 사람을 자동으로 적어요 (create_household 가 안 적어도)
create or replace function public.nk_set_household_creator()
returns trigger language plpgsql as $$
begin
  if new.created_by is null then new.created_by := auth.uid(); end if;
  return new;
end; $$;
drop trigger if exists nk_set_household_creator on public.households;
create trigger nk_set_household_creator before insert on public.households
for each row execute function public.nk_set_household_creator();

-- 가족 중 가장 먼저 들어온 사람 (들어온 시각 칸이 없으면 아무나 한 명)
create or replace function public.nk_first_member(p_household_id uuid, p_except uuid default null)
returns uuid language plpgsql stable security definer set search_path = public as $$
declare
  order_col text;
  has_role boolean;
  who uuid;
begin
  select exists (select 1 from information_schema.columns
                  where table_schema = 'public' and table_name = 'household_members'
                    and column_name = 'role') into has_role;
  select column_name into order_col from information_schema.columns
   where table_schema = 'public' and table_name = 'household_members'
     and column_name in ('joined_at', 'created_at')
   order by column_name = 'joined_at' desc limit 1;
  execute format(
    'select user_id from public.household_members where household_id = $1 and ($2 is null or user_id <> $2) order by %s %s limit 1',
    case when has_role then '(role = ''owner'') desc,' else '' end,
    coalesce(quote_ident(order_col), 'user_id'))
    into who using p_household_id, p_except;
  return who;
end; $$;
revoke all on function public.nk_first_member(uuid, uuid) from public, anon, authenticated;

-- 만든 사람이 비어 있는 예전 냉장고를 채워요 (주인 표시가 있으면 그 사람, 없으면 가장 먼저 들어온 사람)
do $$
declare h record;
begin
  for h in select id from public.households where created_by is null loop
    update public.households set created_by = public.nk_first_member(h.id) where id = h.id;
  end loop;
end $$;

-- 이 냉장고를 만든 사람
create or replace function public.nk_fridge_owner(p_household_id uuid)
returns uuid language plpgsql stable security definer set search_path = public as $$
declare who uuid;
begin
  select created_by into who from public.households where id = p_household_id;
  -- 만든 사람이 이미 이 냉장고에 없으면 가장 먼저 들어온 가족이 대신해요
  if who is null or not exists (select 1 from public.household_members where household_id = p_household_id and user_id = who) then
    who := public.nk_first_member(p_household_id);
  end if;
  return who;
end; $$;
revoke all on function public.nk_fridge_owner(uuid) from public, anon, authenticated;

-- ─────────────────────────────────────────────
-- 2) 내 냉장고 목록
-- ─────────────────────────────────────────────
create or replace function public.my_fridges()
returns json language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
  return coalesce((
    select json_agg(json_build_object(
             'id', h.id,
             'name', h.name,
             'members', (select count(*) from public.household_members x where x.household_id = h.id),
             'is_owner', public.nk_fridge_owner(h.id) = auth.uid(),
             'created_at', h.created_at
           ) order by h.created_at, h.id)
      from public.households h
      join public.household_members m on m.household_id = h.id and m.user_id = auth.uid()
  ), '[]'::json);
end; $$;

-- 이 냉장고 가족 목록 (만든 사람 표시용). 이름은 앱이 냉장고 데이터(family.people)에서 붙여요.
create or replace function public.fridge_members(p_household_id uuid)
returns json language plpgsql stable security definer set search_path = public as $$
declare owner uuid;
begin
  perform public.nk_require_member(p_household_id);
  owner := public.nk_fridge_owner(p_household_id);
  return json_build_object(
    'owner', owner,
    'members', coalesce((select json_agg(user_id order by user_id = owner desc, user_id)
                           from public.household_members where household_id = p_household_id), '[]'::json));
end; $$;

-- ─────────────────────────────────────────────
-- 3) 새 냉장고 만들기 (이미 냉장고가 있어도 만들 수 있어요)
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
  -- 실수로 계속 만드는 것을 막아요 (한 사람이 들어가 있는 냉장고 10개까지)
  select count(*) into n from public.household_members where user_id = me;
  if n >= 10 then raise exception 'TOO_MANY_FRIDGES'; end if;
  select coalesce(array_agg(household_id), '{}') into before_ids from public.household_members where user_id = me;

  -- 앱이 처음 냉장고를 만들 때 쓰는 함수를 먼저 써요. 그 함수가 "이미 냉장고가 있어요"로 막으면 직접 만들어요.
  begin
    hid := (public.create_household(nm, jsonb_build_object('inventory', '[]'::jsonb, 'shopping', '[]'::jsonb, 'mealPlan', '{}'::jsonb)))::text::uuid;
  exception when others then
    hid := null;
  end;
  -- 새로 만들지 않고 원래 냉장고를 돌려줬으면 직접 만들어요
  if hid is not null and hid = any(before_ids) then hid := null; end if;

  if hid is null then
    insert into public.households(name, state)
    values (nm, jsonb_build_object('inventory', '[]'::jsonb, 'shopping', '[]'::jsonb, 'mealPlan', '{}'::jsonb))
    returning id into hid;
    select exists (select 1 from information_schema.columns
                    where table_schema = 'public' and table_name = 'household_members'
                      and column_name = 'role') into has_role;
    if has_role then
      execute 'insert into public.household_members(household_id, user_id, role) values ($1, $2, ''owner'') on conflict do nothing' using hid, me;
    else
      insert into public.household_members(household_id, user_id) values (hid, me) on conflict do nothing;
    end if;
  end if;

  update public.households set created_by = me where id = hid and created_by is distinct from me;
  return hid;
end; $$;

-- ─────────────────────────────────────────────
-- 4) 나가기 (누구나)
-- ─────────────────────────────────────────────
create or replace function public.leave_fridge(p_household_id uuid)
returns json language plpgsql security definer set search_path = public as $$
declare
  me uuid := public.nk_require_member(p_household_id);
  heir uuid;
  has_role boolean;
begin
  perform pg_advisory_xact_lock(hashtext('nk_fridge:' || p_household_id::text));
  heir := public.nk_first_member(p_household_id, me);

  if heir is null then
    -- 혼자 쓰던 냉장고: 재료·레시피·가계부·포인트까지 같이 지워요.
    delete from public.households where id = p_household_id;
    return json_build_object('ok', true, 'deleted', true);
  end if;

  if public.nk_fridge_owner(p_household_id) = me then
    update public.households set created_by = heir where id = p_household_id;
    select exists (select 1 from information_schema.columns
                    where table_schema = 'public' and table_name = 'household_members'
                      and column_name = 'role') into has_role;
    if has_role then
      execute 'update public.household_members set role = ''owner'' where household_id = $1 and user_id = $2' using p_household_id, heir;
    end if;
  end if;

  delete from public.household_members where household_id = p_household_id and user_id = me;
  if to_regclass('public.push_subscriptions') is not null then
    execute 'delete from public.push_subscriptions where household_id = $1 and user_id = $2' using p_household_id, me;
  end if;
  return json_build_object('ok', true, 'deleted', false);
end; $$;

-- ─────────────────────────────────────────────
-- 5) 내보내기 (만든 사람만)
-- ─────────────────────────────────────────────
create or replace function public.remove_fridge_member(p_household_id uuid, p_user_id uuid)
returns json language plpgsql security definer set search_path = public as $$
declare
  me uuid := public.nk_require_member(p_household_id);
begin
  perform pg_advisory_xact_lock(hashtext('nk_fridge:' || p_household_id::text));
  if public.nk_fridge_owner(p_household_id) <> me then raise exception 'NOT_OWNER'; end if;
  if p_user_id is null or p_user_id = me then raise exception 'BAD_REQUEST'; end if;
  if not exists (select 1 from public.household_members where household_id = p_household_id and user_id = p_user_id) then
    return json_build_object('ok', true, 'already', true);
  end if;

  delete from public.household_members where household_id = p_household_id and user_id = p_user_id;
  if to_regclass('public.push_subscriptions') is not null then
    execute 'delete from public.push_subscriptions where household_id = $1 and user_id = $2' using p_household_id, p_user_id;
  end if;
  -- 예전 초대 번호로 다시 들어오지 못하게 지금 번호를 끝내요
  update public.household_short_invites set expires_at = now() where household_id = p_household_id and expires_at > now();
  return json_build_object('ok', true);
end; $$;

revoke all on function public.my_fridges() from public, anon;
revoke all on function public.fridge_members(uuid) from public, anon;
revoke all on function public.create_fridge(text) from public, anon;
revoke all on function public.leave_fridge(uuid) from public, anon;
revoke all on function public.remove_fridge_member(uuid, uuid) from public, anon;
grant execute on function public.my_fridges() to authenticated;
grant execute on function public.fridge_members(uuid) to authenticated;
grant execute on function public.create_fridge(text) to authenticated;
grant execute on function public.leave_fridge(uuid) to authenticated;
grant execute on function public.remove_fridge_member(uuid, uuid) to authenticated;

-- 확인: 맨 아래에 ok 한 줄이 보이면 설치 완료예요.
select 'ok' as "냉장고 여러 개 설치";
