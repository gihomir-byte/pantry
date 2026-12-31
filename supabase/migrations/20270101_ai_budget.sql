-- 냉큼: AI 충전금이 떨어지기 전에 운영자에게 알리기 (사용자 결정 2026-12-31)
-- Supabase 대시보드 > SQL Editor 에 이 파일 전체를 붙여 넣고 Run 하면 돼요. 여러 번 실행해도 괜찮아요.
-- 이 파일을 먼저 실행하고, 그다음 receipt-ocr, recipe-from-link, push-send 함수를 다시 올려요.
--
-- 하는 일
--   - 앱이 영수증과 레시피를 읽을 때마다 AI가 알려 준 글자 수(토큰)로 쓴 돈을 어림해요.
--   - 충전한 돈의 80%를 쓰면 한 번, AI가 돈 때문에 멈추면 한 번 운영자에게 알려요 (휴대폰 알림 + 메일).
--   - 어림이라 구글 화면의 돈과 조금 달라요. 앱 밖에서 쓴 돈과, 중간에 끊긴 요청에 든 돈은 못 세요.
--   - 누가 어느 냉장고에서 썼는지는 적지 않아요. 날짜별 합계만 적어요.
--
-- 실행한 뒤에 쓰는 것 (SQL Editor에서 한 줄씩)
--   알림 받을 사람 정하기 : select public.nk_operator_add('냉큼에 로그인하는 이메일');
--   충전했을 때          : select public.ai_balance_set(8000, '원');      -- 구글 화면에 보이는 "남은 돈"을 그대로
--   자동 충전을 켠 뒤     : select public.ai_month_limit_set(100000, '원'); -- 한 달 최대 금액
--   얼마나 썼는지 보기    : select * from public.ai_budget;  select * from public.ai_spend_days order by day desc;

-- 1) 표. 앱에서는 읽거나 쓸 수 없고 서버 함수로만 바뀌어요.
-- AI 값(달러, 글자 100만 토큰마다). 구글이 값을 바꾸면 from_day를 그날로 해서 한 줄 더 넣어요.
create table if not exists public.ai_prices (
  model text not null,
  from_day date not null,
  usd_in numeric not null,
  usd_out numeric not null,
  primary key (model, from_day)
);
insert into public.ai_prices(model, from_day, usd_in, usd_out) values
  ('gemini-3.8-flash',      '2026-01-01', 0.75, 3.75),
  ('gemini-3.8-flash',      '2027-01-01', 1.50, 7.50),
  ('gemini-3.5-flash-lite', '2026-01-01', 0.30, 2.50),
  ('gemini-2.5-flash',      '2026-01-01', 0.30, 2.50)
on conflict (model, from_day) do nothing;

create table if not exists public.ai_budget (
  id boolean primary key default true check (id),   -- 늘 한 줄
  mode text not null default 'balance' check (mode in ('balance', 'month')),
  amount_usd numeric not null check (amount_usd > 0),
  spent_usd numeric not null default 0,
  month text not null,                  -- mode가 month일 때 달이 바뀌면 0부터 다시 세요
  warned_at timestamptz,                -- 80% 알림을 보낸 때
  stopped_at timestamptz,               -- AI가 돈 때문에 멈춘 때. 다시 되면 비워요
  set_at timestamptz not null default now(),   -- 충전한 돈을 마지막으로 적은 때
  updated_at timestamptz not null default now()
);
-- 처음 값: 2026-12-31에 충전한 8,000원 (1달러 1,500원으로 쳐요)
insert into public.ai_budget(amount_usd, month) values (8000 / 1500.0, to_char(public.nk_kst_today(), 'YYYY-MM')) on conflict (id) do nothing;

create table if not exists public.ai_spend_days (
  day date not null,
  kind text not null,
  model text not null,
  calls int not null default 0,
  tokens_in bigint not null default 0,
  tokens_out bigint not null default 0,
  usd numeric not null default 0,
  primary key (day, kind, model)
);

-- 운영자(알림 받을 사람)와 운영자에게 보낼 알림
create table if not exists public.nk_operators (
  user_id uuid primary key references auth.users(id) on delete cascade
);
create table if not exists public.operator_alerts (
  id bigint generated always as identity primary key,
  kind text not null,
  title text not null,
  body text not null,
  created_at timestamptz not null default now(),
  pushed_at timestamptz                 -- 휴대폰 알림을 보낸 때
);

