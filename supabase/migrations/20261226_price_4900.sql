-- 냉큼: 한 달 무료에 필요한 포인트를 5,900P → 4,900P로 바꾸기 (2026-12-26 사용자 결정)
-- · 구독료가 월 4,900원이 되고, 하루 100P × 49일 = 4,900P를 모으면 한 달 무료예요.
-- · 하루 포인트(100P)는 그대로예요.
-- · 이미 받은 쿠폰은 받을 때 뺀 포인트(5,900P)가 쿠폰에 적혀 있어서, 되돌릴 때도 그만큼 돌려줘요.
-- · 여러 번 실행해도 괜찮아요.
create or replace function public.nk_free_month_points() returns int language sql immutable as $$ select 4900 $$;
