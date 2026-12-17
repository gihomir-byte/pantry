-- 진짜 서버(Supabase)에서 뽑은 구조예요. 직접 고치지 마세요.
-- 다시 뽑으려면 tests/db/서버구조_뽑기.sql 을 SQL Editor에서 실행하고
-- node tests/db/csv-to-sql.mjs 결과.csv > tests/db/schema.sql

-- 함수끼리 서로 부르는 순서와 상관없이 만들 수 있게
set check_function_bodies = off;

-- [0] pg_cron
create extension if not exists pg_cron with schema pg_catalog;

-- [0] pg_net
create extension if not exists pg_net with schema public;

-- [0] pg_stat_statements
create extension if not exists pg_stat_statements with schema extensions;

-- [0] pgcrypto
create extension if not exists pgcrypto with schema extensions;

-- [0] supabase_vault
create extension if not exists supabase_vault with schema vault;

-- [0] uuid-ossp
create extension if not exists "uuid-ossp" with schema extensions;

-- [3] ai_limits
create table public.ai_limits (
  kind text not null,
  monthly_limit integer not null
);

-- [3] ai_requests
create table public.ai_requests (
  id uuid not null,
  household_id uuid not null,
  user_id uuid not null,
  kind text not null,
  status text default 'working'::text not null,
  result jsonb,
  created_at timestamp with time zone default now() not null,
  updated_at timestamp with time zone default now() not null
);

-- [3] ai_unlimited
create table public.ai_unlimited (
  email text not null,
  memo text,
  created_at timestamp with time zone default now() not null
);

-- [3] ai_unlimited_households
create table public.ai_unlimited_households (
  household_id uuid not null,
  memo text,
  created_at timestamp with time zone default now() not null
);

-- [3] ai_usage
create table public.ai_usage (
  household_id uuid not null,
  kind text not null,
  month text not null,
  used integer default 0 not null,
  updated_at timestamp with time zone default now() not null
);

-- [3] free_month_coupons
create table public.free_month_coupons (
  id uuid default gen_random_uuid() not null,
  household_id uuid not null,
  points integer not null,
  status text default 'ready'::text not null,
  request_id uuid not null,
  claimed_by uuid,
  claimed_at timestamp with time zone default now() not null,
  sent_at timestamp with time zone,
  used_at timestamp with time zone,
  returned_at timestamp with time zone,
  return_reason text,
  store text,
  store_offer_ref text,
  store_transaction_id text
);

-- [3] household_members
create table public.household_members (
  household_id uuid not null,
  user_id uuid not null,
  created_at timestamp with time zone default now() not null
);

-- [3] household_short_invites
create table public.household_short_invites (
  code text not null,
  household_id uuid not null,
  created_by uuid not null,
  created_at timestamp with time zone default now() not null,
  expires_at timestamp with time zone default (now() + '7 days'::interval) not null
);

-- [3] household_subscriptions
create table public.household_subscriptions (
  household_id uuid not null,
  product_id text,
  store text,
  environment text,
  period_type text,
  expires_at timestamp with time zone,
  will_renew boolean default false not null,
  billing_issue boolean default false not null,
  buyer_user_id uuid,
  updated_at timestamp with time zone default now() not null
);

-- [3] households
create table public.households (
  id uuid default gen_random_uuid() not null,
  name text not null,
  invite_code text default upper(substr(replace((gen_random_uuid())::text, '-'::text, ''::text), 1, 12)) not null,
  state jsonb default '{"mealPlan": {}, "shopping": [], "inventory": []}'::jsonb not null,
  created_by uuid not null,
  created_at timestamp with time zone default now() not null,
  state_version bigint default 0 not null
);

-- [3] mission_steps
create table public.mission_steps (
  household_id uuid not null,
  day date not null,
  user_id uuid not null,
  step text not null,
  created_at timestamp with time zone default now() not null
);

-- [3] point_ledger
create table public.point_ledger (
  id bigint generated always as identity not null,
  household_id uuid not null,
  delta integer not null,
  balance_after integer not null,
  kind text not null,
  day date,
  coupon_id uuid,
  user_id uuid,
  memo text,
  created_at timestamp with time zone default now() not null
);

-- [3] point_lot_uses
create table public.point_lot_uses (
  ledger_id bigint not null,
  lot_id bigint not null,
  amount integer not null
);

-- [3] point_lots
create table public.point_lots (
  id bigint generated always as identity not null,
  household_id uuid not null,
  ledger_id bigint not null,
  amount integer not null,
  remaining integer not null,
  expires_on date not null,
  created_at timestamp with time zone default now() not null
);

-- [3] point_wallets
create table public.point_wallets (
  household_id uuid not null,
  balance integer default 0 not null,
  earned_total integer default 0 not null,
  used_total integer default 0 not null,
  updated_at timestamp with time zone default now() not null
);

-- [3] push_subscriptions
create table public.push_subscriptions (
  endpoint text not null,
  user_id uuid not null,
  household_id uuid not null,
  p256dh text not null,
  auth text not null,
  created_at timestamp with time zone default now() not null,
  updated_at timestamp with time zone default now() not null
);

-- [3] recipe_ingredients
create table public.recipe_ingredients (
  id bigint generated by default as identity not null,
  recipe_id bigint not null,
  ingredient_name text not null,
  normalized_name text,
  quantity numeric,
  unit text,
  quantity_note text,
  group_label text,
  ingredient_type text default 'unknown'::text not null,
  is_optional boolean default false not null,
  raw_text text,
  parse_status text default 'pending'::text not null,
  sort_order integer,
  created_at timestamp with time zone default now() not null
);

-- [3] recipes_external
create table public.recipes_external (
  id bigint generated by default as identity not null,
  source_provider text not null,
  source_recipe_id text not null,
  title text not null,
  app_category text default '미분류'::text not null,
  category_confidence text default 'review'::text not null,
  category_reason text,
  source_cooking_method text,
  source_food_type text,
  ingredients_text text,
  steps jsonb default '[]'::jsonb not null,
  main_image_url text,
  thumbnail_image_url text,
  serving_size text,
  calories_kcal text,
  carbs_g text,
  protein_g text,
  fat_g text,
  sodium_mg text,
  tags text,
  nutrition_tip text,
  source_payload jsonb default '{}'::jsonb not null,
  review_status text default 'pending'::text not null,
  is_published boolean default false not null,
  is_featured boolean default false not null,
  created_at timestamp with time zone default now() not null,
  updated_at timestamp with time zone default now() not null
);

-- [3] store_events
create table public.store_events (
  id text not null,
  household_id uuid,
  type text,
  received_at timestamp with time zone default now() not null
);

-- [3] store_offer_codes
create table public.store_offer_codes (
  code text not null,
  store text default 'APP_STORE'::text not null,
  coupon_id uuid,
  given_at timestamp with time zone,
  created_at timestamp with time zone default now() not null
);

-- [4] ai_limits.ai_limits_monthly_limit_check
alter table public.ai_limits add constraint ai_limits_monthly_limit_check CHECK ((monthly_limit >= 0));

-- [4] ai_limits.ai_limits_pkey
alter table public.ai_limits add constraint ai_limits_pkey PRIMARY KEY (kind);

-- [4] ai_requests.ai_requests_pkey
alter table public.ai_requests add constraint ai_requests_pkey PRIMARY KEY (id);

-- [4] ai_requests.ai_requests_status_check
alter table public.ai_requests add constraint ai_requests_status_check CHECK ((status = ANY (ARRAY['working'::text, 'done'::text, 'stopped'::text])));

-- [4] ai_unlimited_households.ai_unlimited_households_pkey
alter table public.ai_unlimited_households add constraint ai_unlimited_households_pkey PRIMARY KEY (household_id);

-- [4] ai_unlimited.ai_unlimited_pkey
alter table public.ai_unlimited add constraint ai_unlimited_pkey PRIMARY KEY (email);

-- [4] ai_usage.ai_usage_pkey
alter table public.ai_usage add constraint ai_usage_pkey PRIMARY KEY (household_id, kind, month);

-- [4] free_month_coupons.free_month_coupons_check
alter table public.free_month_coupons add constraint free_month_coupons_check CHECK (((status = 'used'::text) = (used_at IS NOT NULL)));

-- [4] free_month_coupons.free_month_coupons_check1
alter table public.free_month_coupons add constraint free_month_coupons_check1 CHECK (((status = 'returned'::text) = (returned_at IS NOT NULL)));

-- [4] free_month_coupons.free_month_coupons_pkey
alter table public.free_month_coupons add constraint free_month_coupons_pkey PRIMARY KEY (id);

-- [4] free_month_coupons.free_month_coupons_points_check
alter table public.free_month_coupons add constraint free_month_coupons_points_check CHECK ((points > 0));

-- [4] free_month_coupons.free_month_coupons_request_id_key
alter table public.free_month_coupons add constraint free_month_coupons_request_id_key UNIQUE (request_id);

-- [4] free_month_coupons.free_month_coupons_status_check
alter table public.free_month_coupons add constraint free_month_coupons_status_check CHECK ((status = ANY (ARRAY['ready'::text, 'sent'::text, 'used'::text, 'returned'::text])));

-- [4] free_month_coupons.free_month_coupons_store_transaction_id_key
alter table public.free_month_coupons add constraint free_month_coupons_store_transaction_id_key UNIQUE (store_transaction_id);

-- [4] household_members.household_members_pkey
alter table public.household_members add constraint household_members_pkey PRIMARY KEY (household_id, user_id);

-- [4] household_short_invites.household_short_invites_pkey
alter table public.household_short_invites add constraint household_short_invites_pkey PRIMARY KEY (code);

-- [4] household_subscriptions.household_subscriptions_pkey
alter table public.household_subscriptions add constraint household_subscriptions_pkey PRIMARY KEY (household_id);

-- [4] households.households_invite_code_key
alter table public.households add constraint households_invite_code_key UNIQUE (invite_code);

-- [4] households.households_name_check
alter table public.households add constraint households_name_check CHECK (((char_length(TRIM(BOTH FROM name)) >= 1) AND (char_length(TRIM(BOTH FROM name)) <= 80)));

-- [4] households.households_pkey
alter table public.households add constraint households_pkey PRIMARY KEY (id);

-- [4] mission_steps.mission_steps_pkey
alter table public.mission_steps add constraint mission_steps_pkey PRIMARY KEY (household_id, day, user_id, step);

-- [4] mission_steps.mission_steps_step_check
alter table public.mission_steps add constraint mission_steps_step_check CHECK ((step = ANY (ARRAY['new'::text, 'used'::text, 'check'::text])));

-- [4] point_ledger.point_ledger_balance_after_check
alter table public.point_ledger add constraint point_ledger_balance_after_check CHECK ((balance_after >= 0));

-- [4] point_ledger.point_ledger_check
alter table public.point_ledger add constraint point_ledger_check CHECK (((kind = 'mission_day'::text) = (day IS NOT NULL)));

-- [4] point_ledger.point_ledger_check1
alter table public.point_ledger add constraint point_ledger_check1 CHECK (((kind = ANY (ARRAY['coupon_claim'::text, 'coupon_return'::text])) = (coupon_id IS NOT NULL)));

-- [4] point_ledger.point_ledger_check2
alter table public.point_ledger add constraint point_ledger_check2 CHECK (((kind <> 'mission_day'::text) OR (delta > 0)));

-- [4] point_ledger.point_ledger_check3
alter table public.point_ledger add constraint point_ledger_check3 CHECK (((kind <> 'coupon_claim'::text) OR (delta < 0)));

-- [4] point_ledger.point_ledger_check4
alter table public.point_ledger add constraint point_ledger_check4 CHECK (((kind <> 'coupon_return'::text) OR (delta > 0)));

-- [4] point_ledger.point_ledger_delta_check
alter table public.point_ledger add constraint point_ledger_delta_check CHECK ((delta <> 0));