alter table public.ai_prices enable row level security;
alter table public.ai_budget enable row level security;
alter table public.ai_spend_days enable row level security;
alter table public.nk_operators enable row level security;
alter table public.operator_alerts enable row level security;
revoke all on public.ai_prices, public.ai_budget, public.ai_spend_days, public.nk_operators, public.operator_alerts from anon, authenticated;
grant select, update on public.operator_alerts to service_role;

-- 2) 운영자에게 알리기: 메일은 바로 보내고, 휴대폰 알림은 적어 두면 push-send가 보내요.
create or replace function public.nk_alert_operator(p_kind text, p_title text, p_body text)
returns void language plpgsql security definer set search_path = public as $$
begin
  insert into public.operator_alerts(kind, title, body) values (p_kind, p_title, p_body);
  begin
    perform public.nk_mail_operator(p_title, p_body || E'\n\n구글 결제 화면: https://aistudio.google.com/billing');
  exception when others then
    raise warning 'operator mail failed: %', sqlerrm;   -- 메일이 안 돼도 휴대폰 알림은 보내요
  end;
end; $$;

-- 휴대폰 알림을 받을 운영자의 브라우저 (한 사람이 여러 대면 모두)
create or replace function public.operator_push_targets()
returns table(endpoint text, p256dh text, auth text)
language sql stable security definer set search_path = public as $$
  select s.endpoint, s.p256dh, s.auth from public.push_subscriptions s join public.nk_operators o on o.user_id = s.user_id $$;

-- 3) AI를 한 번 부를 때마다 (receipt-ocr, recipe-from-link 함수만 불러요)
--    돌려주는 값: 방금 새 알림이 생겼으면 true → 함수가 push-send를 바로 불러요
create or replace function public.ai_spend_add(p_kind text, p_model text, p_in bigint, p_out bigint)
returns boolean language plpgsql security definer set search_path = public as $$
declare
  today date := public.nk_kst_today();
  b public.ai_budget%rowtype;
  i bigint := greatest(coalesce(p_in, 0), 0);
  o bigint := greatest(coalesce(p_out, 0), 0);
  pi numeric;
  po numeric;
  cost numeric;
  left_usd text;
begin
  select usd_in, usd_out into pi, po from public.ai_prices
   where model = p_model and from_day <= today order by from_day desc limit 1;
  if not found then   -- 값을 모르는 AI는 가장 비싼 값으로 쳐요 (늦게 알리는 것보다 일찍 알리는 게 나아요)
    select max(usd_in), max(usd_out) into pi, po from public.ai_prices;
  end if;
  cost := (i * pi + o * po) / 1000000;

  insert into public.ai_spend_days as d (day, kind, model, calls, tokens_in, tokens_out, usd)
  values (today, p_kind, p_model, 1, i, o, cost)
  on conflict (day, kind, model) do update
     set calls = d.calls + 1, tokens_in = d.tokens_in + i, tokens_out = d.tokens_out + o, usd = d.usd + cost;

  select * into b from public.ai_budget for update;   -- 동시에 여럿이 써도 알림은 한 번만
  if not found then return false; end if;
  if b.mode = 'month' and b.month <> to_char(today, 'YYYY-MM') then
    b.month := to_char(today, 'YYYY-MM'); b.spent_usd := 0; b.warned_at := null;
  end if;
  b.spent_usd := b.spent_usd + cost;
  update public.ai_budget set month = b.month, spent_usd = b.spent_usd, updated_at = now(), stopped_at = null,
         warned_at = case when b.spent_usd >= b.amount_usd * 0.8 then coalesce(b.warned_at, now()) end
   where id;   -- 서버 API는 where 없는 update를 막아요

  if b.warned_at is null and b.spent_usd >= b.amount_usd * 0.8 then
    left_usd := to_char(greatest(b.amount_usd - b.spent_usd, 0), 'FM999990.0');
    if b.mode = 'month' then
      perform public.nk_alert_operator('ai_80', '이번 달 AI 한도를 80%쯤 썼어요', '약 ' || left_usd || '달러 남았어요. 구글 결제 화면에서 한도를 올릴지 봐 주세요.');
    else
      perform public.nk_alert_operator('ai_80', 'AI 충전금을 80%쯤 썼어요', '약 ' || left_usd || '달러 남았어요. 구글 결제 화면에서 충전해 주세요.');
    end if;
    return true;
  end if;
  return false;
end; $$;

