-- 냉큼: 유튜브 레시피 사진을 냉장고마다 저장해 두기 (사용자 결정 2026-12-23)
-- 영상이 비공개되거나 지워지면 유튜브가 사진도 안 줘요. 담을 때 작게 줄인 사진을 여기에 같이 저장해요.
-- 냉장고 데이터(households.state)에 넣으면 저장할 때마다 사진이 전부 오가서, 표를 따로 둬요.
-- 냉장고가 지워지면 사진도 같이 지워져요. 같은 냉장고 가족만 볼 수 있어요.
--
-- Supabase 대시보드 > SQL Editor 에 이 파일 전체를 붙여 넣고 Run 해요. 여러 번 실행해도 괜찮아요.

create table if not exists public.recipe_photos (
  household_id uuid not null references public.households(id) on delete cascade,
  video_id text not null check (video_id ~ '^[A-Za-z0-9_-]{6,20}$'),
  photo text not null check (photo like 'data:image/jpeg;base64,%' and length(photo) <= 120000),
  created_at timestamptz not null default now(),
  primary key (household_id, video_id)
);

alter table public.recipe_photos enable row level security;
revoke all on public.recipe_photos from public, anon, authenticated;
grant select, insert on public.recipe_photos to authenticated;

drop policy if exists "Members can view recipe photos" on public.recipe_photos;
create policy "Members can view recipe photos" on public.recipe_photos
  for select to authenticated using (exists (
    select 1 from public.household_members m
     where m.household_id = recipe_photos.household_id and m.user_id = (select auth.uid())));

drop policy if exists "Members can keep recipe photos" on public.recipe_photos;
create policy "Members can keep recipe photos" on public.recipe_photos
  for insert to authenticated with check (exists (
    select 1 from public.household_members m
     where m.household_id = recipe_photos.household_id and m.user_id = (select auth.uid())));

notify pgrst, 'reload schema';
