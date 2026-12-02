-- 냉큼: 포인트와 [한 달 무료 받기] (2026-12-02)
-- Supabase 대시보드 > SQL Editor 에 이 파일 전체를 붙여 넣고 Run 하면 돼요.
-- 여러 번 실행해도 괜찮아요. 기존 표(냉장고·가족)는 건드리지 않고, 새 표 4개와 함수만 더해요.
--
-- 규칙 (사용자 결정 2026-12-02)
--   - 하루 미션 3개(새로 들어온 재료 / 사용한 재료 / 냉장고와 맞추기)를 한 사람이 모두 끝내면 그 냉장고에 100P.
--   - 냉장고 하나에 하루 한 번만(가족이 여럿이어도 100P). 날짜는 한국 시간 자정에 바뀌어요.
--   - 5,900P가 모이면 [한 달 무료 받기]를 눌러 쿠폰을 받아요. 누르는 순간 5,900P가 빠져요.
--   - 포인트는 구독료로만 써요. 현금으로 바꿀 수 없어요.
--   - 유효기간 1년 (사용자 결정 2026-12-02): 모은 날부터 1년이 지나면 그 포인트는 사라져요.
--     쓸 때는 오래된 포인트부터 써요. 쿠폰을 되돌려 받으면 원래 포인트로 돌아가고, 남은 기간이 30일보다 짧으면 30일로 늘려 줘요.
--
-- 돈과 이어진 부분이라 지키는 것
--   1) 포인트 숫자는 서버만 바꿔요. 앱은 "이 미션 했어요"만 알리고, 몇 점 줄지는 서버가 정해요.
--      표에 직접 쓰는 길은 막혀 있고(RLS), 아래 함수로만 읽고 써요.
--   2) 모든 더하기·빼기는 원장(point_ledger)에 한 줄씩 남아요. 지갑 잔액 = 원장 합계.
--   3) 같은 냉장고·같은 날 100P는 한 번만 (서버 잠금 + 유일 색인 두 겹).
--   4) [한 달 무료 받기]는 두 번 눌러도, 가족 둘이 동시에 눌러도 쿠폰 1장·5,900P 한 번만 빠져요.
--   5) 잔액은 0 밑으로 내려갈 수 없어요 (표 규칙).
--   6) 애플에서 무료 적용이 안 되면 서버가 쿠폰을 되돌리고 5,900P를 다시 넣어요 (쿠폰마다 한 번만).

-- ─────────────────────────────────────────────
-- 0) 정해 둔 숫자
-- ─────────────────────────────────────────────
create or replace function public.nk_day_points() returns int language sql immutable as $$ select 100 $$;
create or replace function public.nk_free_month_points() returns int language sql immutable as $$ select 5900 $$;
-- 한국 날짜 (서버 시계 기준. 휴대폰 시계를 바꿔도 소용없어요)
create or replace function public.nk_kst_today() returns date language sql stable as $$
  select (now() at time zone 'Asia/Seoul')::date
$$;

-- ─────────────────────────────────────────────
-- 1) 표
-- ─────────────────────────────────────────────

-- 냉장고 지갑: 지금 잔액 한 줄. 동시에 누를 때 이 줄을 잠가서 한 명씩 처리해요.
create table if not exists public.point_wallets (
  household_id uuid primary key references public.households(id) on delete cascade,
  balance int not null default 0 check (balance >= 0),
  earned_total int not null default 0 check (earned_total >= 0),
  used_total int not null default 0 check (used_total >= 0),
  updated_at timestamptz not null default now()
);

