-- 냉큼: 애플·구글 심사용 데모 냉장고 만들기
--
-- 순서
--   1) 앱(fridzip.com)에서 심사용 이메일로 가입해요. 이메일 인증까지 마쳐 주세요.
--      처음 화면에서 냉장고는 만들지 않아도 돼요.
--   2) 아래 'review@example.com' 을 그 이메일로 바꿔요. (한 군데)
--   3) Supabase 대시보드 > SQL Editor 에 붙여 넣고 Run 해요.
--   4) 앱에서 그 계정으로 로그인하면 재료가 든 "심사용 냉장고"가 보여요.
--
-- 여러 번 실행해도 괜찮아요. 실행할 때마다 재료 날짜가 오늘 기준으로 다시 맞춰져요.

do $$
declare
  v_email text := 'review@example.com';   -- ← 심사용 이메일로 바꿔 주세요
  v_uid uuid;
  v_hid uuid;
  d date := (now() at time zone 'Asia/Seoul')::date;
  v_state jsonb;
begin
  select id into v_uid from auth.users where lower(email) = lower(v_email);
  if v_uid is null then
    raise exception '이 이메일로 가입한 계정이 없어요: %. 앱에서 먼저 가입해 주세요.', v_email;
  end if;

  -- 이미 이 계정의 "심사용 냉장고"가 있으면 그걸 다시 써요.
  select h.id into v_hid
    from public.households h
    join public.household_members m on m.household_id = h.id
   where m.user_id = v_uid and h.name = '심사용 냉장고'
   limit 1;

  if v_hid is null then
    -- 앱과 똑같은 방법(create_household)으로 만들어요. 그 계정으로 로그인한 것처럼 해요.
    perform set_config('request.jwt.claims',
      json_build_object('sub', v_uid, 'role', 'authenticated')::text, true);
    perform set_config('request.jwt.claim.sub', v_uid::text, true);
    v_hid := (public.create_household('심사용 냉장고', '{}'::jsonb))::text::uuid;
  end if;

  v_state := jsonb_build_object(
    'inventory', jsonb_build_array(
      jsonb_build_object('id','demo1','name','두부','category','기타','location','냉장','qty',1,'unit','모','purchase',d-2,'expiry',d+1,'price',1500,'emoji','🧈'),
      jsonb_build_object('id','demo2','name','우유','category','유제품','location','냉장','qty',900,'unit','ml','purchase',d-3,'expiry',d+2,'price',2980,'emoji','🥛'),
      jsonb_build_object('id','demo3','name','계란','category','유제품','location','냉장','qty',10,'unit','개','purchase',d-4,'expiry',d+12,'price',6990,'emoji','🥚'),
      jsonb_build_object('id','demo4','name','애호박','category','채소','location','냉장','qty',1,'unit','개','purchase',d-1,'expiry',d+5,'price',1200,'emoji','🥒'),
      jsonb_build_object('id','demo5','name','양파','category','채소','location','실온','qty',3,'unit','개','purchase',d-6,'expiry',d+20,'price',2500,'emoji','🧅'),
      jsonb_build_object('id','demo6','name','대파','category','채소','location','냉장','qty',1,'unit','단','purchase',d-5,'expiry',d+4,'price',2800,'emoji','🥬'),
      jsonb_build_object('id','demo7','name','돼지고기 앞다리살','category','육류','location','냉동','qty',600,'unit','g','purchase',d-7,'expiry',d+30,'price',9800,'emoji','🥩'),
      jsonb_build_object('id','demo8','name','고등어','category','육류','location','냉동','qty',2,'unit','마리','purchase',d-3,'expiry',d+40,'price',7900,'emoji','🐟'),
      jsonb_build_object('id','demo9','name','사과','category','과일','location','냉장','qty',4,'unit','개','purchase',d-2,'expiry',d+14,'price',8900,'emoji','🍎'),
      jsonb_build_object('id','demo10','name','김치','category','기타','location','김치냉장고','qty',2,'unit','kg','purchase',d-20,'expiry',d+60,'price',15000,'emoji','🥬'),
      jsonb_build_object('id','demo11','name','요거트','category','유제품','location','냉장','qty',2,'unit','개','purchase',d-10,'expiry',d-1,'price',2400,'emoji','🥛')
    ),
    'shopping', jsonb_build_array(
      jsonb_build_object('id','demoS1','name','콩나물','qty','','checked',false),
      jsonb_build_object('id','demoS2','name','라면','qty','','checked',false),
      jsonb_build_object('id','demoS3','name','바나나','qty','','checked',true)
    ),
    'mealPlan', '{}'::jsonb,
    'updatedBy', v_uid,
    'updatedAt', now()
  );

  update public.households set state = v_state where id = v_hid;
  raise notice '심사용 냉장고를 준비했어요 (냉장고 번호 %)', v_hid;
end $$;
