-- 냉큼: 보너스 포인트 함께 쓰는 자리 + 의견 보내기 포인트 (사용자 결정 2026-12-26)
-- Supabase 대시보드 > SQL Editor 에 이 파일 전체를 붙여 넣고 Run 하면 돼요. 여러 번 실행해도 괜찮아요.
-- 친구 초대·냉장고 파먹기·영수증 이름 알려주기 SQL은 이 파일을 먼저 실행한 다음에 실행해요.
--
-- [보너스 포인트] 미션이 아닌 모든 보너스는 nk_give_bonus 하나로만 줘요.
--   - 원장 종류는 'bonus', memo 칸에 '종류:열쇠'를 적어요 (예: 'feedback:first').
--   - 같은 냉장고에 같은 '종류:열쇠'는 한 번만. 이미 줬으면 0을 돌려줘요(오류 아님).
--   - 새 보너스를 만들 때 표 규칙이나 nk_points_move를 다시 만들지 않아도 돼요.
--
-- [의견 보내기]
--   - 의견을 보내면 냉장고 하나에 처음 한 번 1,000P. 그 뒤에도 의견은 보낼 수 있어요.
--   - 의견이 앱에 반영되면 1,000P 더 (의견마다 한 번). 운영자만 할 수 있어요:
--     Supabase > Table Editor > app_feedback 에서 그 의견의 adopted 칸을 TRUE로 바꾸면 바로 들어가요.
--     실수로 켰으면 FALSE로 돌려도 포인트는 안 빠져요. admin_adjust_points로 빼요.
--   - 좋은 말이든 아쉬운 말이든 똑같이 줘요. 스토어 후기·별점과는 아무 상관이 없어요(묻지도 않아요).
--     애플·구글은 후기에 보상을 주면 앱을 내릴 수 있어서, 이 포인트를 후기와 엮으면 안 돼요.
--   - 띄어쓰기를 빼고 10글자부터, 모두 1,000글자까지. 한 사람이 24시간에 5개까지.
-- 보너스도 다른 포인트처럼 구독료로만 쓰고 1년 뒤에 사라져요.

create or replace function public.nk_feedback_points() returns int language sql immutable as $$ select 1000 $$;
create or replace function public.nk_feedback_adopt_points() returns int language sql immutable as $$ select 1000 $$;

-- 1) 의견 표. 앱에서 직접 읽거나 쓸 수 없고 아래 send_feedback 으로만 넣어요.
create table if not exists public.app_feedback (
  id bigint generated always as identity primary key,
  created_at timestamptz not null default now(),
  body text not null check (char_length(body) between 1 and 1000),
  adopted boolean not null default false,  -- 앱에 반영했으면 TRUE로 바꿔요 → 1,000P가 들어가요 (운영자만)
  adopted_at timestamptz,
  earned int not null default 0,        -- 보낼 때 받은 포인트 (처음 한 번 1000, 그 뒤 0)
  household_id uuid references public.households(id) on delete set null,
  user_id uuid not null references auth.users(id) on delete cascade,   -- 계정을 지우면 의견도 지워져요
  request_id uuid not null unique       -- 인터넷이 느려 같은 의견이 두 번 와도 한 번만 넣어요
);
create index if not exists app_feedback_user_idx on public.app_feedback(user_id, created_at desc);
alter table public.app_feedback enable row level security;
revoke all on public.app_feedback from anon, authenticated;

-- 2) 원장에 '보너스' 종류 더하기
alter table public.point_ledger drop constraint if exists point_ledger_kind_check;
alter table public.point_ledger add constraint point_ledger_kind_check
  check (kind in ('mission_day', 'coupon_claim', 'coupon_return', 'adjust', 'expire', 'bonus'));
alter table public.point_ledger drop constraint if exists point_ledger_bonus_check;
alter table public.point_ledger add constraint point_ledger_bonus_check
  check (kind <> 'bonus' or (delta > 0 and memo is not null and memo ~ '^[a-z][a-z_]*:.+$'));