-- 원장: 포인트가 바뀔 때마다 한 줄. 고치거나 지우지 않아요(냉장고를 지우면 같이 지워져요).
create table if not exists public.point_ledger (
  id bigint generated always as identity primary key,
  household_id uuid not null references public.households(id) on delete cascade,
  delta int not null check (delta <> 0),
  balance_after int not null check (balance_after >= 0),
  kind text not null,       -- mission_day / coupon_claim / coupon_return / adjust / expire (아래 규칙)
  day date,                 -- mission_day: 한국 날짜
  coupon_id uuid,           -- coupon_claim / coupon_return: 어떤 쿠폰인지
  user_id uuid references auth.users(id) on delete set null,  -- 누가 했는지 (계정을 지우면 빈칸)
  memo text,
  created_at timestamptz not null default now(),
  check ((kind = 'mission_day') = (day is not null)),
  check ((kind in ('coupon_claim', 'coupon_return')) = (coupon_id is not null)),
  check (kind <> 'mission_day' or delta > 0),
  check (kind <> 'coupon_claim' or delta < 0),
  check (kind <> 'coupon_return' or delta > 0)
);
-- 종류 규칙 (이미 표가 있어도 새 규칙으로 바꿔요)
alter table public.point_ledger drop constraint if exists point_ledger_kind_check;
alter table public.point_ledger add constraint point_ledger_kind_check
  check (kind in ('mission_day', 'coupon_claim', 'coupon_return', 'adjust', 'expire'));
alter table public.point_ledger drop constraint if exists point_ledger_expire_check;
alter table public.point_ledger add constraint point_ledger_expire_check check (kind <> 'expire' or delta < 0);

-- 포인트 묶음: 들어온 포인트 한 덩어리마다 한 줄. 언제 사라지는지와 남은 양을 적어요.
-- 지갑 잔액 = 모든 묶음의 남은 양 합계.
create table if not exists public.point_lots (
  id bigint generated always as identity primary key,
  household_id uuid not null references public.households(id) on delete cascade,
  ledger_id bigint not null unique references public.point_ledger(id) on delete cascade,  -- 들어온 원장 줄
  amount int not null check (amount > 0),
  remaining int not null check (remaining >= 0 and remaining <= amount),
  expires_on date not null,   -- 이 날(한국 시간)이 되면 사라져요
  created_at timestamptz not null default now()
);
create index if not exists point_lots_open_idx on public.point_lots(household_id, expires_on, id) where remaining > 0;

-- 어떤 쓰기(쿠폰 받기·운영자 빼기·사라짐)가 어느 묶음에서 얼마를 가져갔는지
create table if not exists public.point_lot_uses (
  ledger_id bigint not null references public.point_ledger(id) on delete cascade,
  lot_id bigint not null references public.point_lots(id) on delete cascade,
  amount int not null check (amount > 0),
  primary key (ledger_id, lot_id)
);
create unique index if not exists point_ledger_one_day
  on public.point_ledger(household_id, day) where kind = 'mission_day';
create unique index if not exists point_ledger_one_claim
  on public.point_ledger(coupon_id) where kind = 'coupon_claim';
create unique index if not exists point_ledger_one_return
  on public.point_ledger(coupon_id) where kind = 'coupon_return';
create index if not exists point_ledger_household_idx
  on public.point_ledger(household_id, id desc);

-- 오늘 누가 어떤 미션을 했는지 (new: 새로 들어온 재료, used: 사용한 재료, check: 냉장고와 맞추기)
create table if not exists public.mission_steps (
  household_id uuid not null references public.households(id) on delete cascade,
  day date not null,
  user_id uuid not null references auth.users(id) on delete cascade,
  step text not null check (step in ('new', 'used', 'check')),
  created_at timestamptz not null default now(),
  primary key (household_id, day, user_id, step)
);

-- 한 달 무료 쿠폰
--   ready    : 받았어요. 아직 애플 결제에 쓰지 않았어요. (이때만 사용자가 되돌릴 수 있어요)
--   sent     : 애플에 무료 혜택을 걸었어요. 다음 결제가 0원으로 끝나는지 기다려요.
--   used     : 0원 결제가 확인됐어요. 끝.
--   returned : 쓰지 않고 되돌렸어요. 5,900P가 다시 들어갔어요.
create table if not exists public.free_month_coupons (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households(id) on delete cascade,
  points int not null check (points > 0),
  status text not null default 'ready' check (status in ('ready', 'sent', 'used', 'returned')),
  request_id uuid not null unique,      -- 앱이 버튼을 누를 때마다 새로 만드는 번호. 같은 번호로 두 번 오면 처음 결과를 그대로 돌려줘요.
  claimed_by uuid references auth.users(id) on delete set null,
  claimed_at timestamptz not null default now(),
  sent_at timestamptz,
  used_at timestamptz,
  returned_at timestamptz,
  return_reason text,
  store text,                           -- 'apple' (나중에 'google')
  store_offer_ref text,                 -- 애플 오퍼 이름이나 오퍼 코드
  store_transaction_id text unique,     -- 0원으로 끝난 결제 번호 (같은 결제로 두 번 처리 안 되게)
  check ((status = 'used') = (used_at is not null)),
  check ((status = 'returned') = (returned_at is not null))
);
-- 냉장고 하나에 아직 안 끝난 쿠폰(ready/sent)은 한 장만
create unique index if not exists free_month_coupons_one_open
  on public.free_month_coupons(household_id) where status in ('ready', 'sent');

