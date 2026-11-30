-- 냉큼: 출시 준비 (한 번만 실행)
-- Supabase 대시보드 > SQL Editor 에 이 파일 전체를 붙여 넣고 Run 하면 돼요.
-- 여러 번 실행해도 괜찮아요. 기존 데이터는 지우지 않아요.
--
-- 들어 있는 것
--   1) AI 횟수 제한: 냉장고마다 한 달에 영수증 10번, 레시피 가져오기 5번
--   2) 가족이 동시에 고쳐도 덮어쓰지 않게: 저장할 때 버전 번호를 확인해요
--   3) 계정 지우기: 앱 안 [계정 지우기] 버튼이 부르는 함수

-- ─────────────────────────────────────────────
-- 1) AI 횟수 제한
-- ─────────────────────────────────────────────

-- 한 달에 몇 번까지 쓸 수 있는지. Table Editor 에서 숫자만 바꾸면 바로 적용돼요.
create table if not exists public.ai_limits (
  kind text primary key,             -- 'receipt' 영수증 찍기, 'recipe' 레시피 가져오기
  monthly_limit int not null check (monthly_limit >= 0)
);
insert into public.ai_limits(kind, monthly_limit) values
  ('receipt', 10),
  ('recipe', 5)
on conflict (kind) do nothing;

-- 냉장고마다, 달마다 몇 번 썼는지
create table if not exists public.ai_usage (
  household_id uuid not null references public.households(id) on delete cascade,
  kind text not null references public.ai_limits(kind),
  month text not null,               -- 한국 시간 기준 'YYYY-MM'
  used int not null default 0,
  updated_at timestamptz not null default now(),
  primary key (household_id, kind, month)
);

-- 두 표 모두 함수로만 읽고 써요 (앱에서 직접 숫자를 바꿀 수 없어요).
alter table public.ai_limits enable row level security;
alter table public.ai_usage enable row level security;

create or replace function public.nk_month()
returns text language sql stable as $$
  select to_char(now() at time zone 'Asia/Seoul', 'YYYY-MM');
$$;

-- 한 번 쓰기. 한도 안이면 1을 더하고 ok=true, 다 썼으면 ok=false.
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

-- AI가 실패했을 때 쓴 횟수를 돌려줘요.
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
   where household_id = p_household_id and kind = p_kind and month = public.nk_month();
end; $$;

-- 이번 달에 몇 번 남았는지 (앱 화면에 보여 줄 때)
create or replace function public.get_ai_credits(p_household_id uuid)
returns json language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
  if not exists (select 1 from public.household_members
                  where household_id = p_household_id and user_id = auth.uid()) then
    raise exception 'NOT_A_MEMBER';
  end if;
  return (
    select coalesce(json_object_agg(l.kind, json_build_object(
             'used', coalesce(u.used, 0),
             'limit', l.monthly_limit,
             'left', greatest(l.monthly_limit - coalesce(u.used, 0), 0))), '{}'::json)
      from public.ai_limits l
      left join public.ai_usage u
        on u.kind = l.kind and u.household_id = p_household_id and u.month = public.nk_month()
  );
end; $$;

revoke all on function public.use_ai_credit(uuid, text) from public, anon;
revoke all on function public.refund_ai_credit(uuid, text) from public, anon;
revoke all on function public.get_ai_credits(uuid) from public, anon;
grant execute on function public.use_ai_credit(uuid, text) to authenticated;
grant execute on function public.refund_ai_credit(uuid, text) to authenticated;
grant execute on function public.get_ai_credits(uuid) to authenticated;

-- ─────────────────────────────────────────────
-- 2) 가족이 동시에 고쳐도 덮어쓰지 않게
-- ─────────────────────────────────────────────
-- 저장할 때마다 버전 번호가 1씩 올라가요.
-- 앱이 "내가 본 버전"을 같이 보내고, 그 사이 가족이 먼저 저장했으면
-- 저장하지 않고 가족이 저장한 내용을 돌려줘요. 앱은 두 내용을 합쳐서 다시 저장해요.

alter table public.households add column if not exists state_version bigint not null default 0;

-- 예전 앱이 함수 없이 바로 저장해도 버전 번호가 올라가게 해요.
create or replace function public.nk_bump_state_version()
returns trigger language plpgsql as $$
begin
  if new.state is distinct from old.state and new.state_version = old.state_version then
    new.state_version := old.state_version + 1;
  end if;
  return new;
end; $$;
drop trigger if exists nk_bump_state_version on public.households;
create trigger nk_bump_state_version before update on public.households
for each row execute function public.nk_bump_state_version();

create or replace function public.save_household_state(
  p_household_id uuid,
  p_base_version bigint,
  p_name text,
  p_state jsonb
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

  update public.households
     set state = p_state,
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

revoke all on function public.save_household_state(uuid, bigint, text, jsonb) from public, anon;
grant execute on function public.save_household_state(uuid, bigint, text, jsonb) to authenticated;

-- ─────────────────────────────────────────────
-- 3) 계정 지우기
-- ─────────────────────────────────────────────
-- 혼자 쓰던 냉장고는 같이 지워져요.
-- 가족이 남아 있는 냉장고는 그대로 두고, 나만 빠져요 (가족 중 한 명이 주인이 돼요).

create or replace function public.delete_my_account()
returns json language plpgsql security definer set search_path = public, auth as $$
declare
  me uuid := auth.uid();
  h record;
  heir uuid;
  fk record;
  deleted_fridges int := 0;
  left_fridges int := 0;
  has_created_by boolean;
begin
  if me is null then raise exception 'LOGIN_REQUIRED'; end if;

  select exists (select 1 from information_schema.columns
                  where table_schema = 'public' and table_name = 'households'
                    and column_name = 'created_by') into has_created_by;

  for h in select household_id from public.household_members where user_id = me loop
    select user_id into heir from public.household_members
     where household_id = h.household_id and user_id <> me
     order by joined_at limit 1;

    if heir is null then
      -- 나 혼자 쓰던 냉장고: 재료·가계부·아기 정보까지 모두 지워요.
      delete from public.households where id = h.household_id;
      deleted_fridges := deleted_fridges + 1;
    else
      update public.household_members set role = 'owner'
       where household_id = h.household_id and user_id = heir;
      if has_created_by then
        execute 'update public.households set created_by = $1 where id = $2 and created_by = $3'
          using heir, h.household_id, me;
      end if;
      delete from public.household_members where household_id = h.household_id and user_id = me;
      left_fridges := left_fridges + 1;
    end if;
  end loop;

  -- 내 계정을 가리키는 칸이 남아 있으면 계정이 안 지워져서, 비울 수 있는 칸은 비워요.
  for fk in
    select c.conrelid::regclass as tbl, a.attname as col, a.attnotnull as notnull, c.confdeltype as del
      from pg_constraint c
      join pg_attribute a on a.attrelid = c.conrelid and a.attnum = any (c.conkey)
     where c.contype = 'f' and c.confrelid = 'auth.users'::regclass
       and c.connamespace = 'public'::regnamespace
  loop
    if fk.del = 'c' then continue; end if;          -- 계정이 지워지면 같이 지워지는 칸
    if not fk.notnull then
      execute format('update %s set %I = null where %I = $1', fk.tbl, fk.col, fk.col) using me;
    else
      execute format('delete from %s where %I = $1', fk.tbl, fk.col) using me;
    end if;
  end loop;

  delete from auth.users where id = me;
  return json_build_object('ok', true, 'deleted_fridges', deleted_fridges, 'left_fridges', left_fridges);
end; $$;

revoke all on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;
