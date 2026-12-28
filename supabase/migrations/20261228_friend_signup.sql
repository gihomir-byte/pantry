-- 냉큼: 친구가 가입만 해도 둘 다 1,000P (2026-12-28 사용자 결정: "허들이 너무 높으면 안돼")
-- Supabase 대시보드 > SQL Editor 에 이 파일 전체를 붙여 넣고 Run 하면 돼요. 여러 번 실행해도 괜찮아요.
-- 친구 초대 SQL(20261226_friend_invite.sql)을 실행한 뒤에 실행해요. 그 파일을 다시 실행하면 7일 규칙으로 돌아가니, 이 파일도 다시 실행해요.
--
-- 바뀌는 것: 미션을 7일 해야 주던 것을, 처음 가입해 새 냉장고가 생기면 바로 줘요.
-- 그대로인 것: 처음 가입한 사람만, 한 사람은 한 번만, 추천한 냉장고는 한 달에 3명까지.

-- 필요한 미션 날수: 0일. claim_friend_invite 가 초대를 적은 바로 뒤에 nk_friend_settle 로 포인트를 줘요.
create or replace function public.nk_friend_days() returns int language sql immutable as $$ select 0 $$;

-- 미션을 할 때마다 7일을 채웠는지 보던 것은 이제 필요 없어요
drop trigger if exists nk_friend_on_mission on public.point_ledger;
drop function if exists public.nk_friend_on_mission();

-- 초대 받기: 포인트를 정말 줬는지(paid)도 알려 줘요. 인터넷이 끊겨 같은 요청이 다시 와도 '받았다'고 답해요.
create or replace function public.claim_friend_invite(p_household_id uuid, p_code text)
returns json language plpgsql security definer set search_path = public as $$
declare
  me uuid := public.nk_require_member(p_household_id);
  c public.friend_codes;
  mine public.friend_invites;
  why text;
  new_id uuid;
begin
  select * into c from public.friend_codes
   where code = upper(regexp_replace(coalesce(p_code, ''), '[^A-Za-z0-9]', '', 'g'));
  if c.code is null or not exists (select 1 from public.household_members
                                    where household_id = c.household_id and user_id = c.user_id) then
    return json_build_object('ok', false, 'reason', 'INVALID');
  end if;
  if c.user_id = me or public.nk_friend_shared(c.household_id, p_household_id) then
    return json_build_object('ok', false, 'reason', 'SELF');
  end if;
  -- 이미 이 초대로 시작했으면 그대로 됐다고 알려요 (인터넷이 느려 같은 요청이 두 번 온 경우).
  -- 시작한 냉장고를 지우고 새로 만들었으면 새 냉장고로 이어 줘요.
  select * into mine from public.friend_invites where friend_user_id = me for update;
  if mine.inviter_household_id = c.household_id
     and (mine.friend_household_id = p_household_id
          or (mine.done_at is null and mine.friend_household_id is null
              and exists (select 1 from public.households where id = p_household_id and created_by = me and created_at >= mine.created_at)
              and not exists (select 1 from public.friend_invites where friend_household_id = p_household_id))) then
    update public.friend_invites set friend_household_id = p_household_id where id = mine.id;
    perform public.nk_friend_settle(p_household_id);
    select * into mine from public.friend_invites where id = mine.id;
    return json_build_object('ok', true, 'again', true, 'points', public.nk_friend_points(), 'days', public.nk_friend_days(),
                             'paid', mine.done_at is not null);
  end if;
  why := public.nk_friend_block(p_household_id, me);
  if why is null and exists (select 1 from public.friend_invites
                              where inviter_household_id = p_household_id and friend_household_id = c.household_id) then
    why := 'NOT_NEW';   -- 내가 초대한 친구가 다시 나를 초대할 수는 없어요
  end if;
  if why is not null then return json_build_object('ok', false, 'reason', why); end if;

  insert into public.friend_invites(inviter_household_id, inviter_user_id, friend_household_id, friend_user_id)
  values (c.household_id, c.user_id, p_household_id, me)
  on conflict do nothing
  returning id into new_id;
  if new_id is null then return json_build_object('ok', false, 'reason', 'ALREADY'); end if;

  perform public.nk_friend_settle(p_household_id);
  select * into mine from public.friend_invites where id = new_id;
  return json_build_object('ok', true, 'points', public.nk_friend_points(), 'days', public.nk_friend_days(),
                           'paid', mine.done_at is not null);
end; $$;
revoke all on function public.claim_friend_invite(uuid, text) from public, anon;
grant execute on function public.claim_friend_invite(uuid, text) to authenticated;

-- 7일 규칙일 때 이미 추천으로 시작한 친구가 있으면 지금 바로 줘요
do $$
declare r record;
begin
  for r in select friend_household_id as hid from public.friend_invites
            where done_at is null and friend_household_id is not null order by created_at loop
    perform public.nk_friend_settle(r.hid);
  end loop;
end $$;

-- 확인: 맨 아래에 ok 한 줄이 보이면 설치 완료예요.
select 'ok' as "가입하면 바로 포인트";