-- 앱에서 표를 직접 읽거나 쓸 수 없어요. 아래 함수로만.
alter table public.point_wallets enable row level security;
alter table public.point_ledger enable row level security;
alter table public.mission_steps enable row level security;
alter table public.free_month_coupons enable row level security;
alter table public.point_lots enable row level security;
alter table public.point_lot_uses enable row level security;
revoke all on public.point_wallets, public.point_ledger, public.mission_steps, public.free_month_coupons,
  public.point_lots, public.point_lot_uses from anon, authenticated;

-- 이 파일을 예전에 이미 실행해서 포인트가 있는 냉장고: 남은 포인트를 최근에 들어온 것부터 묶음으로 만들어 둬요
-- (오래된 것부터 썼다고 보고). 처음 실행하는 경우에는 아무 일도 안 해요.
do $$
declare w record; l record; need int; take int;
begin
  for w in select * from public.point_wallets pw
            where pw.balance > 0 and not exists (select 1 from public.point_lots x where x.household_id = pw.household_id) loop
    need := w.balance;
    for l in select * from public.point_ledger
              where household_id = w.household_id and delta > 0 and kind in ('mission_day', 'adjust')
              order by id desc loop
      exit when need <= 0;
      take := least(need, l.delta);
      insert into public.point_lots(household_id, ledger_id, amount, remaining, expires_on)
      values (w.household_id, l.id, l.delta, take,
              (coalesce(l.day, (l.created_at at time zone 'Asia/Seoul')::date) + interval '1 year')::date);
      need := need - take;
    end loop;
    if need > 0 then raise exception 'BACKFILL_MISMATCH %', w.household_id; end if;
  end loop;
end $$;

-- ─────────────────────────────────────────────
-- 2) 안에서만 쓰는 함수 (앱에서 부를 수 없어요)
-- ─────────────────────────────────────────────

create or replace function public.nk_require_member(p_household_id uuid)
returns uuid language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
  if p_household_id is null or not exists (
    select 1 from public.household_members
     where household_id = p_household_id and user_id = auth.uid()) then
    raise exception 'NOT_A_MEMBER';
  end if;
  return auth.uid();
end; $$;

-- 지갑 줄을 잠가요. 없으면 만들고 잠가요. 이 잠금이 끝날 때까지 같은 냉장고의 다른 포인트 처리는 기다려요.
create or replace function public.nk_lock_wallet(p_household_id uuid)
returns public.point_wallets language plpgsql security definer set search_path = public as $$
declare w public.point_wallets;
begin
  insert into public.point_wallets(household_id) values (p_household_id) on conflict (household_id) do nothing;
  perform 1 from public.point_wallets where household_id = p_household_id for update;
  perform public.nk_expire_points(p_household_id);   -- 기간 지난 포인트부터 정리
  select * into w from public.point_wallets where household_id = p_household_id;
  return w;
end; $$;

-- 지갑·원장·묶음을 같이 바꿔요. 꼭 nk_lock_wallet 다음에 불러요.
--   들어올 때(미션·운영자 +): 새 묶음, 1년 뒤 사라짐
--   쓸 때(쿠폰 받기·운영자 −): 먼저 사라질 묶음부터 가져가요
--   쿠폰 되돌림: 그 쿠폰이 가져간 묶음에 그대로 돌려놔요. 남은 기간이 30일보다 짧으면 30일로 늘려요
--   사라짐(expire): nk_expire_points가 묶음을 직접 비운 뒤 원장만 적어요
create or replace function public.nk_points_move(
  p_household_id uuid, p_delta int, p_kind text, p_day date, p_coupon_id uuid, p_user uuid, p_memo text)