-- 같은 냉장고에 같은 보너스('종류:열쇠')는 한 번만
create unique index if not exists point_ledger_one_bonus
  on public.point_ledger(household_id, memo) where kind = 'bonus';

-- 3) 지갑·원장·묶음을 같이 바꾸는 함수: 보너스도 미션처럼 새 묶음으로 넣어요 (그 밖은 그대로)
CREATE OR REPLACE FUNCTION public.nk_points_move(p_household_id uuid, p_delta integer, p_kind text, p_day date, p_coupon_id uuid, p_user uuid, p_memo text)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare nb int; lid bigint; need int; take int; lot record; u record; today date := public.nk_kst_today();
begin
  update public.point_wallets
     set balance = balance + p_delta,
         -- 모은 포인트: 미션·보너스·운영자 보상만 / 쓴 포인트: 쿠폰 받기(+), 쿠폰 되돌리기(−)
         earned_total = earned_total + case when p_kind in ('mission_day', 'bonus') or (p_kind = 'adjust' and p_delta > 0) then p_delta else 0 end,
         used_total = used_total + case when p_kind in ('coupon_claim', 'coupon_return') then -p_delta else 0 end,
         updated_at = now()
   where household_id = p_household_id
  returning balance into nb;           -- 0 밑으로 가면 표 규칙(check) 때문에 오류가 나고 전부 취소돼요
  if nb is null then raise exception 'WALLET_MISSING'; end if;
  insert into public.point_ledger(household_id, delta, balance_after, kind, day, coupon_id, user_id, memo)
  values (p_household_id, p_delta, nb, p_kind, p_day, p_coupon_id, p_user, p_memo)
  returning id into lid;
 
  if p_kind in ('mission_day', 'bonus', 'adjust') and p_delta > 0 then
    insert into public.point_lots(household_id, ledger_id, amount, remaining, expires_on)
    values (p_household_id, lid, p_delta, p_delta, (coalesce(p_day, today) + interval '1 year')::date);
  elsif p_kind in ('coupon_claim', 'adjust') and p_delta < 0 then
    need := -p_delta;
    for lot in select * from public.point_lots
                where household_id = p_household_id and remaining > 0
                order by expires_on, id for update loop
      exit when need <= 0;
      take := least(need, lot.remaining);
      update public.point_lots set remaining = remaining - take where id = lot.id;
      insert into public.point_lot_uses(ledger_id, lot_id, amount) values (lid, lot.id, take);
      need := need - take;
    end loop;
    if need > 0 then raise exception 'LOTS_MISMATCH'; end if;
  elsif p_kind = 'coupon_return' then
    need := p_delta;
    for u in select lu.lot_id, lu.amount from public.point_lot_uses lu
               join public.point_ledger cl on cl.id = lu.ledger_id
              where cl.kind = 'coupon_claim' and cl.coupon_id = p_coupon_id loop
      update public.point_lots
         set remaining = remaining + u.amount,
             expires_on = greatest(expires_on, today + 30)
       where id = u.lot_id;
      need := need - u.amount;
    end loop;
    if need <> 0 then raise exception 'LOTS_MISMATCH'; end if;
  elsif p_kind <> 'expire' and p_kind <> 'mission_day' then
    raise exception 'BAD_MOVE';
  end if;
  return nb;
end; $function$
;
revoke all on function public.nk_points_move(uuid, int, text, date, uuid, uuid, text) from public, anon, authenticated;

