-- 냉큼: 냉장고 구독(월 4,900원)과 포인트 한 달 무료 쿠폰을 스토어 결제에 잇기 (2026-12-17)
--
-- 무엇을 하나요?
-- · 구독은 사람이 아니라 냉장고에 붙어요. 냉장고를 같이 쓰는 가족 모두 혜택을 받아요.
--   결제는 RevenueCat이 애플(나중에 구글)과 주고받고, 바뀔 때마다 서버 함수(store-webhook)가 이 표를 고쳐요.
-- · 구독 중인 냉장고는 사진으로 넣기·레시피 담기 무료 횟수 대신 넉넉하게 써요 (nk_household_unlimited).
-- · 구독이 끝나거나 결제가 실패하면 expires_at 이 지나서 바로 유료 기능이 멈춰요. (애플 "결제 유예 기간"은 꺼 둬요)
-- · 포인트 쿠폰(4,900P = 한 달 무료)을 애플 혜택에 거는 자리도 만들어요.
--
-- Supabase 대시보드 > SQL Editor 에 이 파일 전체를 붙여 넣고 Run 해요. 여러 번 실행해도 괜찮아요.
-- 기존 재료·포인트·쿠폰은 그대로예요.

-- ─────────────────────────────────────────────
-- 1) 냉장고 구독 표
-- ─────────────────────────────────────────────
create table if not exists public.household_subscriptions (
  household_id uuid primary key references public.households(id) on delete cascade,
  product_id text,
  store text,                 -- APP_STORE, PLAY_STORE ...
  environment text,           -- PRODUCTION, SANDBOX (애플 심사는 SANDBOX 결제라 둘 다 인정)
  period_type text,           -- NORMAL, PROMOTIONAL ...
  expires_at timestamptz,     -- 이 시각이 지나면 구독 아님
  will_renew boolean not null default false,
  billing_issue boolean not null default false,
  buyer_user_id uuid,         -- 결제한 가족(앱이 RevenueCat에 nk_user_id 로 적어 둔 값)
  updated_at timestamptz not null default now()
);
alter table public.household_subscriptions enable row level security;
revoke all on public.household_subscriptions from anon, authenticated;
grant select, insert, update, delete on public.household_subscriptions to service_role;

-- 같은 알림을 두 번 처리하지 않게 받은 알림 번호를 적어 둬요 (40일 지나면 지움)
create table if not exists public.store_events (
  id text primary key,
  household_id uuid,
  type text,
  received_at timestamptz not null default now()
);
alter table public.store_events enable row level security;
revoke all on public.store_events from anon, authenticated;
grant select, insert, delete on public.store_events to service_role;

-- 아직 구독 안 한 사람에게 줄 애플 "1회용 오퍼 코드" 묶음.
-- App Store Connect에서 만든 코드 CSV를 Table Editor로 code 칸에 넣어요. 쿠폰 하나에 코드 하나씩 나가요.
create table if not exists public.store_offer_codes (
  code text primary key,
  store text not null default 'APP_STORE',
  coupon_id uuid unique references public.free_month_coupons(id) on delete set null,
  given_at timestamptz,
  created_at timestamptz not null default now()
);
alter table public.store_offer_codes enable row level security;
revoke all on public.store_offer_codes from anon, authenticated;
grant select, insert, update, delete on public.store_offer_codes to service_role;

-- ─────────────────────────────────────────────
-- 2) 지금 구독 중인지
-- ─────────────────────────────────────────────
create or replace function public.nk_household_subscribed(p_household_id uuid)
returns boolean
language sql stable security definer
set search_path to 'public'
as $$
  select exists (select 1 from public.household_subscriptions s
                  where s.household_id = p_household_id and s.expires_at > now());
$$;
revoke all on function public.nk_household_subscribed(uuid) from public, anon, authenticated;

-- 무료 횟수 함수들(get_ai_credits, ai_credit_start, ai_credit_finish, use_ai_credit)이 모두 이 함수를 봐요.
-- 운영자 표(ai_unlimited, ai_unlimited_households)는 그대로 두고, 구독 중인 냉장고만 더해요.
create or replace function public.nk_household_unlimited(p_household_id uuid)
returns boolean
language sql stable security definer
set search_path to 'public', 'auth'
as $$
  select exists (select 1 from public.ai_unlimited_households h where h.household_id = p_household_id)
      or exists (
    select 1 from public.household_members m
      join auth.users u on u.id = m.user_id
      join public.ai_unlimited a on lower(a.email) = lower(u.email)
     where m.household_id = p_household_id)
      or public.nk_household_subscribed(p_household_id);