returns int language plpgsql security definer set search_path = public as $$
declare nb int; lid bigint; need int; take int; lot record; u record; today date := public.nk_kst_today();
begin
  update public.point_wallets
     set balance = balance + p_delta,
         -- 모은 포인트: 미션·운영자 보상만 / 쓴 포인트: 쿠폰 받기(+), 쿠폰 되돌리기(−)
         earned_total = earned_total + case when p_kind = 'mission_day' or (p_kind = 'adjust' and p_delta > 0) then p_delta else 0 end,
         used_total = used_total + case when p_kind in ('coupon_claim', 'coupon_return') then -p_delta else 0 end,
         updated_at = now()
   where household_id = p_household_id
  returning balance into nb;           -- 0 밑으로 가면 표 규칙(check) 때문에 오류가 나고 전부 취소돼요
  if nb is null then raise exception 'WALLET_MISSING'; end if;
  insert into public.point_ledger(household_id, delta, balance_after, kind, day, coupon_id, user_id, memo)
  values (p_household_id, p_delta, nb, p_kind, p_day, p_coupon_id, p_user, p_memo)
  returning id into lid;

  if p_kind in ('mission_day', 'adjust') and p_delta > 0 then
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
end; $$;

-- 기간이 지난 포인트 지우기 (안에서만). 꼭 nk_lock_wallet 다음에 불러요.
-- 따로 예약 작업 없이, 이 냉장고의 포인트를 보거나 쓸 때마다 먼저 처리해요.
create or replace function public.nk_expire_points(p_household_id uuid)
returns int language plpgsql security definer set search_path = public as $$
declare lot record; total int := 0; lid bigint;
begin
  for lot in select * from public.point_lots
              where household_id = p_household_id and remaining > 0 and expires_on <= public.nk_kst_today()
              order by expires_on, id for update loop
    update public.point_lots set remaining = 0 where id = lot.id;
    perform public.nk_points_move(p_household_id, -lot.remaining, 'expire', null, null, null,
                                  to_char(lot.expires_on, 'YYYY-MM-DD'));
    select max(id) into lid from public.point_ledger where household_id = p_household_id and kind = 'expire';
    insert into public.point_lot_uses(ledger_id, lot_id, amount) values (lid, lot.id, lot.remaining);
    total := total + lot.remaining;
  end loop;
  return total;
end; $$;

-- 쿠폰 되돌리기 (안에서만): ready/sent 쿠폰을 returned로 바꾸고 포인트를 다시 넣어요. 쿠폰마다 한 번만.
create or replace function public.nk_coupon_return(p_coupon_id uuid, p_reason text, p_user uuid, p_allow_sent boolean)
returns json language plpgsql security definer set search_path = public as $$
declare c public.free_month_coupons; nb int;
begin
  select * into c from public.free_month_coupons where id = p_coupon_id;
  if c.id is null then return json_build_object('ok', false, 'reason', 'NO_COUPON'); end if;
  perform public.nk_lock_wallet(c.household_id);
  select * into c from public.free_month_coupons where id = p_coupon_id for update;
  if c.status = 'returned' then
    return json_build_object('ok', true, 'already', true, 'status', c.status);
  end if;
  if c.status = 'used' then return json_build_object('ok', false, 'reason', 'ALREADY_USED'); end if;
  if c.status = 'sent' and not p_allow_sent then return json_build_object('ok', false, 'reason', 'ALREADY_SENT'); end if;
  update public.free_month_coupons
     set status = 'returned', returned_at = now(), return_reason = p_reason
   where id = c.id;
  nb := public.nk_points_move(c.household_id, c.points, 'coupon_return', null, c.id, p_user, p_reason);
  return json_build_object('ok', true, 'status', 'returned', 'balance', nb);
end; $$;