-- 보너스 주기 (서버 함수 안에서만 불러요. 앱에서는 부를 수 없어요)
--   p_type: 영어 소문자와 _ (앱 index.html의 PT_BONUS에서 내역 이름을 정해요)
--   p_key : 겹침을 막는 열쇠. 한 번만이면 'first', 하루 한 번이면 날짜, 한 달 한 번이면 '2026-12', 사람마다면 그 번호
--   돌려주는 값: 이번에 새로 준 포인트. 이미 줬으면 0
--   부르는 함수가 먼저 가족인지(nk_require_member)와 받을 자격을 확인해야 해요.
--   냉장고 두 곳에 한꺼번에 줄 때는 household_id가 작은 쪽부터 불러요(서로 기다리다 멈추지 않게).
create or replace function public.nk_give_bonus(p_household_id uuid, p_type text, p_key text, p_points int, p_user uuid default null)
returns int language plpgsql security definer set search_path = public as $$
declare m text := p_type || ':' || p_key;
begin
  if p_household_id is null or coalesce(p_type, '') !~ '^[a-z][a-z_]*$' or coalesce(p_key, '') = '' then raise exception 'BAD_BONUS'; end if;
  if p_points is null or p_points <= 0 then raise exception 'BAD_BONUS'; end if;
  perform public.nk_lock_wallet(p_household_id);   -- 동시에 와도 한 명씩
  if exists (select 1 from public.point_ledger
              where household_id = p_household_id and kind = 'bonus' and memo = m) then
    return 0;
  end if;
  perform public.nk_points_move(p_household_id, p_points, 'bonus', null, null, p_user, m);
  return p_points;
end; $$;
revoke all on function public.nk_give_bonus(uuid, text, text, int, uuid) from public, anon, authenticated;

-- 내역에 어떤 보너스인지 같이 알려 줘요 (그 밖은 그대로)
CREATE OR REPLACE FUNCTION public.get_point_history(p_household_id uuid, p_limit integer DEFAULT 30, p_before_id bigint DEFAULT NULL::bigint)
 RETURNS json
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare me uuid := public.nk_require_member(p_household_id);
begin
  return coalesce((
    select json_agg(json_build_object(
             'id', l.id, 'kind', l.kind, 'delta', l.delta, 'balance_after', l.balance_after,
             'day', l.day, 'mine', l.user_id = me,
             'at', l.created_at, 'kst_date', (l.created_at at time zone 'Asia/Seoul')::date,
             'memo', case when l.kind in ('coupon_return', 'expire') then l.memo else null end,
             'bonus', case when l.kind = 'bonus' then split_part(l.memo, ':', 1) else null end)
           order by l.id desc)
      from (select * from public.point_ledger
             where household_id = p_household_id and (p_before_id is null or id < p_before_id)
             order by id desc limit least(greatest(coalesce(p_limit, 30), 1), 100)) l
  ), '[]'::json);
end; $function$
;
revoke all on function public.get_point_history(uuid, int, bigint) from public, anon;
grant execute on function public.get_point_history(uuid, int, bigint) to authenticated;

-- 4) 포인트 상태에 의견 칸 더하기 (그 밖은 그대로)
CREATE OR REPLACE FUNCTION public.get_points(p_household_id uuid)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  me uuid := public.nk_require_member(p_household_id);
  w public.point_wallets;
  c public.free_month_coupons;
  today date := public.nk_kst_today();
  soon record;
