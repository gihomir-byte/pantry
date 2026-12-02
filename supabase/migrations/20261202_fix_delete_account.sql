-- 냉큼: [계정 지우기] 고치기 (2026-12-02)
-- 오류: column "joined_at" does not exist — 실제 household_members 표에 joined_at 칸이 없었어요.
-- 칸이 있든 없든 돌아가게 바꿨어요. role 칸도 있을 때만 바꿔요.
-- Supabase 대시보드 > SQL Editor 에 이 파일 전체를 붙여 넣고 Run 해요. 여러 번 실행해도 괜찮아요.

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
  has_role boolean;
  order_col text;
begin
  if me is null then raise exception 'LOGIN_REQUIRED'; end if;

  select exists (select 1 from information_schema.columns
                  where table_schema = 'public' and table_name = 'households'
                    and column_name = 'created_by') into has_created_by;
  select exists (select 1 from information_schema.columns
                  where table_schema = 'public' and table_name = 'household_members'
                    and column_name = 'role') into has_role;
  -- 먼저 들어온 가족에게 넘겨요. 들어온 시각 칸이 없으면 아무 가족에게나 넘겨요.
  select column_name into order_col from information_schema.columns
   where table_schema = 'public' and table_name = 'household_members'
     and column_name in ('joined_at', 'created_at')
   order by column_name = 'joined_at' desc limit 1;

  for h in select household_id from public.household_members where user_id = me loop
    execute format('select user_id from public.household_members where household_id = $1 and user_id <> $2 order by %s limit 1',
                   coalesce(quote_ident(order_col), 'user_id'))
      into heir using h.household_id, me;

    if heir is null then
      -- 나 혼자 쓰던 냉장고: 재료·가계부까지 모두 지워요.
      delete from public.households where id = h.household_id;
      deleted_fridges := deleted_fridges + 1;
    else
      if has_role then
        execute 'update public.household_members set role = ''owner'' where household_id = $1 and user_id = $2'
          using h.household_id, heir;
      end if;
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
    if fk.del = 'c' then continue; end if;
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