$$;
revoke all on function public.nk_household_unlimited(uuid) from public, anon, authenticated;

-- ─────────────────────────────────────────────
-- 3) 앱이 부르는 함수: 이 냉장고 구독 상태 보기 (가족만)
-- ─────────────────────────────────────────────
create or replace function public.get_subscription(p_household_id uuid)
returns json
language plpgsql stable security definer
set search_path to 'public'
as $$
declare
  me uuid := public.nk_require_member(p_household_id);
  s public.household_subscriptions;
begin
  select * into s from public.household_subscriptions where household_id = p_household_id;
  return json_build_object(
    'active', s.household_id is not null and s.expires_at > now(),
    'expires_at', s.expires_at,
    'will_renew', coalesce(s.will_renew, false),
    'billing_issue', coalesce(s.billing_issue, false),
    'store', s.store,
    'product_id', s.product_id,
    'mine', s.buyer_user_id is not null and s.buyer_user_id = me,
    'had', s.household_id is not null);
end; $$;
revoke all on function public.get_subscription(uuid) from public, anon;
grant execute on function public.get_subscription(uuid) to authenticated;

-- ─────────────────────────────────────────────
-- 4) 포인트 쿠폰을 애플 혜택에 걸기 (앱이 부름, 가족만)
-- ─────────────────────────────────────────────
-- 구독 중(또는 예전에 구독했던 냉장고): 앱이 애플 "프로모션 오퍼"를 걸기 **전에** 부름 → 쿠폰 ready → sent
-- (먼저 잡아 두어야 결제 뒤 앱이 꺼져도 쿠폰을 두 번 쓰지 못해요. 결제 창을 닫으면 unsend_promo_coupon 으로 되돌려요)
create or replace function public.mark_coupon_promo_sent(p_household_id uuid, p_coupon_id uuid, p_store text)
returns json
language plpgsql security definer
set search_path to 'public'
as $$
declare me uuid := public.nk_require_member(p_household_id);
begin
  if not exists (select 1 from public.free_month_coupons
                  where id = p_coupon_id and household_id = p_household_id) then
    return json_build_object('ok', false, 'reason', 'NO_COUPON');
  end if;
  return public.store_coupon_sent(p_coupon_id, coalesce(nullif(p_store, ''), 'APP_STORE'), 'promo:free_month');
end; $$;
revoke all on function public.mark_coupon_promo_sent(uuid, uuid, text) from public, anon;
grant execute on function public.mark_coupon_promo_sent(uuid, uuid, text) to authenticated;

-- 애플 결제 창을 닫았을 때: 걸어 둔 프로모션 쿠폰을 다시 ready 로 (아직 결제 기록이 없을 때만)
create or replace function public.unsend_promo_coupon(p_household_id uuid, p_coupon_id uuid)
returns json
language plpgsql security definer
set search_path to 'public'
as $$
declare me uuid := public.nk_require_member(p_household_id); n int;
begin
  update public.free_month_coupons
     set status = 'ready', sent_at = null, store = null, store_offer_ref = null
   where id = p_coupon_id and household_id = p_household_id and status = 'sent'
     and coalesce(store_offer_ref, '') like 'promo:%' and store_transaction_id is null;
  get diagnostics n = row_count;
  return json_build_object('ok', n > 0);
end; $$;
revoke all on function public.unsend_promo_coupon(uuid, uuid) from public, anon;
grant execute on function public.unsend_promo_coupon(uuid, uuid) to authenticated;

-- 코드를 받았지만 60일이 지나도록 쓰지 못한 쿠폰은 받을 때 뺀 포인트만큼 돌려받아요.
-- (애플 오퍼 코드 묶음은 만든 날부터 60일 안에 끝나게 만들어요. 그래서 60일 뒤엔 그 코드로 무료를 받을 수 없어요)
create or replace function public.return_code_coupon(p_household_id uuid, p_coupon_id uuid)
returns json
language plpgsql security definer
set search_path to 'public'
as $$
declare me uuid := public.nk_require_member(p_household_id); c public.free_month_coupons;
begin
  select * into c from public.free_month_coupons where id = p_coupon_id and household_id = p_household_id;
  if c.id is null then return json_build_object('ok', false, 'reason', 'NO_COUPON'); end if;
  if c.status <> 'sent' or coalesce(c.store_offer_ref, '') not like 'code:%' then
    return json_build_object('ok', false, 'reason', 'BAD_STATUS', 'status', c.status);
  end if;
  if c.sent_at > now() - interval '60 days' then
    return json_build_object('ok', false, 'reason', 'TOO_EARLY',
                             'after', to_char((c.sent_at + interval '60 days') at time zone 'Asia/Seoul', 'YYYY-MM-DD'));
  end if;
  return public.nk_coupon_return(c.id, 'code_unused', me, true);