revoke all on function public.nk_require_member(uuid) from public, anon, authenticated;
revoke all on function public.nk_lock_wallet(uuid) from public, anon, authenticated;
revoke all on function public.nk_points_move(uuid, int, text, date, uuid, uuid, text) from public, anon, authenticated;
revoke all on function public.nk_coupon_return(uuid, text, uuid, boolean) from public, anon, authenticated;
revoke all on function public.nk_expire_points(uuid) from public, anon, authenticated;

-- ─────────────────────────────────────────────
-- 3) 앱이 부르는 함수
-- ─────────────────────────────────────────────

-- 지금 포인트 상태 (三 메뉴, 포인트 창)
create or replace function public.get_points(p_household_id uuid)
returns json language plpgsql volatile security definer set search_path = public as $$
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
                  'first_on', soon.first_on, 'first_points', soon.first_pts, 'points', soon.total_pts) end
  );
end; $$;

-- 미션 하나 했어요. 한 사람이 그날 3개를 다 하면 냉장고에 100P (그날 냉장고에 한 번만).
-- p_day: 비워 두면 오늘(한국 시간). 인터넷이 끊겼다가 늦게 보낼 때를 위해 어제까지만 받아요.
create or replace function public.record_mission_step(p_household_id uuid, p_step text, p_day date default null)
returns json language plpgsql security definer set search_path = public as $$
declare
  me uuid := public.nk_require_member(p_household_id);
  today date := public.nk_kst_today();
  d date := coalesce(p_day, today);
  n int;
  earned int := 0;
  nb int;
  w public.point_wallets;
begin
  if p_step not in ('new', 'used', 'check') then raise exception 'UNKNOWN_STEP'; end if;
  if d > today or d < today - 1 then
    return json_build_object('ok', false, 'reason', 'DAY_CLOSED', 'day', d, 'today', today);
  end if;

  insert into public.mission_steps(household_id, day, user_id, step)
  values (p_household_id, d, me, p_step)
  on conflict do nothing;

  select count(*) into n from public.mission_steps
   where household_id = p_household_id and day = d and user_id = me;

  if n >= 3 then
    w := public.nk_lock_wallet(p_household_id);   -- 가족이 동시에 끝내도 한 명씩
    if not exists (select 1 from public.point_ledger
                    where household_id = p_household_id and kind = 'mission_day' and day = d) then
      nb := public.nk_points_move(p_household_id, public.nk_day_points(), 'mission_day', d, null, me, null);
      earned := public.nk_day_points();
    end if;
  end if;

  return json_build_object(
    'ok', true, 'day', d, 'steps_done', n, 'earned', earned,
    'day_earned', exists (select 1 from public.point_ledger
                           where household_id = p_household_id and kind = 'mission_day' and day = d),
    'balance', coalesce((select balance from public.point_wallets where household_id = p_household_id), 0));
end; $$;

-- [한 달 무료 받기]
-- p_request_id: 앱이 버튼을 누를 때 만든 번호. 인터넷이 느려 같은 요청이 두 번 와도 처음 결과를 그대로 줘요.
create or replace function public.claim_free_month(p_household_id uuid, p_request_id uuid)
returns json language plpgsql security definer set search_path = public as $$
declare
  me uuid := public.nk_require_member(p_household_id);
  w public.point_wallets;
  c public.free_month_coupons;
  need int := public.nk_free_month_points();
  nb int;
begin
  if p_request_id is null then raise exception 'REQUEST_ID_REQUIRED'; end if;

  w := public.nk_lock_wallet(p_household_id);     -- 가족 둘이 동시에 눌러도 한 명씩

  select * into c from public.free_month_coupons where request_id = p_request_id;
  if c.id is not null then
    if c.household_id <> p_household_id then raise exception 'REQUEST_ID_REUSED'; end if;
    return json_build_object('ok', true, 'again', true, 'coupon_id', c.id, 'status', c.status, 'balance', w.balance);
  end if;

  select * into c from public.free_month_coupons
   where household_id = p_household_id and status in ('ready', 'sent') limit 1;
  if c.id is not null then
    return json_build_object('ok', false, 'reason', 'ALREADY_HAVE', 'coupon_id', c.id, 'status', c.status, 'balance', w.balance);
  end if;

  if w.balance < need then
    return json_build_object('ok', false, 'reason', 'NOT_ENOUGH', 'balance', w.balance, 'need', need);
  end if;

  insert into public.free_month_coupons(household_id, points, request_id, claimed_by)
  values (p_household_id, need, p_request_id, me)
  returning * into c;
  nb := public.nk_points_move(p_household_id, -need, 'coupon_claim', null, c.id, me, null);

  return json_build_object('ok', true, 'coupon_id', c.id, 'status', c.status, 'balance', nb);