-- [4] point_ledger.point_ledger_expire_check
alter table public.point_ledger add constraint point_ledger_expire_check CHECK (((kind <> 'expire'::text) OR (delta < 0)));

-- [4] point_ledger.point_ledger_kind_check
alter table public.point_ledger add constraint point_ledger_kind_check CHECK ((kind = ANY (ARRAY['mission_day'::text, 'coupon_claim'::text, 'coupon_return'::text, 'adjust'::text, 'expire'::text])));

-- [4] point_ledger.point_ledger_pkey
alter table public.point_ledger add constraint point_ledger_pkey PRIMARY KEY (id);

-- [4] point_lot_uses.point_lot_uses_amount_check
alter table public.point_lot_uses add constraint point_lot_uses_amount_check CHECK ((amount > 0));

-- [4] point_lot_uses.point_lot_uses_pkey
alter table public.point_lot_uses add constraint point_lot_uses_pkey PRIMARY KEY (ledger_id, lot_id);

-- [4] point_lots.point_lots_amount_check
alter table public.point_lots add constraint point_lots_amount_check CHECK ((amount > 0));

-- [4] point_lots.point_lots_check
alter table public.point_lots add constraint point_lots_check CHECK (((remaining >= 0) AND (remaining <= amount)));

-- [4] point_lots.point_lots_ledger_id_key
alter table public.point_lots add constraint point_lots_ledger_id_key UNIQUE (ledger_id);

-- [4] point_lots.point_lots_pkey
alter table public.point_lots add constraint point_lots_pkey PRIMARY KEY (id);

-- [4] point_wallets.point_wallets_balance_check
alter table public.point_wallets add constraint point_wallets_balance_check CHECK ((balance >= 0));

-- [4] point_wallets.point_wallets_earned_total_check
alter table public.point_wallets add constraint point_wallets_earned_total_check CHECK ((earned_total >= 0));

-- [4] point_wallets.point_wallets_pkey
alter table public.point_wallets add constraint point_wallets_pkey PRIMARY KEY (household_id);

-- [4] point_wallets.point_wallets_used_total_check
alter table public.point_wallets add constraint point_wallets_used_total_check CHECK ((used_total >= 0));

-- [4] push_subscriptions.push_subscriptions_pkey
alter table public.push_subscriptions add constraint push_subscriptions_pkey PRIMARY KEY (endpoint);

-- [4] recipe_ingredients.recipe_ingredients_ingredient_type_check
alter table public.recipe_ingredients add constraint recipe_ingredients_ingredient_type_check CHECK ((ingredient_type = ANY (ARRAY['main'::text, 'seasoning'::text, 'sauce'::text, 'garnish'::text, 'unknown'::text])));

-- [4] recipe_ingredients.recipe_ingredients_parse_status_check
alter table public.recipe_ingredients add constraint recipe_ingredients_parse_status_check CHECK ((parse_status = ANY (ARRAY['pending'::text, 'parsed'::text, 'review'::text])));

-- [4] recipe_ingredients.recipe_ingredients_pkey
alter table public.recipe_ingredients add constraint recipe_ingredients_pkey PRIMARY KEY (id);

-- [4] recipes_external.recipes_external_category_check
alter table public.recipes_external add constraint recipes_external_category_check CHECK ((app_category = ANY (ARRAY['한식'::text, '양식'::text, '중식'::text, '일식'::text, '간편식'::text, '미분류'::text])));

-- [4] recipes_external.recipes_external_pkey
alter table public.recipes_external add constraint recipes_external_pkey PRIMARY KEY (id);

-- [4] recipes_external.recipes_external_review_check
alter table public.recipes_external add constraint recipes_external_review_check CHECK ((review_status = ANY (ARRAY['pending'::text, 'approved'::text, 'rejected'::text])));

-- [4] recipes_external.recipes_external_source_unique
alter table public.recipes_external add constraint recipes_external_source_unique UNIQUE (source_provider, source_recipe_id);

-- [4] store_events.store_events_pkey
alter table public.store_events add constraint store_events_pkey PRIMARY KEY (id);

-- [4] store_offer_codes.store_offer_codes_coupon_id_key
alter table public.store_offer_codes add constraint store_offer_codes_coupon_id_key UNIQUE (coupon_id);

-- [4] store_offer_codes.store_offer_codes_pkey
alter table public.store_offer_codes add constraint store_offer_codes_pkey PRIMARY KEY (code);

-- [5] ai_requests.ai_requests_household_id_fkey
alter table public.ai_requests add constraint ai_requests_household_id_fkey FOREIGN KEY (household_id) REFERENCES households(id) ON DELETE CASCADE;

-- [5] ai_requests.ai_requests_user_id_fkey
alter table public.ai_requests add constraint ai_requests_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

-- [5] ai_unlimited_households.ai_unlimited_households_household_id_fk
alter table public.ai_unlimited_households add constraint ai_unlimited_households_household_id_fkey FOREIGN KEY (household_id) REFERENCES households(id) ON DELETE CASCADE;

-- [5] ai_usage.ai_usage_household_id_fkey
alter table public.ai_usage add constraint ai_usage_household_id_fkey FOREIGN KEY (household_id) REFERENCES households(id) ON DELETE CASCADE;

-- [5] ai_usage.ai_usage_kind_fkey
alter table public.ai_usage add constraint ai_usage_kind_fkey FOREIGN KEY (kind) REFERENCES ai_limits(kind);

-- [5] free_month_coupons.free_month_coupons_claimed_by_fkey
alter table public.free_month_coupons add constraint free_month_coupons_claimed_by_fkey FOREIGN KEY (claimed_by) REFERENCES auth.users(id) ON DELETE SET NULL;

-- [5] free_month_coupons.free_month_coupons_household_id_fkey
alter table public.free_month_coupons add constraint free_month_coupons_household_id_fkey FOREIGN KEY (household_id) REFERENCES households(id) ON DELETE CASCADE;

-- [5] household_members.household_members_household_id_fkey
alter table public.household_members add constraint household_members_household_id_fkey FOREIGN KEY (household_id) REFERENCES households(id) ON DELETE CASCADE;

-- [5] household_members.household_members_user_id_fkey
alter table public.household_members add constraint household_members_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

-- [5] household_short_invites.household_short_invites_created_by_fkey
alter table public.household_short_invites add constraint household_short_invites_created_by_fkey FOREIGN KEY (created_by) REFERENCES auth.users(id) ON DELETE CASCADE;

-- [5] household_short_invites.household_short_invites_household_id_fk
alter table public.household_short_invites add constraint household_short_invites_household_id_fkey FOREIGN KEY (household_id) REFERENCES households(id) ON DELETE CASCADE;

-- [5] household_subscriptions.household_subscriptions_household_id_fk
alter table public.household_subscriptions add constraint household_subscriptions_household_id_fkey FOREIGN KEY (household_id) REFERENCES households(id) ON DELETE CASCADE;

-- [5] households.households_created_by_fkey
alter table public.households add constraint households_created_by_fkey FOREIGN KEY (created_by) REFERENCES auth.users(id) ON DELETE CASCADE;

-- [5] mission_steps.mission_steps_household_id_fkey
alter table public.mission_steps add constraint mission_steps_household_id_fkey FOREIGN KEY (household_id) REFERENCES households(id) ON DELETE CASCADE;

-- [5] mission_steps.mission_steps_user_id_fkey
alter table public.mission_steps add constraint mission_steps_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

-- [5] point_ledger.point_ledger_household_id_fkey
alter table public.point_ledger add constraint point_ledger_household_id_fkey FOREIGN KEY (household_id) REFERENCES households(id) ON DELETE CASCADE;

-- [5] point_ledger.point_ledger_user_id_fkey
alter table public.point_ledger add constraint point_ledger_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE SET NULL;

-- [5] point_lot_uses.point_lot_uses_ledger_id_fkey
alter table public.point_lot_uses add constraint point_lot_uses_ledger_id_fkey FOREIGN KEY (ledger_id) REFERENCES point_ledger(id) ON DELETE CASCADE;

-- [5] point_lot_uses.point_lot_uses_lot_id_fkey
alter table public.point_lot_uses add constraint point_lot_uses_lot_id_fkey FOREIGN KEY (lot_id) REFERENCES point_lots(id) ON DELETE CASCADE;

-- [5] point_lots.point_lots_household_id_fkey
alter table public.point_lots add constraint point_lots_household_id_fkey FOREIGN KEY (household_id) REFERENCES households(id) ON DELETE CASCADE;

-- [5] point_lots.point_lots_ledger_id_fkey
alter table public.point_lots add constraint point_lots_ledger_id_fkey FOREIGN KEY (ledger_id) REFERENCES point_ledger(id) ON DELETE CASCADE;

-- [5] point_wallets.point_wallets_household_id_fkey
alter table public.point_wallets add constraint point_wallets_household_id_fkey FOREIGN KEY (household_id) REFERENCES households(id) ON DELETE CASCADE;

-- [5] push_subscriptions.push_subscriptions_household_id_fkey
alter table public.push_subscriptions add constraint push_subscriptions_household_id_fkey FOREIGN KEY (household_id) REFERENCES households(id) ON DELETE CASCADE;

-- [5] push_subscriptions.push_subscriptions_user_id_fkey
alter table public.push_subscriptions add constraint push_subscriptions_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

-- [5] recipe_ingredients.recipe_ingredients_recipe_id_fkey
alter table public.recipe_ingredients add constraint recipe_ingredients_recipe_id_fkey FOREIGN KEY (recipe_id) REFERENCES recipes_external(id) ON DELETE CASCADE;

-- [5] store_offer_codes.store_offer_codes_coupon_id_fkey
alter table public.store_offer_codes add constraint store_offer_codes_coupon_id_fkey FOREIGN KEY (coupon_id) REFERENCES free_month_coupons(id) ON DELETE SET NULL;

-- [6] ai_requests_household_idx
CREATE INDEX ai_requests_household_idx ON public.ai_requests USING btree (household_id, kind, status, created_at);

-- [6] free_month_coupons_one_open
CREATE UNIQUE INDEX free_month_coupons_one_open ON public.free_month_coupons USING btree (household_id) WHERE (status = ANY (ARRAY['ready'::text, 'sent'::text]));

-- [6] household_short_invites_household_idx
CREATE INDEX household_short_invites_household_idx ON public.household_short_invites USING btree (household_id, expires_at DESC);

-- [6] idx_recipe_ingredients_normalized_name
CREATE INDEX idx_recipe_ingredients_normalized_name ON public.recipe_ingredients USING btree (normalized_name);

-- [6] idx_recipe_ingredients_parse_status
CREATE INDEX idx_recipe_ingredients_parse_status ON public.recipe_ingredients USING btree (parse_status);

-- [6] idx_recipe_ingredients_recipe_id
CREATE INDEX idx_recipe_ingredients_recipe_id ON public.recipe_ingredients USING btree (recipe_id);

-- [6] point_ledger_household_idx
CREATE INDEX point_ledger_household_idx ON public.point_ledger USING btree (household_id, id DESC);

-- [6] point_ledger_one_claim
CREATE UNIQUE INDEX point_ledger_one_claim ON public.point_ledger USING btree (coupon_id) WHERE (kind = 'coupon_claim'::text);

-- [6] point_ledger_one_day
CREATE UNIQUE INDEX point_ledger_one_day ON public.point_ledger USING btree (household_id, day) WHERE (kind = 'mission_day'::text);

-- [6] point_ledger_one_return
CREATE UNIQUE INDEX point_ledger_one_return ON public.point_ledger USING btree (coupon_id) WHERE (kind = 'coupon_return'::text);

-- [6] point_lots_open_idx
CREATE INDEX point_lots_open_idx ON public.point_lots USING btree (household_id, expires_on, id) WHERE (remaining > 0);

-- [6] push_subscriptions_household_idx
CREATE INDEX push_subscriptions_household_idx ON public.push_subscriptions USING btree (household_id);

-- [6] recipes_external_category_idx
CREATE INDEX recipes_external_category_idx ON public.recipes_external USING btree (app_category);