end; $$;
revoke all on function public.return_code_coupon(uuid, uuid) from public, anon;
grant execute on function public.return_code_coupon(uuid, uuid) to authenticated;

-- 쿠폰을 어디에 걸었는지(코드/프로모션) 앱이 알 수 있게
create or replace function public.get_coupon_store(p_household_id uuid)
returns json
language plpgsql stable security definer
set search_path to 'public'
as $$
declare me uuid := public.nk_require_member(p_household_id); c public.free_month_coupons;
begin
  select * into c from public.free_month_coupons
   where household_id = p_household_id and status in ('ready', 'sent')
   order by claimed_at desc limit 1;
  if c.id is null then return null; end if;
  return json_build_object('id', c.id, 'status', c.status, 'sent_at', c.sent_at,
    'kind', case when coalesce(c.store_offer_ref, '') like 'code:%' then 'code'
                 when coalesce(c.store_offer_ref, '') like 'promo:%' then 'promo' else null end);
end; $$;
revoke all on function public.get_coupon_store(uuid) from public, anon;
grant execute on function public.get_coupon_store(uuid) to authenticated;

-- 구독 전: 1회용 오퍼 코드를 하나 꺼내 줌 → 쿠폰 ready → sent. 같은 쿠폰이면 같은 코드를 다시 줘요.
create or replace function public.take_offer_code(p_household_id uuid, p_coupon_id uuid)
returns json
language plpgsql security definer
set search_path to 'public'
as $$
declare
  me uuid := public.nk_require_member(p_household_id);
  c public.free_month_coupons;
  v text;
  r json;
begin
  select * into c from public.free_month_coupons
   where id = p_coupon_id and household_id = p_household_id for update;
  if c.id is null then return json_build_object('ok', false, 'reason', 'NO_COUPON'); end if;

  select code into v from public.store_offer_codes where coupon_id = c.id;
  if v is not null then return json_build_object('ok', true, 'code', v); end if;
  if c.status <> 'ready' then return json_build_object('ok', false, 'reason', 'BAD_STATUS', 'status', c.status); end if;

  update public.store_offer_codes set coupon_id = c.id, given_at = now()
   where code = (select code from public.store_offer_codes
                  where coupon_id is null and given_at is null
                  order by created_at, code limit 1 for update skip locked)
  returning code into v;
  if v is null then return json_build_object('ok', false, 'reason', 'NO_CODE_LEFT'); end if;

  r := public.store_coupon_sent(c.id, 'APP_STORE', 'code:' || v);
  return json_build_object('ok', true, 'code', v);
end; $$;
revoke all on function public.take_offer_code(uuid, uuid) from public, anon;
grant execute on function public.take_offer_code(uuid, uuid) to authenticated;

-- ─────────────────────────────────────────────
-- 5) 서버 함수(store-webhook, service_role)만 부르는 자리
-- ─────────────────────────────────────────────
-- 구독 상태를 통째로 덮어써요. 냉장고가 지워졌으면 아무것도 안 해요.
create or replace function public.store_set_subscription(
  p_household_id uuid, p_product_id text, p_store text, p_environment text, p_period_type text,
  p_expires_at timestamptz, p_will_renew boolean, p_billing_issue boolean, p_buyer_user_id uuid)
returns json
language plpgsql security definer
set search_path to 'public'
as $$
begin
  if not exists (select 1 from public.households where id = p_household_id) then
    return json_build_object('ok', false, 'reason', 'NO_HOUSEHOLD');
  end if;
  insert into public.household_subscriptions as s
    (household_id, product_id, store, environment, period_type, expires_at, will_renew, billing_issue, buyer_user_id, updated_at)
  values (p_household_id, p_product_id, p_store, p_environment, p_period_type, p_expires_at,
          coalesce(p_will_renew, false), coalesce(p_billing_issue, false), p_buyer_user_id, now())
  on conflict (household_id) do update set
    product_id = excluded.product_id, store = excluded.store, environment = excluded.environment,
    period_type = excluded.period_type, expires_at = excluded.expires_at,
    will_renew = excluded.will_renew, billing_issue = excluded.billing_issue,
    buyer_user_id = coalesce(excluded.buyer_user_id, s.buyer_user_id), updated_at = now();
  return json_build_object('ok', true);