end; $$;

-- 받은 쿠폰 되돌리기 (아직 애플에 쓰기 전, ready일 때만)
create or replace function public.return_free_month(p_household_id uuid, p_coupon_id uuid)
returns json language plpgsql security definer set search_path = public as $$
declare me uuid := public.nk_require_member(p_household_id);
begin
  if not exists (select 1 from public.free_month_coupons where id = p_coupon_id and household_id = p_household_id) then
    return json_build_object('ok', false, 'reason', 'NO_COUPON');
  end if;
  return public.nk_coupon_return(p_coupon_id, 'user_return', me, false);
end; $$;

-- 적립·사용 내역 (최근 것부터). p_before_id를 주면 그 앞 것들을 더 보여 줘요.
create or replace function public.get_point_history(p_household_id uuid, p_limit int default 30, p_before_id bigint default null)
returns json language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.nk_require_member(p_household_id);
begin
  return coalesce((
    select json_agg(json_build_object(
             'id', l.id, 'kind', l.kind, 'delta', l.delta, 'balance_after', l.balance_after,
             'day', l.day, 'mine', l.user_id = me,
             'at', l.created_at, 'kst_date', (l.created_at at time zone 'Asia/Seoul')::date,
             'memo', case when l.kind in ('coupon_return', 'expire') then l.memo else null end)
           order by l.id desc)
      from (select * from public.point_ledger
             where household_id = p_household_id and (p_before_id is null or id < p_before_id)
             order by id desc limit least(greatest(coalesce(p_limit, 30), 1), 100)) l
  ), '[]'::json);
end; $$;

revoke all on function public.get_points(uuid) from public, anon;
revoke all on function public.record_mission_step(uuid, text, date) from public, anon;
revoke all on function public.claim_free_month(uuid, uuid) from public, anon;
revoke all on function public.return_free_month(uuid, uuid) from public, anon;
revoke all on function public.get_point_history(uuid, int, bigint) from public, anon;
grant execute on function public.get_points(uuid) to authenticated;
grant execute on function public.record_mission_step(uuid, text, date) to authenticated;
grant execute on function public.claim_free_month(uuid, uuid) to authenticated;
grant execute on function public.return_free_month(uuid, uuid) to authenticated;
grant execute on function public.get_point_history(uuid, int, bigint) to authenticated;

-- ─────────────────────────────────────────────
-- 4) 애플 결제 자리 (애플 개발자 계정이 생기면 서버 함수(Edge Function)에서만 불러요)
--    앱에서는 부를 수 없어요(service_role 전용).
-- ─────────────────────────────────────────────

-- 쿠폰을 애플 무료 혜택으로 걸었어요 (ready → sent)
create or replace function public.store_coupon_sent(p_coupon_id uuid, p_store text, p_offer_ref text)
returns json language plpgsql security definer set search_path = public as $$
declare c public.free_month_coupons;
begin
  update public.free_month_coupons
     set status = 'sent', sent_at = now(), store = p_store, store_offer_ref = p_offer_ref
   where id = p_coupon_id and status = 'ready'
  returning * into c;
  if c.id is null then
    select * into c from public.free_month_coupons where id = p_coupon_id;
    if c.id is null then return json_build_object('ok', false, 'reason', 'NO_COUPON'); end if;
    if c.status = 'sent' then return json_build_object('ok', true, 'already', true, 'status', c.status); end if;
    return json_build_object('ok', false, 'reason', 'BAD_STATUS', 'status', c.status);
  end if;
  return json_build_object('ok', true, 'status', c.status);