begin
  w := public.nk_lock_wallet(p_household_id);   -- 기간 지난 포인트를 먼저 정리해요
  -- 30일 안에 사라질 포인트 (가장 먼저 사라지는 날 기준)
  select min(expires_on) as first_on,
         sum(remaining) filter (where expires_on = (select min(expires_on) from public.point_lots
                                                    where household_id = p_household_id and remaining > 0)) as first_pts,
         sum(remaining) as total_pts
    into soon
    from public.point_lots
   where household_id = p_household_id and remaining > 0 and expires_on <= today + 30;
  select * into c from public.free_month_coupons
   where household_id = p_household_id and status in ('ready', 'sent') limit 1;
  return json_build_object(
    'balance', coalesce(w.balance, 0),
    'earned_total', coalesce(w.earned_total, 0),
    'used_total', coalesce(w.used_total, 0),
    'goal', public.nk_free_month_points(),
    'day_points', public.nk_day_points(),
    'today', today,
    'today_earned', exists (select 1 from public.point_ledger
                             where household_id = p_household_id and kind = 'mission_day' and day = today),
    'my_steps', coalesce((select json_agg(step order by step) from public.mission_steps
                           where household_id = p_household_id and day = today and user_id = me), '[]'::json),
    'coupon', case when c.id is null then null else json_build_object(
                'id', c.id, 'status', c.status, 'points', c.points, 'claimed_at', c.claimed_at) end,
    'can_claim', c.id is null and coalesce(w.balance, 0) >= public.nk_free_month_points(),
    -- 곧 사라질 포인트: first_on 날에 first_points가 사라지고, 30일 안에 모두 points만큼 사라져요
    'expiring', case when soon.first_on is null then null else json_build_object(
                  'first_on', soon.first_on, 'first_points', soon.first_pts, 'points', soon.total_pts) end,
    -- 의견 보내기: 몇 점 주는지, 이 냉장고가 이미 받았는지
    'feedback', json_build_object(
                  'points', public.nk_feedback_points(),
                  'adopt_points', public.nk_feedback_adopt_points(),
                  'earned', exists (select 1 from public.point_ledger
                                     where household_id = p_household_id and kind = 'bonus' and memo = 'feedback:first'))
  );
end; $function$
;
revoke all on function public.get_points(uuid) from public, anon;
grant execute on function public.get_points(uuid) to authenticated;

-- 5) 의견 보내기
create or replace function public.send_feedback(p_household_id uuid, p_request_id uuid, p_body text)
returns json language plpgsql security definer set search_path = public as $$
declare
  me uuid := public.nk_require_member(p_household_id);
  t text := btrim(coalesce(p_body, ''), E' \t\r\n');
  w public.point_wallets;
  f public.app_feedback;
  give int := 0;
begin
  if p_request_id is null then raise exception 'REQUEST_ID_REQUIRED'; end if;
  if char_length(regexp_replace(t, '\s', '', 'g')) < 10 then return json_build_object('ok', false, 'reason', 'TOO_SHORT'); end if;
  if char_length(t) > 1000 then return json_build_object('ok', false, 'reason', 'TOO_LONG'); end if;

  w := public.nk_lock_wallet(p_household_id);   -- 가족이 동시에 보내도 한 명씩

  select * into f from public.app_feedback where request_id = p_request_id;
  if f.id is not null then
    if f.user_id <> me then raise exception 'REQUEST_ID_REUSED'; end if;
    return json_build_object('ok', true, 'again', true, 'earned', f.earned, 'balance', w.balance);
  end if;

  if (select count(*) from public.app_feedback
       where user_id = me and created_at > now() - interval '24 hours') >= 5 then
    return json_build_object('ok', false, 'reason', 'TOO_MANY');
  end if;

  give := public.nk_give_bonus(p_household_id, 'feedback', 'first', public.nk_feedback_points(), me);
  insert into public.app_feedback(body, earned, household_id, user_id, request_id)
  values (t, give, p_household_id, me, p_request_id);

  return json_build_object('ok', true, 'earned', give, 'balance', w.balance + give);
end; $$;
revoke all on function public.send_feedback(uuid, uuid, text) from public, anon;
grant execute on function public.send_feedback(uuid, uuid, text) to authenticated;

-- 6) 의견 채택: 운영자가 Table Editor에서 adopted를 TRUE로 바꾸면 그 의견을 보낸 냉장고에 1,000P (의견마다 한 번)
create or replace function public.nk_feedback_adopted()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.adopted and not old.adopted then
    new.adopted_at := coalesce(old.adopted_at, now());
    if new.household_id is not null then
      perform public.nk_give_bonus(new.household_id, 'feedback_adopted', new.id::text, public.nk_feedback_adopt_points(), new.user_id);
    end if;
  end if;
  return new;
end; $$;
revoke all on function public.nk_feedback_adopted() from public, anon, authenticated;
drop trigger if exists app_feedback_adopted on public.app_feedback;
create trigger app_feedback_adopted before update of adopted on public.app_feedback
  for each row execute function public.nk_feedback_adopted();