-- 4) AI가 돈 때문에 멈췄을 때 (충전금 0, 또는 한 달 최대 금액에 닿음). 6시간에 한 번만 알려요 (그사이 충전했으면 다시 알려요).
create or replace function public.ai_spend_stopped()
returns boolean language plpgsql security definer set search_path = public as $$
begin
  perform 1 from public.ai_budget for update;
  update public.ai_budget set stopped_at = coalesce(stopped_at, now()), updated_at = now() where id;
  if exists (select 1 from public.operator_alerts where kind = 'ai_stopped' and created_at > now() - interval '6 hours'
                and created_at >= coalesce((select set_at from public.ai_budget), '-infinity')) then
    return false;
  end if;
  perform public.nk_alert_operator('ai_stopped', '지금 AI가 멈췄어요', '충전금이 떨어졌거나 한 달 한도에 닿았어요. 구글 결제 화면을 봐 주세요.');
  return true;
end; $$;

-- 5) 운영자가 SQL Editor에서 쓰는 함수
-- 원은 1달러 1,500원으로 바꿔요 (조금 비싸게 쳐서 알림이 늦지 않게)
create or replace function public.ai_budget_set(p_mode text, p_amount numeric, p_unit text)
returns text language plpgsql security definer set search_path = public as $$
declare usd numeric := case p_unit when '달러' then p_amount when '원' then p_amount / 1500 end;
begin
  if usd is null or usd <= 0 then raise exception '금액과 단위(달러 또는 원)를 다시 봐 주세요'; end if;
  insert into public.ai_budget(mode, amount_usd, month) values (p_mode, usd, to_char(public.nk_kst_today(), 'YYYY-MM'))
  on conflict (id) do update set mode = excluded.mode, amount_usd = excluded.amount_usd, month = excluded.month,
     spent_usd = case when p_mode = 'month'
                      then coalesce((select sum(d.usd) from public.ai_spend_days d where to_char(d.day, 'YYYY-MM') = excluded.month), 0)
                      else 0 end,
     warned_at = null, stopped_at = null, set_at = now(), updated_at = now();
  return '저장했어요. 약 ' || to_char(usd * 0.8, 'FM999990.0') || '달러를 쓰면 알려 드려요.';
end; $$;
create or replace function public.ai_balance_set(p_amount numeric, p_unit text default '달러')
returns text language sql security definer set search_path = public as $$ select public.ai_budget_set('balance', p_amount, p_unit) $$;
create or replace function public.ai_month_limit_set(p_amount numeric, p_unit text default '원')
returns text language sql security definer set search_path = public as $$ select public.ai_budget_set('month', p_amount, p_unit) $$;

-- 알림 받을 사람 정하기. 확인용 알림도 하나 적어 둬요 (메일은 바로, 휴대폰은 저녁 6시나 밤 9시에 와요).
create or replace function public.nk_operator_add(p_email text)
returns text language plpgsql security definer set search_path = public as $$
declare
  u uuid;
  n int;
begin
  select id into u from auth.users where lower(email) = lower(btrim(p_email)) order by created_at limit 1;
  if u is null then return '이 이메일로 가입한 사람이 없어요. 냉큼에 로그인하는 이메일인지 봐 주세요.'; end if;
  insert into public.nk_operators(user_id) values (u) on conflict do nothing;
  select count(*) into n from public.push_subscriptions where user_id = u;
  if n = 0 then return '정했어요. 그런데 알림을 켠 휴대폰이 없어요. 휴대폰 냉큼에서 알림을 켠 뒤 다시 실행해 주세요.'; end if;
  perform public.nk_alert_operator('test', 'AI 충전금 알림이 켜졌어요', '충전금을 80%쯤 쓰면 이렇게 알려 드려요.');
  return '정했어요. 휴대폰 ' || n || '대로 알려 드려요.';
end; $$;

revoke all on function public.nk_alert_operator(text, text, text) from public, anon, authenticated;
revoke all on function public.operator_push_targets() from public, anon, authenticated;
revoke all on function public.ai_spend_add(text, text, bigint, bigint) from public, anon, authenticated;
revoke all on function public.ai_spend_stopped() from public, anon, authenticated;
revoke all on function public.ai_budget_set(text, numeric, text) from public, anon, authenticated;
revoke all on function public.ai_balance_set(numeric, text) from public, anon, authenticated;
revoke all on function public.ai_month_limit_set(numeric, text) from public, anon, authenticated;
revoke all on function public.nk_operator_add(text) from public, anon, authenticated;
grant execute on function public.operator_push_targets() to service_role;
grant execute on function public.ai_spend_add(text, text, bigint, bigint) to service_role;
grant execute on function public.ai_spend_stopped() to service_role;

notify pgrst, 'reload schema';
-- 확인: 맨 아래에 ok 한 줄이 보이면 설치 완료예요.
select 'ok' as "AI 충전금 알림";