end; $$;

-- 0원 결제가 확인됐어요 (ready/sent → used). 같은 결제 번호로 다시 와도 한 번만 처리해요.
create or replace function public.store_coupon_used(p_coupon_id uuid, p_transaction_id text)
returns json language plpgsql security definer set search_path = public as $$
declare c public.free_month_coupons;
begin
  if p_transaction_id is null or p_transaction_id = '' then raise exception 'TRANSACTION_ID_REQUIRED'; end if;
  select * into c from public.free_month_coupons where id = p_coupon_id for update;
  if c.id is null then return json_build_object('ok', false, 'reason', 'NO_COUPON'); end if;
  if c.status = 'used' then
    return json_build_object('ok', c.store_transaction_id = p_transaction_id, 'already', true, 'status', c.status);
  end if;
  if c.status = 'returned' then return json_build_object('ok', false, 'reason', 'ALREADY_RETURNED'); end if;
  update public.free_month_coupons
     set status = 'used', used_at = now(), store_transaction_id = p_transaction_id
   where id = c.id;
  return json_build_object('ok', true, 'status', 'used');
end; $$;

-- 애플에서 무료 적용이 안 됐어요 (결제 실패, 구독 해지로 다음 결제가 없음, 혜택 거절 등) → 5,900P 되돌리기
create or replace function public.store_coupon_failed(p_coupon_id uuid, p_reason text)
returns json language plpgsql security definer set search_path = public as $$
begin
  return public.nk_coupon_return(p_coupon_id, coalesce(nullif(p_reason, ''), 'store_failed'), null, true);
end; $$;

-- 운영자가 포인트를 손으로 고칠 때 (예: 오류 보상). 원장에 이유가 남아요.
create or replace function public.admin_adjust_points(p_household_id uuid, p_delta int, p_memo text)
returns json language plpgsql security definer set search_path = public as $$
declare nb int;
begin
  if p_memo is null or trim(p_memo) = '' then raise exception 'MEMO_REQUIRED'; end if;
  perform public.nk_lock_wallet(p_household_id);
  nb := public.nk_points_move(p_household_id, p_delta, 'adjust', null, null, null, p_memo);
  return json_build_object('ok', true, 'balance', nb);
end; $$;

-- 점검: 지갑 잔액과 원장 합계가 다른 냉장고를 찾아요 (정상이면 0줄)
-- 점검: 지갑 잔액 = 원장 합계 = 묶음 남은 양 합계 가 아닌 냉장고를 찾아요 (정상이면 0줄)
drop function if exists public.admin_points_audit();
create or replace function public.admin_points_audit()
returns table(household_id uuid, wallet_balance int, ledger_sum bigint, lots_sum bigint)
language sql stable security definer set search_path = public as $$
  select w.household_id, w.balance,
         (select coalesce(sum(delta), 0) from public.point_ledger l where l.household_id = w.household_id),
         (select coalesce(sum(remaining), 0) from public.point_lots x where x.household_id = w.household_id)
    from public.point_wallets w
   where w.balance <> (select coalesce(sum(delta), 0) from public.point_ledger l where l.household_id = w.household_id)
      or w.balance <> (select coalesce(sum(remaining), 0) from public.point_lots x where x.household_id = w.household_id);
$$;

revoke all on function public.store_coupon_sent(uuid, text, text) from public, anon, authenticated;
revoke all on function public.store_coupon_used(uuid, text) from public, anon, authenticated;
revoke all on function public.store_coupon_failed(uuid, text) from public, anon, authenticated;
revoke all on function public.admin_adjust_points(uuid, int, text) from public, anon, authenticated;
revoke all on function public.admin_points_audit() from public, anon, authenticated;
grant execute on function public.store_coupon_sent(uuid, text, text) to service_role;
grant execute on function public.store_coupon_used(uuid, text) to service_role;
grant execute on function public.store_coupon_failed(uuid, text) to service_role;
grant execute on function public.admin_adjust_points(uuid, int, text) to service_role;
grant execute on function public.admin_points_audit() to service_role;