-- [6] recipes_external_published_idx
CREATE INDEX recipes_external_published_idx ON public.recipes_external USING btree (is_published, is_featured);

-- [6] recipes_external_title_idx
CREATE INDEX recipes_external_title_idx ON public.recipes_external USING gin (to_tsvector('simple'::regconfig, title));

-- [7] admin_adjust_points(p_household_id uuid, p_delta integer, p_mem
CREATE OR REPLACE FUNCTION public.admin_adjust_points(p_household_id uuid, p_delta integer, p_memo text)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare nb int;
begin
  if p_memo is null or trim(p_memo) = '' then raise exception 'MEMO_REQUIRED'; end if;
  perform public.nk_lock_wallet(p_household_id);
  nb := public.nk_points_move(p_household_id, p_delta, 'adjust', null, null, null, p_memo);
  return json_build_object('ok', true, 'balance', nb);
end; $function$
;

-- [7] admin_points_audit()
CREATE OR REPLACE FUNCTION public.admin_points_audit()
 RETURNS TABLE(household_id uuid, wallet_balance integer, ledger_sum bigint, lots_sum bigint)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select w.household_id, w.balance,
         (select coalesce(sum(delta), 0) from public.point_ledger l where l.household_id = w.household_id),
         (select coalesce(sum(remaining), 0) from public.point_lots x where x.household_id = w.household_id)
    from public.point_wallets w
   where w.balance <> (select coalesce(sum(delta), 0) from public.point_ledger l where l.household_id = w.household_id)
      or w.balance <> (select coalesce(sum(remaining), 0) from public.point_lots x where x.household_id = w.household_id);
$function$
;

-- [7] ai_credit_fail(p_request_id uuid, p_result jsonb)
CREATE OR REPLACE FUNCTION public.ai_credit_fail(p_request_id uuid, p_result jsonb DEFAULT NULL::jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
  update public.ai_requests set status = 'stopped', result = p_result, updated_at = now()
   where id = p_request_id and user_id = auth.uid() and status = 'working';
end; $function$
;

-- [7] ai_credit_finish(p_request_id uuid, p_result jsonb)
CREATE OR REPLACE FUNCTION public.ai_credit_finish(p_request_id uuid, p_result jsonb DEFAULT NULL::jsonb)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  r public.ai_requests%rowtype;
  lim int;
  cur int;
  m text;
begin
  if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
  select * into r from public.ai_requests where id = p_request_id and user_id = auth.uid() for update;
  if not found then raise exception 'BAD_REQUEST'; end if;
  if r.status = 'stopped' then return json_build_object('ok', false, 'stopped', true); end if;
 
  select monthly_limit into lim from public.ai_limits where kind = r.kind;
  if public.nk_household_unlimited(r.household_id) then lim := 1000000; end if;
  m := public.nk_period_key(r.household_id);
 
  if r.status = 'done' then
    select used into cur from public.ai_usage where household_id = r.household_id and kind = r.kind and month = m;
    return json_build_object('ok', true, 'used', coalesce(cur, 0), 'limit', lim, 'left', greatest(lim - coalesce(cur, 0), 0));
  end if;
 
  update public.ai_requests set status = 'done', result = p_result, updated_at = now() where id = r.id;
  insert into public.ai_usage(household_id, kind, month, used)
  values (r.household_id, r.kind, m, 1)
  on conflict (household_id, kind, month) do update set used = public.ai_usage.used + 1, updated_at = now()
  returning used into cur;
  return json_build_object('ok', true, 'used', cur, 'limit', lim, 'left', greatest(lim - cur, 0));
end; $function$
;

-- [7] ai_credit_start(p_household_id uuid, p_kind text, p_request_id 
CREATE OR REPLACE FUNCTION public.ai_credit_start(p_household_id uuid, p_kind text, p_request_id uuid)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  lim int;
  used_now int;
  busy int;
  m text := public.nk_period_key(p_household_id);
  r public.ai_requests%rowtype;
begin
  if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
  if p_request_id is null then raise exception 'BAD_REQUEST'; end if;
  if not exists (select 1 from public.household_members
                  where household_id = p_household_id and user_id = auth.uid()) then
    raise exception 'NOT_A_MEMBER';
  end if;
  select monthly_limit into lim from public.ai_limits where kind = p_kind;
  if lim is null then raise exception 'UNKNOWN_KIND'; end if;
  if public.nk_household_unlimited(p_household_id) then lim := 1000000; end if;
 
  perform pg_advisory_xact_lock(hashtext('nk_ai:' || p_household_id::text || ':' || p_kind));
 
  select * into r from public.ai_requests where id = p_request_id;
  if found then
    if r.user_id <> auth.uid() or r.household_id <> p_household_id or r.kind <> p_kind then raise exception 'BAD_REQUEST'; end if;
    if r.status = 'stopped' then return json_build_object('ok', false, 'stopped', true); end if;
    if r.status = 'done' then raise exception 'BAD_REQUEST'; end if;
  end if;
 
  delete from public.ai_requests where household_id = p_household_id and created_at < now() - interval '40 days';
 
  select coalesce(max(used), 0) into used_now from public.ai_usage
   where household_id = p_household_id and kind = p_kind and month = m;
  select count(*) into busy from public.ai_requests
   where household_id = p_household_id and kind = p_kind and status = 'working'
     and updated_at > now() - interval '5 minutes' and id <> p_request_id;
 
  if used_now + busy >= lim then
    return json_build_object('ok', false, 'used', used_now, 'limit', lim, 'left', 0,
                             'resets', to_char(public.nk_period_next(p_household_id), 'YYYY-MM-DD'));
  end if;
 
  insert into public.ai_requests(id, household_id, user_id, kind)
  values (p_request_id, p_household_id, auth.uid(), p_kind)
  on conflict (id) do update set updated_at = now();
 
  return json_build_object('ok', true, 'used', used_now, 'limit', lim,
                           'left', greatest(lim - used_now - busy - 1, 0));
end; $function$
;

-- [7] ai_credit_stop(p_request_id uuid, p_household_id uuid, p_kind t
CREATE OR REPLACE FUNCTION public.ai_credit_stop(p_request_id uuid, p_household_id uuid DEFAULT NULL::uuid, p_kind text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
  update public.ai_requests set status = 'stopped', updated_at = now()
   where id = p_request_id and user_id = auth.uid() and status = 'working';
  if not found and p_household_id is not null and p_kind is not null
     and exists (select 1 from public.household_members
                  where household_id = p_household_id and user_id = auth.uid()) then
    insert into public.ai_requests(id, household_id, user_id, kind, status)
    values (p_request_id, p_household_id, auth.uid(), p_kind, 'stopped')
    on conflict (id) do nothing;
  end if;
end; $function$
;

-- [7] ai_request_result(p_request_id uuid)
CREATE OR REPLACE FUNCTION public.ai_request_result(p_request_id uuid)
 RETURNS json
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  r public.ai_requests%rowtype;
begin
  if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
  select * into r from public.ai_requests
   where id = p_request_id and user_id = auth.uid() and created_at > now() - interval '1 day';
  if not found then return json_build_object('status', 'none'); end if;
  if r.status = 'working' and r.updated_at < now() - interval '5 minutes' then
    return json_build_object('status', 'stopped');
  end if;
  return json_build_object('status', r.status, 'result', case when r.status = 'working' then null else r.result end);
end; $function$
;

-- [7] claim_free_month(p_household_id uuid, p_request_id uuid)
CREATE OR REPLACE FUNCTION public.claim_free_month(p_household_id uuid, p_request_id uuid)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
end; $function$
;

-- [7] create_fridge(p_name text)
CREATE OR REPLACE FUNCTION public.create_fridge(p_name text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
end; $function$
;

-- [7] create_household(p_name text, p_state jsonb)
CREATE OR REPLACE FUNCTION public.create_household(p_name text, p_state jsonb DEFAULT '{"mealPlan": {}, "shopping": [], "inventory": []}'::jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  new_household_id uuid;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;
  if exists (select 1 from public.household_members where user_id = auth.uid()) then
    raise exception 'User already belongs to a household';
  end if;
  if p_name is null or char_length(trim(p_name)) not between 1 and 80 then
    raise exception 'Household name must be between 1 and 80 characters';
  end if;

  insert into public.households (name, state, created_by)
  values (trim(p_name), coalesce(p_state, '{"inventory":[],"shopping":[],"mealPlan":{}}'::jsonb), auth.uid())
  returning id into new_household_id;

  insert into public.household_members (household_id, user_id)
  values (new_household_id, auth.uid());

  return new_household_id;
end;
$function$
;

-- [7] create_invite(p_household_id uuid)
CREATE OR REPLACE FUNCTION public.create_invite(p_household_id uuid DEFAULT NULL::uuid)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  hid uuid := p_household_id;
  inv public.household_short_invites%rowtype;
  new_code text;
  tries int := 0;
begin
  if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
 
  if hid is null then
    select household_id into hid from public.household_members where user_id = auth.uid() limit 1;
  end if;
  if hid is null or not exists (
    select 1 from public.household_members where household_id = hid and user_id = auth.uid()
  ) then
    raise exception 'NOT_A_MEMBER';
  end if;
 
  select * into inv from public.household_short_invites
   where household_id = hid and expires_at > now() + interval '1 day'
   order by expires_at desc limit 1;
  if inv.code is not null then
    return json_build_object('code', inv.code, 'expires_at', inv.expires_at);
  end if;
 
  loop
    tries := tries + 1;
    new_code := public.nk_random_code();
    begin
      insert into public.household_short_invites(code, household_id, created_by)
      values (new_code, hid, auth.uid())
      returning * into inv;
      exit;
    exception when unique_violation then
      if tries > 10 then raise; end if;
    end;
  end loop;
 
  return json_build_object('code', inv.code, 'expires_at', inv.expires_at);
end; $function$
;

-- [7] delete_my_account()
CREATE OR REPLACE FUNCTION public.delete_my_account()
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth'
AS $function$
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
end; $function$
;

-- [7] delete_push_subscription(p_endpoint text)
CREATE OR REPLACE FUNCTION public.delete_push_subscription(p_endpoint text)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
  delete from public.push_subscriptions where endpoint = p_endpoint and user_id = auth.uid();
  return json_build_object('ok', true);
end; $function$
;

-- [7] fridge_members(p_household_id uuid)
CREATE OR REPLACE FUNCTION public.fridge_members(p_household_id uuid)
 RETURNS json
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare owner uuid;
begin
  perform public.nk_require_member(p_household_id);
  owner := public.nk_fridge_owner(p_household_id);
  return json_build_object(
    'owner', owner,
    'members', coalesce((select json_agg(user_id order by user_id = owner desc, user_id)
                           from public.household_members where household_id = p_household_id), '[]'::json));
end; $function$
;

-- [7] get_ai_credits(p_household_id uuid)
CREATE OR REPLACE FUNCTION public.get_ai_credits(p_household_id uuid)
 RETURNS json
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  unl boolean;
  m text := public.nk_period_key(p_household_id);
  res jsonb;
begin
  if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
  if not exists (select 1 from public.household_members
                  where household_id = p_household_id and user_id = auth.uid()) then
    raise exception 'NOT_A_MEMBER';
  end if;
  unl := public.nk_household_unlimited(p_household_id);
  select coalesce(jsonb_object_agg(l.kind, jsonb_build_object(
           'used', coalesce(u.used, 0),
           'limit', case when unl then 1000000 else l.monthly_limit end,
           'left', case when unl then 1000000 - coalesce(u.used, 0)
                        else greatest(l.monthly_limit - coalesce(u.used, 0), 0) end)), '{}'::jsonb)
    into res
    from public.ai_limits l
    left join public.ai_usage u
      on u.kind = l.kind and u.household_id = p_household_id and u.month = m;
  return (res || jsonb_build_object('_resets', to_char(public.nk_period_next(p_household_id), 'YYYY-MM-DD'),
                                    '_unlimited', unl))::json;
end; $function$
;

-- [7] get_coupon_store(p_household_id uuid)
CREATE OR REPLACE FUNCTION public.get_coupon_store(p_household_id uuid)
 RETURNS json
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare me uuid := public.nk_require_member(p_household_id); c public.free_month_coupons;
begin
  select * into c from public.free_month_coupons
   where household_id = p_household_id and status in ('ready', 'sent')
   order by claimed_at desc limit 1;
  if c.id is null then return null; end if;
  return json_build_object('id', c.id, 'status', c.status, 'sent_at', c.sent_at,
    'kind', case when coalesce(c.store_offer_ref, '') like 'code:%' then 'code'
                 when coalesce(c.store_offer_ref, '') like 'promo:%' then 'promo' else null end);
end; $function$
;

-- [7] get_point_history(p_household_id uuid, p_limit integer, p_befor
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
             'memo', case when l.kind in ('coupon_return', 'expire') then l.memo else null end)
           order by l.id desc)
      from (select * from public.point_ledger
             where household_id = p_household_id and (p_before_id is null or id < p_before_id)
             order by id desc limit least(greatest(coalesce(p_limit, 30), 1), 100)) l
  ), '[]'::json);
end; $function$
;

-- [7] get_points(p_household_id uuid)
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
                  'first_on', soon.first_on, 'first_points', soon.first_pts, 'points', soon.total_pts) end
  );
end; $function$
;

-- [7] get_subscription(p_household_id uuid)
CREATE OR REPLACE FUNCTION public.get_subscription(p_household_id uuid)
 RETURNS json
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
end; $function$
;

-- [7] join_household(p_invite_code text)
CREATE OR REPLACE FUNCTION public.join_household(p_invite_code text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  target_household_id uuid;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;
  if exists (select 1 from public.household_members where user_id = auth.uid()) then
    raise exception 'User already belongs to a household';
  end if;

  select id into target_household_id
  from public.households
  where invite_code = upper(trim(coalesce(p_invite_code, '')));

  if target_household_id is null then
    raise exception 'Invalid invite code';
  end if;

  insert into public.household_members (household_id, user_id)
  values (target_household_id, auth.uid());

  return target_household_id;
end;
$function$
;

-- [7] join_with_invite(p_code text)
CREATE OR REPLACE FUNCTION public.join_with_invite(p_code text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  c text := upper(regexp_replace(coalesce(p_code, ''), '[^A-Za-z0-9]', '', 'g'));
  inv public.household_short_invites%rowtype;
begin
  if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
 
  select * into inv from public.household_short_invites where code = c;
  if inv.code is null then raise exception 'INVITE_INVALID'; end if;
  if inv.expires_at <= now() then raise exception 'INVITE_EXPIRED'; end if;
 
  if not exists (
    select 1 from public.household_members where household_id = inv.household_id and user_id = auth.uid()
  ) then
    insert into public.household_members(household_id, user_id) values (inv.household_id, auth.uid());
  end if;
 
  return inv.household_id;
end; $function$
;

-- [7] leave_fridge(p_household_id uuid)
CREATE OR REPLACE FUNCTION public.leave_fridge(p_household_id uuid)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
end; $function$
;

-- [7] mark_coupon_promo_sent(p_household_id uuid, p_coupon_id uuid, p
CREATE OR REPLACE FUNCTION public.mark_coupon_promo_sent(p_household_id uuid, p_coupon_id uuid, p_store text)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare me uuid := public.nk_require_member(p_household_id);
begin
  if not exists (select 1 from public.free_month_coupons
                  where id = p_coupon_id and household_id = p_household_id) then
    return json_build_object('ok', false, 'reason', 'NO_COUPON');
  end if;
  return public.store_coupon_sent(p_coupon_id, coalesce(nullif(p_store, ''), 'APP_STORE'), 'promo:free_month');
end; $function$
;

-- [7] my_fridges()
CREATE OR REPLACE FUNCTION public.my_fridges()
 RETURNS json
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
end; $function$
;

-- [7] nk_bump_state_version()
CREATE OR REPLACE FUNCTION public.nk_bump_state_version()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
begin
  if new.state is distinct from old.state and new.state_version = old.state_version then
    new.state_version := old.state_version + 1;
  end if;
  return new;
end; $function$
;

-- [7] nk_coupon_return(p_coupon_id uuid, p_reason text, p_user uuid, 
CREATE OR REPLACE FUNCTION public.nk_coupon_return(p_coupon_id uuid, p_reason text, p_user uuid, p_allow_sent boolean)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
end; $function$
;

-- [7] nk_day_points()
CREATE OR REPLACE FUNCTION public.nk_day_points()
 RETURNS integer
 LANGUAGE sql
 IMMUTABLE
AS $function$ select 100 $function$
;

-- [7] nk_expire_points(p_household_id uuid)
CREATE OR REPLACE FUNCTION public.nk_expire_points(p_household_id uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
end; $function$
;

-- [7] nk_first_member(p_household_id uuid, p_except uuid)
CREATE OR REPLACE FUNCTION public.nk_first_member(p_household_id uuid, p_except uuid DEFAULT NULL::uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
end; $function$
;

-- [7] nk_free_month_points()
CREATE OR REPLACE FUNCTION public.nk_free_month_points()
 RETURNS integer
 LANGUAGE sql
 IMMUTABLE
AS $function$ select 5900 $function$
;

-- [7] nk_fridge_owner(p_household_id uuid)
CREATE OR REPLACE FUNCTION public.nk_fridge_owner(p_household_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare who uuid;
begin
  select created_by into who from public.households where id = p_household_id;
  -- 만든 사람이 이미 이 냉장고에 없으면 가장 먼저 들어온 가족이 대신해요
  if who is null or not exists (select 1 from public.household_members where household_id = p_household_id and user_id = who) then
    who := public.nk_first_member(p_household_id);
  end if;
  return who;
end; $function$
;

-- [7] nk_household_subscribed(p_household_id uuid)
CREATE OR REPLACE FUNCTION public.nk_household_subscribed(p_household_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (select 1 from public.household_subscriptions s
                  where s.household_id = p_household_id and s.expires_at > now());
$function$
;

-- [7] nk_household_unlimited(p_household_id uuid)
CREATE OR REPLACE FUNCTION public.nk_household_unlimited(p_household_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'auth'
AS $function$
  select exists (select 1 from public.ai_unlimited_households h where h.household_id = p_household_id)
      or exists (
    select 1 from public.household_members m
      join auth.users u on u.id = m.user_id
      join public.ai_unlimited a on lower(a.email) = lower(u.email)
     where m.household_id = p_household_id)
      or public.nk_household_subscribed(p_household_id);
$function$
;

-- [7] nk_kst_today()
CREATE OR REPLACE FUNCTION public.nk_kst_today()
 RETURNS date
 LANGUAGE sql
 STABLE
AS $function$
  select (now() at time zone 'Asia/Seoul')::date
$function$
;

-- [7] nk_lock_wallet(p_household_id uuid)
CREATE OR REPLACE FUNCTION public.nk_lock_wallet(p_household_id uuid)
 RETURNS point_wallets
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare w public.point_wallets;
begin
  insert into public.point_wallets(household_id) values (p_household_id) on conflict (household_id) do nothing;
  perform 1 from public.point_wallets where household_id = p_household_id for update;
  perform public.nk_expire_points(p_household_id);   -- 기간 지난 포인트부터 정리
  select * into w from public.point_wallets where household_id = p_household_id;
  return w;
end; $function$
;

-- [7] nk_month()
CREATE OR REPLACE FUNCTION public.nk_month()
 RETURNS text
 LANGUAGE sql
 STABLE
AS $function$
  select to_char(now() at time zone 'Asia/Seoul', 'YYYY-MM');
$function$
;

-- [7] nk_period_key(p_household_id uuid)
CREATE OR REPLACE FUNCTION public.nk_period_key(p_household_id uuid)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select to_char(public.nk_period_start(p_household_id), 'YYYY-MM-DD');
$function$
;

-- [7] nk_period_next(p_household_id uuid)
CREATE OR REPLACE FUNCTION public.nk_period_next(p_household_id uuid)
 RETURNS date
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  made date;
  s date := public.nk_period_start(p_household_id);
  anchor int;
  m date := (date_trunc('month', s) + interval '1 month')::date;
begin
  select (created_at at time zone 'Asia/Seoul')::date into made from public.households where id = p_household_id;
  anchor := coalesce(extract(day from made)::int, 1);
  return m + (least(anchor, extract(day from (m + interval '1 month - 1 day'))::int) - 1);
end; $function$
;

-- [7] nk_period_start(p_household_id uuid)
CREATE OR REPLACE FUNCTION public.nk_period_start(p_household_id uuid)
 RETURNS date
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  made date;
  today date := (now() at time zone 'Asia/Seoul')::date;
  anchor int;
  this_start date;
  m date;
begin
  select (created_at at time zone 'Asia/Seoul')::date into made from public.households where id = p_household_id;
  if made is null then return date_trunc('month', today)::date; end if;
  anchor := extract(day from made)::int;
  m := date_trunc('month', today)::date;
  -- 짧은 달은 말일로 맞춰요
  this_start := m + (least(anchor, extract(day from (m + interval '1 month - 1 day'))::int) - 1);
  if today >= this_start then return this_start; end if;
  m := (m - interval '1 month')::date;
  return m + (least(anchor, extract(day from (m + interval '1 month - 1 day'))::int) - 1);
end; $function$
;

-- [7] nk_points_move(p_household_id uuid, p_delta integer, p_kind tex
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
end; $function$
;

-- [7] nk_random_code()
CREATE OR REPLACE FUNCTION public.nk_random_code()
 RETURNS text
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
declare
  alphabet constant text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  result text := '';
  b bytea := decode(replace(gen_random_uuid()::text, '-', ''), 'hex');
  i int;
begin
  for i in 0..5 loop
    result := result || substr(alphabet, (get_byte(b, i) % 31) + 1, 1);
  end loop;
  return result;
end; $function$
;

-- [7] nk_require_member(p_household_id uuid)
CREATE OR REPLACE FUNCTION public.nk_require_member(p_household_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
  if p_household_id is null or not exists (
    select 1 from public.household_members
     where household_id = p_household_id and user_id = auth.uid()) then
    raise exception 'NOT_A_MEMBER';
  end if;
  return auth.uid();
end; $function$
;

-- [7] nk_set_household_creator()
CREATE OR REPLACE FUNCTION public.nk_set_household_creator()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
begin
  if new.created_by is null then new.created_by := auth.uid(); end if;
  return new;
end; $function$
;

-- [7] peek_invite(p_code text)
CREATE OR REPLACE FUNCTION public.peek_invite(p_code text)
 RETURNS json
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  c text := upper(regexp_replace(coalesce(p_code, ''), '[^A-Za-z0-9]', '', 'g'));
  inv public.household_short_invites%rowtype;
  hname text;
  inviter text;
  members int;
begin
  select * into inv from public.household_short_invites where code = c;
  if inv.code is null then
    return json_build_object('status', 'invalid');
  end if;
 
  select name into hname from public.households where id = inv.household_id;
  select nullif(trim(raw_user_meta_data->>'name'), '') into inviter from auth.users where id = inv.created_by;
  select count(*) into members from public.household_members where household_id = inv.household_id;
 
  return json_build_object(
    'status', case when inv.expires_at > now() then 'ok' else 'expired' end,
    'household_id', inv.household_id,
    'household_name', hname,
    'inviter_name', inviter,
    'member_count', members,
    'expires_at', inv.expires_at
  );
end; $function$
;

-- [7] push_targets(p_kind text)
CREATE OR REPLACE FUNCTION public.push_targets(p_kind text)
 RETURNS TABLE(endpoint text, p256dh text, auth text, names text[], empty boolean)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  today date := public.nk_kst_today();
begin
  if p_kind = 'daily' then
    return query
      select s.endpoint, s.p256dh, s.auth, null::text[],
             coalesce(jsonb_array_length(case when jsonb_typeof(h.state->'inventory') = 'array' then h.state->'inventory' end), 0) = 0
        from public.push_subscriptions s
        join public.household_members m on m.household_id = s.household_id and m.user_id = s.user_id
        join public.households h on h.id = s.household_id
       where (select count(*) from public.mission_steps ms
               where ms.household_id = s.household_id and ms.user_id = s.user_id and ms.day = today) < 3;
  elsif p_kind = 'expiry' then
    return query
      with soon as (
        select h.id as household_id,
               array_agg(it->>'name' order by it->>'expiry', it->>'name') as names
          from public.households h
          cross join lateral jsonb_array_elements(
            case when jsonb_typeof(h.state->'inventory') = 'array' then h.state->'inventory' else '[]'::jsonb end) it
         where coalesce(it->>'expiry', '') ~ '^\d{4}-\d{2}-\d{2}$'
           and (it->>'expiry')::date between today and today + 1
           and coalesce(it->>'qty', '') ~ '^-?\d+(\.\d+)?$'
           and (it->>'qty')::numeric > 0
           and exists (select 1 from public.push_subscriptions s where s.household_id = h.id)
         group by h.id
      )
      select s.endpoint, s.p256dh, s.auth, soon.names, false
        from public.push_subscriptions s
        join soon on soon.household_id = s.household_id
        join public.household_members m on m.household_id = s.household_id and m.user_id = s.user_id;
  else
    raise exception 'UNKNOWN_KIND';
  end if;
end; $function$
;

-- [7] record_mission_step(p_household_id uuid, p_step text, p_day dat
CREATE OR REPLACE FUNCTION public.record_mission_step(p_household_id uuid, p_step text, p_day date DEFAULT NULL::date)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
end; $function$
;

-- [7] refund_ai_credit(p_household_id uuid, p_kind text)
CREATE OR REPLACE FUNCTION public.refund_ai_credit(p_household_id uuid, p_kind text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
  if not exists (select 1 from public.household_members
                  where household_id = p_household_id and user_id = auth.uid()) then
    raise exception 'NOT_A_MEMBER';
  end if;
  update public.ai_usage
     set used = greatest(used - 1, 0), updated_at = now()
   where household_id = p_household_id and kind = p_kind and month = public.nk_period_key(p_household_id);
end; $function$
;

-- [7] remove_fridge_member(p_household_id uuid, p_user_id uuid)
CREATE OR REPLACE FUNCTION public.remove_fridge_member(p_household_id uuid, p_user_id uuid)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
end; $function$
;

-- [7] return_code_coupon(p_household_id uuid, p_coupon_id uuid)
CREATE OR REPLACE FUNCTION public.return_code_coupon(p_household_id uuid, p_coupon_id uuid)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
end; $function$
;

-- [7] return_free_month(p_household_id uuid, p_coupon_id uuid)
CREATE OR REPLACE FUNCTION public.return_free_month(p_household_id uuid, p_coupon_id uuid)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare me uuid := public.nk_require_member(p_household_id);
begin
  if not exists (select 1 from public.free_month_coupons where id = p_coupon_id and household_id = p_household_id) then
    return json_build_object('ok', false, 'reason', 'NO_COUPON');
  end if;
  return public.nk_coupon_return(p_coupon_id, 'user_return', me, false);
end; $function$
;

-- [7] save_household_patch(p_household_id uuid, p_base_version bigint
CREATE OR REPLACE FUNCTION public.save_household_patch(p_household_id uuid, p_base_version bigint, p_name text, p_patch jsonb)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
end; $function$
;

-- [7] save_household_state(p_household_id uuid, p_base_version bigint
CREATE OR REPLACE FUNCTION public.save_household_state(p_household_id uuid, p_base_version bigint, p_name text, p_state jsonb)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
end; $function$
;

-- [7] save_push_subscription(p_household_id uuid, p_endpoint text, p_
CREATE OR REPLACE FUNCTION public.save_push_subscription(p_household_id uuid, p_endpoint text, p_p256dh text, p_auth text)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  me uuid := public.nk_require_member(p_household_id);
begin
  if coalesce(p_endpoint, '') !~ '^https://' or length(p_endpoint) > 1000
     or coalesce(p_p256dh, '') = '' or coalesce(p_auth, '') = '' then
    raise exception 'BAD_SUBSCRIPTION';
  end if;
  insert into public.push_subscriptions(endpoint, user_id, household_id, p256dh, auth)
  values (p_endpoint, me, p_household_id, p_p256dh, p_auth)
  on conflict (endpoint) do update
     set user_id = excluded.user_id, household_id = excluded.household_id,
         p256dh = excluded.p256dh, auth = excluded.auth, updated_at = now();
  return json_build_object('ok', true);
end; $function$
;

-- [7] store_coupon_failed(p_coupon_id uuid, p_reason text)
CREATE OR REPLACE FUNCTION public.store_coupon_failed(p_coupon_id uuid, p_reason text)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  return public.nk_coupon_return(p_coupon_id, coalesce(nullif(p_reason, ''), 'store_failed'), null, true);
end; $function$
;

-- [7] store_coupon_sent(p_coupon_id uuid, p_store text, p_offer_ref t
CREATE OR REPLACE FUNCTION public.store_coupon_sent(p_coupon_id uuid, p_store text, p_offer_ref text)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
end; $function$
;

-- [7] store_coupon_used(p_coupon_id uuid, p_transaction_id text)
CREATE OR REPLACE FUNCTION public.store_coupon_used(p_coupon_id uuid, p_transaction_id text)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
end; $function$
;

-- [7] store_set_subscription(p_household_id uuid, p_product_id text, 
CREATE OR REPLACE FUNCTION public.store_set_subscription(p_household_id uuid, p_product_id text, p_store text, p_environment text, p_period_type text, p_expires_at timestamp with time zone, p_will_renew boolean, p_billing_issue boolean, p_buyer_user_id uuid)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
end; $function$
;

-- [7] store_settle_coupons(p_event_id text, p_household_id uuid, p_ty
CREATE OR REPLACE FUNCTION public.store_settle_coupons(p_event_id text, p_household_id uuid, p_type text, p_period_type text, p_offer_code text, p_transaction_id text, p_purchased_at timestamp with time zone)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
end; $function$
;

-- [7] take_offer_code(p_household_id uuid, p_coupon_id uuid)
CREATE OR REPLACE FUNCTION public.take_offer_code(p_household_id uuid, p_coupon_id uuid)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
end; $function$
;

-- [7] unsend_promo_coupon(p_household_id uuid, p_coupon_id uuid)
CREATE OR REPLACE FUNCTION public.unsend_promo_coupon(p_household_id uuid, p_coupon_id uuid)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare me uuid := public.nk_require_member(p_household_id); n int;
begin
  update public.free_month_coupons
     set status = 'ready', sent_at = null, store = null, store_offer_ref = null
   where id = p_coupon_id and household_id = p_household_id and status = 'sent'
     and coalesce(store_offer_ref, '') like 'promo:%' and store_transaction_id is null;
  get diagnostics n = row_count;
  return json_build_object('ok', n > 0);
end; $function$
;

-- [7] use_ai_credit(p_household_id uuid, p_kind text)
CREATE OR REPLACE FUNCTION public.use_ai_credit(p_household_id uuid, p_kind text)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  lim int;
  cur int;
  m text := public.nk_period_key(p_household_id);
begin
  if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
  if not exists (select 1 from public.household_members
                  where household_id = p_household_id and user_id = auth.uid()) then
    raise exception 'NOT_A_MEMBER';
  end if;
  select monthly_limit into lim from public.ai_limits where kind = p_kind;
  if lim is null then raise exception 'UNKNOWN_KIND'; end if;
  if public.nk_household_unlimited(p_household_id) then lim := 1000000; end if;
 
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
    return json_build_object('ok', false, 'used', cur, 'limit', lim, 'left', 0,
                             'resets', to_char(public.nk_period_next(p_household_id), 'YYYY-MM-DD'));
  end if;
  return json_build_object('ok', true, 'used', cur, 'limit', lim, 'left', greatest(lim - cur, 0));
end; $function$
;

-- [9] households.nk_bump_state_version
CREATE TRIGGER nk_bump_state_version BEFORE UPDATE ON public.households FOR EACH ROW EXECUTE FUNCTION nk_bump_state_version();

-- [9] households.nk_set_household_creator
CREATE TRIGGER nk_set_household_creator BEFORE INSERT ON public.households FOR EACH ROW EXECUTE FUNCTION nk_set_household_creator();

-- [10] ai_limits
alter table public.ai_limits enable row level security;

-- [10] ai_requests
alter table public.ai_requests enable row level security;

-- [10] ai_unlimited
alter table public.ai_unlimited enable row level security;

-- [10] ai_unlimited_households
alter table public.ai_unlimited_households enable row level security;

-- [10] ai_usage
alter table public.ai_usage enable row level security;

-- [10] free_month_coupons
alter table public.free_month_coupons enable row level security;

-- [10] household_members
alter table public.household_members enable row level security;

-- [10] household_short_invites
alter table public.household_short_invites enable row level security;

-- [10] household_subscriptions
alter table public.household_subscriptions enable row level security;

-- [10] households
alter table public.households enable row level security;

-- [10] mission_steps
alter table public.mission_steps enable row level security;

-- [10] point_ledger
alter table public.point_ledger enable row level security;

-- [10] point_lot_uses
alter table public.point_lot_uses enable row level security;

-- [10] point_lots
alter table public.point_lots enable row level security;

-- [10] point_wallets
alter table public.point_wallets enable row level security;

-- [10] push_subscriptions
alter table public.push_subscriptions enable row level security;

-- [10] recipe_ingredients
alter table public.recipe_ingredients enable row level security;

-- [10] recipes_external
alter table public.recipes_external enable row level security;

-- [10] store_events
alter table public.store_events enable row level security;

-- [10] store_offer_codes
alter table public.store_offer_codes enable row level security;

-- [11] household_members.Users can view their own membership
create policy "Users can view their own membership" on public.household_members as PERMISSIVE for SELECT to authenticated using ((user_id = ( SELECT auth.uid() AS uid)));

-- [11] households.Members can update their household
create policy "Members can update their household" on public.households as PERMISSIVE for UPDATE to authenticated using ((EXISTS ( SELECT 1
   FROM household_members
  WHERE ((household_members.household_id = households.id) AND (household_members.user_id = ( SELECT auth.uid() AS uid)))))) with check ((EXISTS ( SELECT 1
   FROM household_members
  WHERE ((household_members.household_id = households.id) AND (household_members.user_id = ( SELECT auth.uid() AS uid))))));

-- [11] households.Members can view their household
create policy "Members can view their household" on public.households as PERMISSIVE for SELECT to authenticated using ((EXISTS ( SELECT 1
   FROM household_members
  WHERE ((household_members.household_id = households.id) AND (household_members.user_id = ( SELECT auth.uid() AS uid))))));

-- [11] recipe_ingredients.Read ingredients of published recipes
create policy "Read ingredients of published recipes" on public.recipe_ingredients as PERMISSIVE for SELECT to authenticated using ((EXISTS ( SELECT 1
   FROM recipes_external r
  WHERE ((r.id = recipe_ingredients.recipe_id) AND (r.is_published = true)))));

-- [11] recipes_external.authenticated users can read published recipes
create policy "authenticated users can read published recipes" on public.recipes_external as PERMISSIVE for SELECT to authenticated using ((is_published = true));

-- [11] recipes_external.공개 레시피는 누구나 읽기
create policy "공개 레시피는 누구나 읽기" on public.recipes_external as PERMISSIVE for SELECT to anon, authenticated using ((is_published = true));

-- [12] admin_adjust_points(p_household_id uuid, p_delta integer, p_mem
revoke execute on function public.admin_adjust_points(p_household_id uuid, p_delta integer, p_memo text) from anon;

-- [12] admin_adjust_points(p_household_id uuid, p_delta integer, p_mem
revoke execute on function public.admin_adjust_points(p_household_id uuid, p_delta integer, p_memo text) from public;

-- [12] admin_adjust_points(p_household_id uuid, p_delta integer, p_mem
revoke execute on function public.admin_adjust_points(p_household_id uuid, p_delta integer, p_memo text) from authenticated;

-- [12] admin_points_audit()
revoke execute on function public.admin_points_audit() from authenticated;

-- [12] admin_points_audit()
revoke execute on function public.admin_points_audit() from public;

-- [12] admin_points_audit()
revoke execute on function public.admin_points_audit() from anon;

-- [12] ai_credit_fail(p_request_id uuid, p_result jsonb)
revoke execute on function public.ai_credit_fail(p_request_id uuid, p_result jsonb) from anon;

-- [12] ai_credit_fail(p_request_id uuid, p_result jsonb)
revoke execute on function public.ai_credit_fail(p_request_id uuid, p_result jsonb) from public;

-- [12] ai_credit_finish(p_request_id uuid, p_result jsonb)
revoke execute on function public.ai_credit_finish(p_request_id uuid, p_result jsonb) from anon;

-- [12] ai_credit_finish(p_request_id uuid, p_result jsonb)
revoke execute on function public.ai_credit_finish(p_request_id uuid, p_result jsonb) from public;

-- [12] ai_credit_start(p_household_id uuid, p_kind text, p_request_id 
revoke execute on function public.ai_credit_start(p_household_id uuid, p_kind text, p_request_id uuid) from public;

-- [12] ai_credit_start(p_household_id uuid, p_kind text, p_request_id 
revoke execute on function public.ai_credit_start(p_household_id uuid, p_kind text, p_request_id uuid) from anon;

-- [12] ai_credit_stop(p_request_id uuid, p_household_id uuid, p_kind t
revoke execute on function public.ai_credit_stop(p_request_id uuid, p_household_id uuid, p_kind text) from public;

-- [12] ai_credit_stop(p_request_id uuid, p_household_id uuid, p_kind t
revoke execute on function public.ai_credit_stop(p_request_id uuid, p_household_id uuid, p_kind text) from anon;

-- [12] ai_request_result(p_request_id uuid)
revoke execute on function public.ai_request_result(p_request_id uuid) from anon;

-- [12] ai_request_result(p_request_id uuid)
revoke execute on function public.ai_request_result(p_request_id uuid) from public;

-- [12] claim_free_month(p_household_id uuid, p_request_id uuid)
revoke execute on function public.claim_free_month(p_household_id uuid, p_request_id uuid) from anon;

-- [12] claim_free_month(p_household_id uuid, p_request_id uuid)
revoke execute on function public.claim_free_month(p_household_id uuid, p_request_id uuid) from public;

-- [12] create_fridge(p_name text)
revoke execute on function public.create_fridge(p_name text) from anon;

-- [12] create_fridge(p_name text)
revoke execute on function public.create_fridge(p_name text) from public;

-- [12] create_household(p_name text, p_state jsonb)
revoke execute on function public.create_household(p_name text, p_state jsonb) from anon;

-- [12] create_household(p_name text, p_state jsonb)
revoke execute on function public.create_household(p_name text, p_state jsonb) from public;

-- [12] create_invite(p_household_id uuid)
revoke execute on function public.create_invite(p_household_id uuid) from public;

-- [12] create_invite(p_household_id uuid)
revoke execute on function public.create_invite(p_household_id uuid) from anon;

-- [12] delete_my_account()
revoke execute on function public.delete_my_account() from public;

-- [12] delete_my_account()
revoke execute on function public.delete_my_account() from anon;

-- [12] delete_push_subscription(p_endpoint text)
revoke execute on function public.delete_push_subscription(p_endpoint text) from anon;

-- [12] delete_push_subscription(p_endpoint text)
revoke execute on function public.delete_push_subscription(p_endpoint text) from public;

-- [12] fridge_members(p_household_id uuid)
revoke execute on function public.fridge_members(p_household_id uuid) from public;

-- [12] fridge_members(p_household_id uuid)
revoke execute on function public.fridge_members(p_household_id uuid) from anon;

-- [12] get_ai_credits(p_household_id uuid)
revoke execute on function public.get_ai_credits(p_household_id uuid) from public;

-- [12] get_ai_credits(p_household_id uuid)
revoke execute on function public.get_ai_credits(p_household_id uuid) from anon;

-- [12] get_coupon_store(p_household_id uuid)
revoke execute on function public.get_coupon_store(p_household_id uuid) from anon;

-- [12] get_coupon_store(p_household_id uuid)
revoke execute on function public.get_coupon_store(p_household_id uuid) from public;

-- [12] get_point_history(p_household_id uuid, p_limit integer, p_befor
revoke execute on function public.get_point_history(p_household_id uuid, p_limit integer, p_before_id bigint) from public;

-- [12] get_point_history(p_household_id uuid, p_limit integer, p_befor
revoke execute on function public.get_point_history(p_household_id uuid, p_limit integer, p_before_id bigint) from anon;

-- [12] get_points(p_household_id uuid)
revoke execute on function public.get_points(p_household_id uuid) from anon;

-- [12] get_points(p_household_id uuid)
revoke execute on function public.get_points(p_household_id uuid) from public;

-- [12] get_subscription(p_household_id uuid)
revoke execute on function public.get_subscription(p_household_id uuid) from anon;

-- [12] get_subscription(p_household_id uuid)
revoke execute on function public.get_subscription(p_household_id uuid) from public;

-- [12] join_household(p_invite_code text)
revoke execute on function public.join_household(p_invite_code text) from public;

-- [12] join_household(p_invite_code text)
revoke execute on function public.join_household(p_invite_code text) from anon;

-- [12] join_with_invite(p_code text)
revoke execute on function public.join_with_invite(p_code text) from anon;

-- [12] join_with_invite(p_code text)
revoke execute on function public.join_with_invite(p_code text) from public;

-- [12] leave_fridge(p_household_id uuid)
revoke execute on function public.leave_fridge(p_household_id uuid) from anon;

-- [12] leave_fridge(p_household_id uuid)
revoke execute on function public.leave_fridge(p_household_id uuid) from public;

-- [12] mark_coupon_promo_sent(p_household_id uuid, p_coupon_id uuid, p
revoke execute on function public.mark_coupon_promo_sent(p_household_id uuid, p_coupon_id uuid, p_store text) from public;

-- [12] mark_coupon_promo_sent(p_household_id uuid, p_coupon_id uuid, p
revoke execute on function public.mark_coupon_promo_sent(p_household_id uuid, p_coupon_id uuid, p_store text) from anon;

-- [12] my_fridges()
revoke execute on function public.my_fridges() from public;

-- [12] my_fridges()
revoke execute on function public.my_fridges() from anon;

-- [12] nk_coupon_return(p_coupon_id uuid, p_reason text, p_user uuid, 
revoke execute on function public.nk_coupon_return(p_coupon_id uuid, p_reason text, p_user uuid, p_allow_sent boolean) from authenticated;

-- [12] nk_coupon_return(p_coupon_id uuid, p_reason text, p_user uuid, 
revoke execute on function public.nk_coupon_return(p_coupon_id uuid, p_reason text, p_user uuid, p_allow_sent boolean) from anon;

-- [12] nk_coupon_return(p_coupon_id uuid, p_reason text, p_user uuid, 
revoke execute on function public.nk_coupon_return(p_coupon_id uuid, p_reason text, p_user uuid, p_allow_sent boolean) from public;

-- [12] nk_expire_points(p_household_id uuid)
revoke execute on function public.nk_expire_points(p_household_id uuid) from authenticated;

-- [12] nk_expire_points(p_household_id uuid)
revoke execute on function public.nk_expire_points(p_household_id uuid) from anon;

-- [12] nk_expire_points(p_household_id uuid)
revoke execute on function public.nk_expire_points(p_household_id uuid) from public;

-- [12] nk_first_member(p_household_id uuid, p_except uuid)
revoke execute on function public.nk_first_member(p_household_id uuid, p_except uuid) from authenticated;

-- [12] nk_first_member(p_household_id uuid, p_except uuid)
revoke execute on function public.nk_first_member(p_household_id uuid, p_except uuid) from public;

-- [12] nk_first_member(p_household_id uuid, p_except uuid)
revoke execute on function public.nk_first_member(p_household_id uuid, p_except uuid) from anon;

-- [12] nk_fridge_owner(p_household_id uuid)
revoke execute on function public.nk_fridge_owner(p_household_id uuid) from anon;

-- [12] nk_fridge_owner(p_household_id uuid)
revoke execute on function public.nk_fridge_owner(p_household_id uuid) from authenticated;

-- [12] nk_fridge_owner(p_household_id uuid)
revoke execute on function public.nk_fridge_owner(p_household_id uuid) from public;

-- [12] nk_household_subscribed(p_household_id uuid)
revoke execute on function public.nk_household_subscribed(p_household_id uuid) from authenticated;

-- [12] nk_household_subscribed(p_household_id uuid)
revoke execute on function public.nk_household_subscribed(p_household_id uuid) from public;

-- [12] nk_household_subscribed(p_household_id uuid)
revoke execute on function public.nk_household_subscribed(p_household_id uuid) from anon;

-- [12] nk_household_unlimited(p_household_id uuid)
revoke execute on function public.nk_household_unlimited(p_household_id uuid) from public;

-- [12] nk_household_unlimited(p_household_id uuid)
revoke execute on function public.nk_household_unlimited(p_household_id uuid) from authenticated;

-- [12] nk_household_unlimited(p_household_id uuid)
revoke execute on function public.nk_household_unlimited(p_household_id uuid) from anon;

-- [12] nk_lock_wallet(p_household_id uuid)
revoke execute on function public.nk_lock_wallet(p_household_id uuid) from authenticated;

-- [12] nk_lock_wallet(p_household_id uuid)
revoke execute on function public.nk_lock_wallet(p_household_id uuid) from anon;

-- [12] nk_lock_wallet(p_household_id uuid)
revoke execute on function public.nk_lock_wallet(p_household_id uuid) from public;

-- [12] nk_period_key(p_household_id uuid)
revoke execute on function public.nk_period_key(p_household_id uuid) from anon;

-- [12] nk_period_key(p_household_id uuid)
revoke execute on function public.nk_period_key(p_household_id uuid) from public;

-- [12] nk_period_key(p_household_id uuid)
revoke execute on function public.nk_period_key(p_household_id uuid) from authenticated;

-- [12] nk_period_next(p_household_id uuid)
revoke execute on function public.nk_period_next(p_household_id uuid) from anon;

-- [12] nk_period_next(p_household_id uuid)
revoke execute on function public.nk_period_next(p_household_id uuid) from authenticated;

-- [12] nk_period_next(p_household_id uuid)
revoke execute on function public.nk_period_next(p_household_id uuid) from public;

-- [12] nk_period_start(p_household_id uuid)
revoke execute on function public.nk_period_start(p_household_id uuid) from authenticated;

-- [12] nk_period_start(p_household_id uuid)
revoke execute on function public.nk_period_start(p_household_id uuid) from public;

-- [12] nk_period_start(p_household_id uuid)
revoke execute on function public.nk_period_start(p_household_id uuid) from anon;

-- [12] nk_points_move(p_household_id uuid, p_delta integer, p_kind tex
revoke execute on function public.nk_points_move(p_household_id uuid, p_delta integer, p_kind text, p_day date, p_coupon_id uuid, p_user uuid, p_memo text) from public;

-- [12] nk_points_move(p_household_id uuid, p_delta integer, p_kind tex
revoke execute on function public.nk_points_move(p_household_id uuid, p_delta integer, p_kind text, p_day date, p_coupon_id uuid, p_user uuid, p_memo text) from anon;

-- [12] nk_points_move(p_household_id uuid, p_delta integer, p_kind tex
revoke execute on function public.nk_points_move(p_household_id uuid, p_delta integer, p_kind text, p_day date, p_coupon_id uuid, p_user uuid, p_memo text) from authenticated;

-- [12] nk_random_code()
revoke execute on function public.nk_random_code() from public;

-- [12] nk_random_code()
revoke execute on function public.nk_random_code() from anon;

-- [12] nk_random_code()
revoke execute on function public.nk_random_code() from authenticated;

-- [12] nk_require_member(p_household_id uuid)
revoke execute on function public.nk_require_member(p_household_id uuid) from authenticated;

-- [12] nk_require_member(p_household_id uuid)
revoke execute on function public.nk_require_member(p_household_id uuid) from public;

-- [12] nk_require_member(p_household_id uuid)
revoke execute on function public.nk_require_member(p_household_id uuid) from anon;

-- [12] peek_invite(p_code text)
revoke execute on function public.peek_invite(p_code text) from public;

-- [12] push_targets(p_kind text)
revoke execute on function public.push_targets(p_kind text) from authenticated;

-- [12] push_targets(p_kind text)
revoke execute on function public.push_targets(p_kind text) from anon;

-- [12] push_targets(p_kind text)
revoke execute on function public.push_targets(p_kind text) from public;

-- [12] record_mission_step(p_household_id uuid, p_step text, p_day dat
revoke execute on function public.record_mission_step(p_household_id uuid, p_step text, p_day date) from public;

-- [12] record_mission_step(p_household_id uuid, p_step text, p_day dat
revoke execute on function public.record_mission_step(p_household_id uuid, p_step text, p_day date) from anon;

-- [12] refund_ai_credit(p_household_id uuid, p_kind text)
revoke execute on function public.refund_ai_credit(p_household_id uuid, p_kind text) from public;

-- [12] refund_ai_credit(p_household_id uuid, p_kind text)
revoke execute on function public.refund_ai_credit(p_household_id uuid, p_kind text) from anon;

-- [12] refund_ai_credit(p_household_id uuid, p_kind text)
revoke execute on function public.refund_ai_credit(p_household_id uuid, p_kind text) from authenticated;

-- [12] remove_fridge_member(p_household_id uuid, p_user_id uuid)
revoke execute on function public.remove_fridge_member(p_household_id uuid, p_user_id uuid) from anon;

-- [12] remove_fridge_member(p_household_id uuid, p_user_id uuid)
revoke execute on function public.remove_fridge_member(p_household_id uuid, p_user_id uuid) from public;

-- [12] return_code_coupon(p_household_id uuid, p_coupon_id uuid)
revoke execute on function public.return_code_coupon(p_household_id uuid, p_coupon_id uuid) from public;

-- [12] return_code_coupon(p_household_id uuid, p_coupon_id uuid)
revoke execute on function public.return_code_coupon(p_household_id uuid, p_coupon_id uuid) from anon;

-- [12] return_free_month(p_household_id uuid, p_coupon_id uuid)
revoke execute on function public.return_free_month(p_household_id uuid, p_coupon_id uuid) from anon;

-- [12] return_free_month(p_household_id uuid, p_coupon_id uuid)
revoke execute on function public.return_free_month(p_household_id uuid, p_coupon_id uuid) from public;

-- [12] save_household_patch(p_household_id uuid, p_base_version bigint
revoke execute on function public.save_household_patch(p_household_id uuid, p_base_version bigint, p_name text, p_patch jsonb) from anon;

-- [12] save_household_patch(p_household_id uuid, p_base_version bigint
revoke execute on function public.save_household_patch(p_household_id uuid, p_base_version bigint, p_name text, p_patch jsonb) from public;

-- [12] save_household_state(p_household_id uuid, p_base_version bigint
revoke execute on function public.save_household_state(p_household_id uuid, p_base_version bigint, p_name text, p_state jsonb) from anon;

-- [12] save_household_state(p_household_id uuid, p_base_version bigint
revoke execute on function public.save_household_state(p_household_id uuid, p_base_version bigint, p_name text, p_state jsonb) from public;

-- [12] save_push_subscription(p_household_id uuid, p_endpoint text, p_
revoke execute on function public.save_push_subscription(p_household_id uuid, p_endpoint text, p_p256dh text, p_auth text) from public;

-- [12] save_push_subscription(p_household_id uuid, p_endpoint text, p_
revoke execute on function public.save_push_subscription(p_household_id uuid, p_endpoint text, p_p256dh text, p_auth text) from anon;

-- [12] store_coupon_failed(p_coupon_id uuid, p_reason text)
revoke execute on function public.store_coupon_failed(p_coupon_id uuid, p_reason text) from anon;

-- [12] store_coupon_failed(p_coupon_id uuid, p_reason text)
revoke execute on function public.store_coupon_failed(p_coupon_id uuid, p_reason text) from authenticated;

-- [12] store_coupon_failed(p_coupon_id uuid, p_reason text)
revoke execute on function public.store_coupon_failed(p_coupon_id uuid, p_reason text) from public;

-- [12] store_coupon_sent(p_coupon_id uuid, p_store text, p_offer_ref t
revoke execute on function public.store_coupon_sent(p_coupon_id uuid, p_store text, p_offer_ref text) from anon;

-- [12] store_coupon_sent(p_coupon_id uuid, p_store text, p_offer_ref t
revoke execute on function public.store_coupon_sent(p_coupon_id uuid, p_store text, p_offer_ref text) from public;

-- [12] store_coupon_sent(p_coupon_id uuid, p_store text, p_offer_ref t
revoke execute on function public.store_coupon_sent(p_coupon_id uuid, p_store text, p_offer_ref text) from authenticated;

-- [12] store_coupon_used(p_coupon_id uuid, p_transaction_id text)
revoke execute on function public.store_coupon_used(p_coupon_id uuid, p_transaction_id text) from authenticated;

-- [12] store_coupon_used(p_coupon_id uuid, p_transaction_id text)
revoke execute on function public.store_coupon_used(p_coupon_id uuid, p_transaction_id text) from public;

-- [12] store_coupon_used(p_coupon_id uuid, p_transaction_id text)
revoke execute on function public.store_coupon_used(p_coupon_id uuid, p_transaction_id text) from anon;

-- [12] store_set_subscription(p_household_id uuid, p_product_id text, 
revoke execute on function public.store_set_subscription(p_household_id uuid, p_product_id text, p_store text, p_environment text, p_period_type text, p_expires_at timestamp with time zone, p_will_renew boolean, p_billing_issue boolean, p_buyer_user_id uuid) from authenticated;

-- [12] store_set_subscription(p_household_id uuid, p_product_id text, 
revoke execute on function public.store_set_subscription(p_household_id uuid, p_product_id text, p_store text, p_environment text, p_period_type text, p_expires_at timestamp with time zone, p_will_renew boolean, p_billing_issue boolean, p_buyer_user_id uuid) from public;

-- [12] store_set_subscription(p_household_id uuid, p_product_id text, 
revoke execute on function public.store_set_subscription(p_household_id uuid, p_product_id text, p_store text, p_environment text, p_period_type text, p_expires_at timestamp with time zone, p_will_renew boolean, p_billing_issue boolean, p_buyer_user_id uuid) from anon;

-- [12] store_settle_coupons(p_event_id text, p_household_id uuid, p_ty
revoke execute on function public.store_settle_coupons(p_event_id text, p_household_id uuid, p_type text, p_period_type text, p_offer_code text, p_transaction_id text, p_purchased_at timestamp with time zone) from anon;

-- [12] store_settle_coupons(p_event_id text, p_household_id uuid, p_ty
revoke execute on function public.store_settle_coupons(p_event_id text, p_household_id uuid, p_type text, p_period_type text, p_offer_code text, p_transaction_id text, p_purchased_at timestamp with time zone) from authenticated;

-- [12] store_settle_coupons(p_event_id text, p_household_id uuid, p_ty
revoke execute on function public.store_settle_coupons(p_event_id text, p_household_id uuid, p_type text, p_period_type text, p_offer_code text, p_transaction_id text, p_purchased_at timestamp with time zone) from public;

-- [12] take_offer_code(p_household_id uuid, p_coupon_id uuid)
revoke execute on function public.take_offer_code(p_household_id uuid, p_coupon_id uuid) from anon;

-- [12] take_offer_code(p_household_id uuid, p_coupon_id uuid)
revoke execute on function public.take_offer_code(p_household_id uuid, p_coupon_id uuid) from public;

-- [12] unsend_promo_coupon(p_household_id uuid, p_coupon_id uuid)
revoke execute on function public.unsend_promo_coupon(p_household_id uuid, p_coupon_id uuid) from anon;

-- [12] unsend_promo_coupon(p_household_id uuid, p_coupon_id uuid)
revoke execute on function public.unsend_promo_coupon(p_household_id uuid, p_coupon_id uuid) from public;

-- [12] use_ai_credit(p_household_id uuid, p_kind text)
revoke execute on function public.use_ai_credit(p_household_id uuid, p_kind text) from anon;

-- [12] use_ai_credit(p_household_id uuid, p_kind text)
revoke execute on function public.use_ai_credit(p_household_id uuid, p_kind text) from public;

-- [13] ai_limits:anon:delete
revoke delete on table public.ai_limits from anon;

-- [13] ai_limits:anon:insert
revoke insert on table public.ai_limits from anon;

-- [13] ai_limits:anon:select
revoke select on table public.ai_limits from anon;

-- [13] ai_limits:anon:update
revoke update on table public.ai_limits from anon;

-- [13] ai_limits:authenticated:delete
revoke delete on table public.ai_limits from authenticated;

-- [13] ai_limits:authenticated:insert
revoke insert on table public.ai_limits from authenticated;

-- [13] ai_limits:authenticated:select
revoke select on table public.ai_limits from authenticated;

-- [13] ai_limits:authenticated:update
revoke update on table public.ai_limits from authenticated;

-- [13] ai_requests:anon:delete
revoke delete on table public.ai_requests from anon;

-- [13] ai_requests:anon:insert
revoke insert on table public.ai_requests from anon;

-- [13] ai_requests:anon:select
revoke select on table public.ai_requests from anon;

-- [13] ai_requests:anon:update
revoke update on table public.ai_requests from anon;

-- [13] ai_requests:authenticated:delete
revoke delete on table public.ai_requests from authenticated;

-- [13] ai_requests:authenticated:insert
revoke insert on table public.ai_requests from authenticated;

-- [13] ai_requests:authenticated:select
revoke select on table public.ai_requests from authenticated;

-- [13] ai_requests:authenticated:update
revoke update on table public.ai_requests from authenticated;

-- [13] ai_unlimited_households:anon:delete
revoke delete on table public.ai_unlimited_households from anon;

-- [13] ai_unlimited_households:anon:insert
revoke insert on table public.ai_unlimited_households from anon;

-- [13] ai_unlimited_households:anon:select
revoke select on table public.ai_unlimited_households from anon;

-- [13] ai_unlimited_households:anon:update
revoke update on table public.ai_unlimited_households from anon;

-- [13] ai_unlimited_households:authenticated:delete
revoke delete on table public.ai_unlimited_households from authenticated;

-- [13] ai_unlimited_households:authenticated:insert
revoke insert on table public.ai_unlimited_households from authenticated;

-- [13] ai_unlimited_households:authenticated:select
revoke select on table public.ai_unlimited_households from authenticated;

-- [13] ai_unlimited_households:authenticated:update
revoke update on table public.ai_unlimited_households from authenticated;

-- [13] ai_unlimited:anon:delete
revoke delete on table public.ai_unlimited from anon;

-- [13] ai_unlimited:anon:insert
revoke insert on table public.ai_unlimited from anon;

-- [13] ai_unlimited:anon:select
revoke select on table public.ai_unlimited from anon;

-- [13] ai_unlimited:anon:update
revoke update on table public.ai_unlimited from anon;

-- [13] ai_unlimited:authenticated:delete
revoke delete on table public.ai_unlimited from authenticated;

-- [13] ai_unlimited:authenticated:insert
revoke insert on table public.ai_unlimited from authenticated;

-- [13] ai_unlimited:authenticated:select
revoke select on table public.ai_unlimited from authenticated;

-- [13] ai_unlimited:authenticated:update
revoke update on table public.ai_unlimited from authenticated;

-- [13] ai_usage:anon:delete
revoke delete on table public.ai_usage from anon;

-- [13] ai_usage:anon:insert
revoke insert on table public.ai_usage from anon;

-- [13] ai_usage:anon:select
revoke select on table public.ai_usage from anon;

-- [13] ai_usage:anon:update
revoke update on table public.ai_usage from anon;

-- [13] ai_usage:authenticated:delete
revoke delete on table public.ai_usage from authenticated;

-- [13] ai_usage:authenticated:insert
revoke insert on table public.ai_usage from authenticated;

-- [13] ai_usage:authenticated:select
revoke select on table public.ai_usage from authenticated;

-- [13] ai_usage:authenticated:update
revoke update on table public.ai_usage from authenticated;

-- [13] free_month_coupons:anon:delete
revoke delete on table public.free_month_coupons from anon;

-- [13] free_month_coupons:anon:insert
revoke insert on table public.free_month_coupons from anon;

-- [13] free_month_coupons:anon:select
revoke select on table public.free_month_coupons from anon;

-- [13] free_month_coupons:anon:update
revoke update on table public.free_month_coupons from anon;

-- [13] free_month_coupons:authenticated:delete
revoke delete on table public.free_month_coupons from authenticated;

-- [13] free_month_coupons:authenticated:insert
revoke insert on table public.free_month_coupons from authenticated;

-- [13] free_month_coupons:authenticated:select
revoke select on table public.free_month_coupons from authenticated;

-- [13] free_month_coupons:authenticated:update
revoke update on table public.free_month_coupons from authenticated;

-- [13] household_members:anon:delete
revoke delete on table public.household_members from anon;

-- [13] household_members:anon:insert
revoke insert on table public.household_members from anon;

-- [13] household_members:anon:select
revoke select on table public.household_members from anon;

-- [13] household_members:anon:update
revoke update on table public.household_members from anon;

-- [13] household_members:authenticated:delete
revoke delete on table public.household_members from authenticated;

-- [13] household_members:authenticated:insert
revoke insert on table public.household_members from authenticated;

-- [13] household_members:authenticated:update
revoke update on table public.household_members from authenticated;

-- [13] household_short_invites:anon:delete
revoke delete on table public.household_short_invites from anon;

-- [13] household_short_invites:anon:insert
revoke insert on table public.household_short_invites from anon;

-- [13] household_short_invites:anon:select
revoke select on table public.household_short_invites from anon;

-- [13] household_short_invites:anon:update
revoke update on table public.household_short_invites from anon;

-- [13] household_short_invites:authenticated:delete
revoke delete on table public.household_short_invites from authenticated;

-- [13] household_short_invites:authenticated:insert
revoke insert on table public.household_short_invites from authenticated;

-- [13] household_short_invites:authenticated:select
revoke select on table public.household_short_invites from authenticated;

-- [13] household_short_invites:authenticated:update
revoke update on table public.household_short_invites from authenticated;

-- [13] household_subscriptions:anon:delete
revoke delete on table public.household_subscriptions from anon;

-- [13] household_subscriptions:anon:insert
revoke insert on table public.household_subscriptions from anon;

-- [13] household_subscriptions:anon:select
revoke select on table public.household_subscriptions from anon;

-- [13] household_subscriptions:anon:update
revoke update on table public.household_subscriptions from anon;

-- [13] household_subscriptions:authenticated:delete
revoke delete on table public.household_subscriptions from authenticated;

-- [13] household_subscriptions:authenticated:insert
revoke insert on table public.household_subscriptions from authenticated;

-- [13] household_subscriptions:authenticated:select
revoke select on table public.household_subscriptions from authenticated;

-- [13] household_subscriptions:authenticated:update
revoke update on table public.household_subscriptions from authenticated;

-- [13] households:anon:delete
revoke delete on table public.households from anon;

-- [13] households:anon:insert
revoke insert on table public.households from anon;

-- [13] households:anon:select
revoke select on table public.households from anon;

-- [13] households:anon:update
revoke update on table public.households from anon;

-- [13] households:authenticated:delete
revoke delete on table public.households from authenticated;

-- [13] households:authenticated:insert
revoke insert on table public.households from authenticated;

-- [13] households:authenticated:update
revoke update on table public.households from authenticated;

-- [13] mission_steps:anon:delete
revoke delete on table public.mission_steps from anon;

-- [13] mission_steps:anon:insert
revoke insert on table public.mission_steps from anon;

-- [13] mission_steps:anon:select
revoke select on table public.mission_steps from anon;

-- [13] mission_steps:anon:update
revoke update on table public.mission_steps from anon;

-- [13] mission_steps:authenticated:delete
revoke delete on table public.mission_steps from authenticated;

-- [13] mission_steps:authenticated:insert
revoke insert on table public.mission_steps from authenticated;

-- [13] mission_steps:authenticated:select
revoke select on table public.mission_steps from authenticated;

-- [13] mission_steps:authenticated:update
revoke update on table public.mission_steps from authenticated;

-- [13] point_ledger:anon:delete
revoke delete on table public.point_ledger from anon;

-- [13] point_ledger:anon:insert
revoke insert on table public.point_ledger from anon;

-- [13] point_ledger:anon:select
revoke select on table public.point_ledger from anon;

-- [13] point_ledger:anon:update
revoke update on table public.point_ledger from anon;

-- [13] point_ledger:authenticated:delete
revoke delete on table public.point_ledger from authenticated;

-- [13] point_ledger:authenticated:insert
revoke insert on table public.point_ledger from authenticated;

-- [13] point_ledger:authenticated:select
revoke select on table public.point_ledger from authenticated;

-- [13] point_ledger:authenticated:update
revoke update on table public.point_ledger from authenticated;

-- [13] point_lot_uses:anon:delete
revoke delete on table public.point_lot_uses from anon;

-- [13] point_lot_uses:anon:insert
revoke insert on table public.point_lot_uses from anon;

-- [13] point_lot_uses:anon:select
revoke select on table public.point_lot_uses from anon;

-- [13] point_lot_uses:anon:update
revoke update on table public.point_lot_uses from anon;

-- [13] point_lot_uses:authenticated:delete
revoke delete on table public.point_lot_uses from authenticated;

-- [13] point_lot_uses:authenticated:insert
revoke insert on table public.point_lot_uses from authenticated;

-- [13] point_lot_uses:authenticated:select
revoke select on table public.point_lot_uses from authenticated;

-- [13] point_lot_uses:authenticated:update
revoke update on table public.point_lot_uses from authenticated;

-- [13] point_lots:anon:delete
revoke delete on table public.point_lots from anon;

-- [13] point_lots:anon:insert
revoke insert on table public.point_lots from anon;

-- [13] point_lots:anon:select
revoke select on table public.point_lots from anon;

-- [13] point_lots:anon:update
revoke update on table public.point_lots from anon;

-- [13] point_lots:authenticated:delete
revoke delete on table public.point_lots from authenticated;

-- [13] point_lots:authenticated:insert
revoke insert on table public.point_lots from authenticated;

-- [13] point_lots:authenticated:select
revoke select on table public.point_lots from authenticated;

-- [13] point_lots:authenticated:update
revoke update on table public.point_lots from authenticated;

-- [13] point_wallets:anon:delete
revoke delete on table public.point_wallets from anon;

-- [13] point_wallets:anon:insert
revoke insert on table public.point_wallets from anon;

-- [13] point_wallets:anon:select
revoke select on table public.point_wallets from anon;

-- [13] point_wallets:anon:update
revoke update on table public.point_wallets from anon;

-- [13] point_wallets:authenticated:delete
revoke delete on table public.point_wallets from authenticated;

-- [13] point_wallets:authenticated:insert
revoke insert on table public.point_wallets from authenticated;

-- [13] point_wallets:authenticated:select
revoke select on table public.point_wallets from authenticated;

-- [13] point_wallets:authenticated:update
revoke update on table public.point_wallets from authenticated;

-- [13] push_subscriptions:anon:delete
revoke delete on table public.push_subscriptions from anon;

-- [13] push_subscriptions:anon:insert
revoke insert on table public.push_subscriptions from anon;

-- [13] push_subscriptions:anon:select
revoke select on table public.push_subscriptions from anon;

-- [13] push_subscriptions:anon:update
revoke update on table public.push_subscriptions from anon;

-- [13] push_subscriptions:authenticated:delete
revoke delete on table public.push_subscriptions from authenticated;

-- [13] push_subscriptions:authenticated:insert
revoke insert on table public.push_subscriptions from authenticated;

-- [13] push_subscriptions:authenticated:select
revoke select on table public.push_subscriptions from authenticated;

-- [13] push_subscriptions:authenticated:update
revoke update on table public.push_subscriptions from authenticated;

-- [13] recipe_ingredients:anon:delete
revoke delete on table public.recipe_ingredients from anon;

-- [13] recipe_ingredients:anon:insert
revoke insert on table public.recipe_ingredients from anon;

-- [13] recipe_ingredients:anon:select
revoke select on table public.recipe_ingredients from anon;

-- [13] recipe_ingredients:anon:update
revoke update on table public.recipe_ingredients from anon;

-- [13] recipe_ingredients:authenticated:delete
revoke delete on table public.recipe_ingredients from authenticated;

-- [13] recipe_ingredients:authenticated:insert
revoke insert on table public.recipe_ingredients from authenticated;

-- [13] recipe_ingredients:authenticated:select
revoke select on table public.recipe_ingredients from authenticated;

-- [13] recipe_ingredients:authenticated:update
revoke update on table public.recipe_ingredients from authenticated;

-- [13] recipes_external:anon:delete
revoke delete on table public.recipes_external from anon;

-- [13] recipes_external:anon:insert
revoke insert on table public.recipes_external from anon;

-- [13] recipes_external:anon:update
revoke update on table public.recipes_external from anon;

-- [13] recipes_external:authenticated:delete
revoke delete on table public.recipes_external from authenticated;

-- [13] recipes_external:authenticated:insert
revoke insert on table public.recipes_external from authenticated;

-- [13] recipes_external:authenticated:update
revoke update on table public.recipes_external from authenticated;

-- [13] store_events:anon:delete
revoke delete on table public.store_events from anon;

-- [13] store_events:anon:insert
revoke insert on table public.store_events from anon;

-- [13] store_events:anon:select
revoke select on table public.store_events from anon;

-- [13] store_events:anon:update
revoke update on table public.store_events from anon;

-- [13] store_events:authenticated:delete
revoke delete on table public.store_events from authenticated;

-- [13] store_events:authenticated:insert
revoke insert on table public.store_events from authenticated;

-- [13] store_events:authenticated:select
revoke select on table public.store_events from authenticated;

-- [13] store_events:authenticated:update
revoke update on table public.store_events from authenticated;

-- [13] store_offer_codes:anon:delete
revoke delete on table public.store_offer_codes from anon;

-- [13] store_offer_codes:anon:insert
revoke insert on table public.store_offer_codes from anon;

-- [13] store_offer_codes:anon:select
revoke select on table public.store_offer_codes from anon;

-- [13] store_offer_codes:anon:update
revoke update on table public.store_offer_codes from anon;

-- [13] store_offer_codes:authenticated:delete
revoke delete on table public.store_offer_codes from authenticated;

-- [13] store_offer_codes:authenticated:insert
revoke insert on table public.store_offer_codes from authenticated;

-- [13] store_offer_codes:authenticated:select
revoke select on table public.store_offer_codes from authenticated;

-- [13] store_offer_codes:authenticated:update
revoke update on table public.store_offer_codes from authenticated;

-- [14] households
alter publication supabase_realtime add table public.households;