end; $$;
revoke all on function public.store_set_subscription(uuid, text, text, text, text, timestamptz, boolean, boolean, uuid) from public, anon, authenticated;
grant execute on function public.store_set_subscription(uuid, text, text, text, text, timestamptz, boolean, boolean, uuid) to service_role;

-- 스토어 알림 한 건을 보고 걸어 둔 쿠폰을 "썼음" 또는 "실패(포인트 되돌림)"로 정리해요.
-- 같은 알림이 또 와도 한 번만 (알림 번호 적기와 정리를 한 번에 해서, 중간에 실패하면 둘 다 없던 일이 돼요)
--  · 오퍼 코드로 시작한 첫 결제: 애플은 어떤 1회용 코드였는지 알려 주지 않아요.
--    그래서 그 냉장고에 코드를 걸어 둔 쿠폰이 있고, 첫 결제가 오퍼(offer_code 있음 또는 무료 기간)로 시작했으면 used
--  · 프로모션 오퍼: 다음 갱신이 PROMOTIONAL 이면 used.
--    걸어 둔 지 2일이 지난 뒤 NORMAL 로 돈이 나가면 failed (애플은 갱신 하루 전쯤 미리 결제해서, 그 사이에 건 건 그다음 갱신에 적용돼요)
--  · 구독이 끝남(EXPIRATION) → 걸려 있던 프로모션 쿠폰 failed
drop function if exists public.store_event_seen(text, uuid, text);
drop function if exists public.store_settle_coupons(uuid, text, text, text, text);
create or replace function public.store_settle_coupons(
  p_event_id text, p_household_id uuid, p_type text, p_period_type text, p_offer_code text,
  p_transaction_id text, p_purchased_at timestamptz)
returns json
language plpgsql security definer
set search_path to 'public'
as $$
declare c public.free_month_coupons; n int := 0; ins text;
begin
  if p_event_id is null or p_event_id = '' then raise exception 'EVENT_ID_REQUIRED'; end if;
  delete from public.store_events where received_at < now() - interval '40 days';
  insert into public.store_events(id, household_id, type) values (p_event_id, p_household_id, p_type)
  on conflict (id) do nothing returning id into ins;
  if ins is null then return json_build_object('ok', true, 'already', true); end if;

  if p_type = 'INITIAL_PURCHASE'
     and (coalesce(p_offer_code, '') <> '' or p_period_type in ('PROMOTIONAL', 'INTRO', 'TRIAL')) then
    for c in select * from public.free_month_coupons
              where household_id = p_household_id and status = 'sent'
                and coalesce(store_offer_ref, '') like 'code:%'
    loop
      perform public.store_coupon_used(c.id, coalesce(nullif(p_transaction_id, ''), 'offer:' || p_event_id));
      n := n + 1;
    end loop;
  end if;

  for c in select * from public.free_month_coupons
            where household_id = p_household_id and status = 'sent'
              and coalesce(store_offer_ref, '') like 'promo:%'
  loop
    if p_type in ('RENEWAL', 'INITIAL_PURCHASE') and p_period_type = 'PROMOTIONAL' then
      perform public.store_coupon_used(c.id, coalesce(nullif(p_transaction_id, ''), 'promo:' || p_event_id));
      n := n + 1;
    elsif (p_type = 'RENEWAL' and coalesce(p_period_type, 'NORMAL') = 'NORMAL'
           and coalesce(p_purchased_at, now()) > c.sent_at + interval '2 days')
          or p_type = 'EXPIRATION' then
      perform public.store_coupon_failed(c.id, 'store_' || lower(p_type));
      n := n + 1;
    end if;
  end loop;
  return json_build_object('ok', true, 'settled', n);
end; $$;
revoke all on function public.store_settle_coupons(text, uuid, text, text, text, text, timestamptz) from public, anon, authenticated;
grant execute on function public.store_settle_coupons(text, uuid, text, text, text, text, timestamptz) to service_role;
