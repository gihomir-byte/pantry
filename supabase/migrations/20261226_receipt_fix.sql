-- 냉큼: 잘못 읽은 영수증 이름을 알려 주면 하루 한 번 50P (2026-12-26 사용자 결정)
-- · 앱에서 [알려주기]를 누르면 "처음 읽은 이름 → 고친 이름"과 영수증 속 상품 이름, 냉장고, 읽기 번호, 날짜를 저장해요. 사진·가격·가게 이름은 저장하지 않아요.
-- · 사진 읽기 기록(ai_requests)에 있던 이름인지 서버가 확인해요. 마음먹고 기록을 꾸미는 것까지는 못 막지만,
--   사진 읽기 횟수가 1번씩 빠지고 하루 50P가 끝이라 크게 새지 않아요.
-- · 포인트는 냉장고마다 하루 한 번(한국 시간). 하루에 여러 번 알려 주면 이름은 저장하고 포인트는 처음 한 번만 줘요.
--
-- 먼저 실행해야 하는 것: 20261226_bonus_points.sql (보너스포인트_설치, nk_give_bonus)
-- Supabase 대시보드 > SQL Editor 에 이 파일 전체를 붙여 넣고 Run 해요. 여러 번 실행해도 괜찮아요.

create or replace function public.nk_receipt_fix_points() returns int language sql immutable as $$ select 50 $$;

create table if not exists public.receipt_name_fixes (
  id bigint generated always as identity primary key,
  household_id uuid not null references public.households(id) on delete cascade,  -- 냉장고를 지우면 같이 지워져요
  request_id uuid not null,      -- 어느 사진 읽기인지 (ai_requests 번호. 그 기록은 40일 뒤 지워져서 묶어 두지 않아요)
  read_name text not null,       -- 처음 읽은 이름
  printed_name text,             -- 영수증에 적힌 상품 이름 (서버에 있는 읽기 결과에서 가져와요)
  fixed_name text not null,      -- 사용자가 고친 이름
  day date not null,             -- 알려 준 날 (한국 시간)
  rewarded boolean not null default false,  -- 이 줄로 50P를 받았는지
  created_at timestamptz not null default now(),
  unique (request_id, read_name)
);
create unique index if not exists receipt_name_fixes_one_reward
  on public.receipt_name_fixes(household_id, day) where rewarded;
create index if not exists receipt_name_fixes_day_idx on public.receipt_name_fixes(day desc);
alter table public.receipt_name_fixes enable row level security;
-- 정책(policy)이 없어서 앱에서 바로 읽거나 쓸 수 없어요. 아래 함수로만 써요.
revoke all on public.receipt_name_fixes from anon, authenticated;

-- 오늘 이미 받았는지 (앱이 안내 문구를 고를 때 써요)
create or replace function public.receipt_fix_status(p_household_id uuid)
returns json language plpgsql stable security definer set search_path = public as $$
begin
  perform public.nk_require_member(p_household_id);
  return json_build_object(
    'points', public.nk_receipt_fix_points(),
    'today_earned', exists (select 1 from public.receipt_name_fixes
                             where household_id = p_household_id and day = public.nk_kst_today() and rewarded));
end; $$;

-- 고친 이름 알려주기. p_fixes: [{"req": 읽기 번호, "read": 처음 읽은 이름, "fixed": 고친 이름}, ...]
create or replace function public.report_receipt_fix(p_household_id uuid, p_fixes jsonb)
returns json language plpgsql security definer set search_path = public as $$
declare
  me uuid := public.nk_require_member(p_household_id);
  today date := public.nk_kst_today();
  f record;
  item jsonb;
  r public.ai_requests%rowtype;
  new_id bigint;
  first_id bigint;
  n int := 0;
  got int := 0;
  already boolean;
begin
  if p_fixes is null or jsonb_typeof(p_fixes) <> 'array' or jsonb_array_length(p_fixes) > 50 then
    raise exception 'BAD_REQUEST';
  end if;
  -- 가족이 동시에 눌러도 한 줄로 처리해요
  perform public.nk_lock_wallet(p_household_id);

  for f in select left(btrim(x.v->>'req'), 36) as req,
                  left(btrim(x.v->>'read'), 100) as read_name,
                  left(btrim(x.v->>'fixed'), 40) as fixed_name
             from jsonb_array_elements(p_fixes) as x(v) loop
    continue when coalesce(f.read_name, '') = '' or coalesce(f.fixed_name, '') = ''
               or regexp_replace(f.read_name, '\s', '', 'g') = regexp_replace(f.fixed_name, '\s', '', 'g')
               or f.req is null
               or f.req !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$';
    -- 이 냉장고에서 이틀 안에 끝난 사진 읽기인지
    select * into r from public.ai_requests
     where id = f.req::uuid and household_id = p_household_id and kind = 'receipt'
       and status = 'done' and created_at > now() - interval '2 days';
    continue when not found;
    -- 그 읽기 결과에 정말 그 이름이 있었는지. (결과를 적어 두지 않던 옛 함수면 확인을 건너뛰어요)
    item := null;
    if r.result is not null then
      select e.v into item from jsonb_array_elements(
          case when jsonb_typeof(r.result->'items') = 'array' then r.result->'items' else '[]'::jsonb end) as e(v)
       where btrim(e.v->>'name') = f.read_name limit 1;
      continue when item is null;
    end if;
    new_id := null;
    insert into public.receipt_name_fixes(household_id, request_id, read_name, printed_name, fixed_name, day)
    values (p_household_id, r.id, f.read_name, nullif(left(btrim(item->>'original'), 150), ''), f.fixed_name, today)
    on conflict (request_id, read_name) do nothing
    returning id into new_id;
    if new_id is not null then n := n + 1; first_id := coalesce(first_id, new_id); end if;
  end loop;

  already := exists (select 1 from public.receipt_name_fixes
                      where household_id = p_household_id and day = today and rewarded);
  if n > 0 and not already then
    update public.receipt_name_fixes set rewarded = true where id = first_id;
    got := coalesce(public.nk_give_bonus(p_household_id, 'receipt_fix', to_char(today, 'YYYY-MM-DD'), public.nk_receipt_fix_points(), me), 0);
  end if;
  return json_build_object('ok', true, 'saved', n, 'earned', got, 'today_earned', already or got > 0);
end; $$;

revoke all on function public.receipt_fix_status(uuid) from public, anon;
revoke all on function public.report_receipt_fix(uuid, jsonb) from public, anon;
grant execute on function public.receipt_fix_status(uuid) to authenticated;
grant execute on function public.report_receipt_fix(uuid, jsonb) to authenticated;

-- 앱 서버가 새 함수를 바로 알게 해요
notify pgrst, 'reload schema';
