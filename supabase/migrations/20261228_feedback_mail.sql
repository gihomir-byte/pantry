-- 냉큼: 새 의견이 오면 운영자 메일(fridzip.help@gmail.com)로 알려 주기 (사용자 결정 2026-12-28)
-- 먼저 20261226_bonus_points.sql(의견 보내기)을 실행해 두어야 해요. 여러 번 실행해도 괜찮아요.
--
-- 켜는 법
--   1) https://resend.com 에서 fridzip.help@gmail.com 구글 계정으로 가입해요.
--      (꼭 이 메일이어야 해요. 도메인 등록 없이는 가입한 메일로만 보낼 수 있어요)
--   2) 왼쪽 API Keys > Create API Key > Permission은 Sending access > 만들고 열쇠(re_ 로 시작)를 복사해요.
--   3) 아래 '여기에_열쇠_붙여넣기' 를 그 열쇠로 바꿔요. 작은따옴표는 그대로 둬요.
--   4) 이 파일 전체를 Supabase SQL Editor에서 Run 해요. 시험 메일이 한 통 와요(스팸함도 봐 주세요).
--   5) 메일이 오면 SQL Editor 왼쪽 목록에서 이 쿼리를 지워요. 쿼리에 열쇠가 남아 있어서예요.
-- 열쇠는 비밀이에요. 채팅이나 저장소에 올리지 않아요. 서버의 비밀 보관함(Vault)에 넣어요.
-- 메일이 안 오면: select status_code, content, error_msg from net._http_response order by id desc limit 5; 의 결과를 클로드에게 보여 주세요.
--
-- 지키는 것
--   - 메일은 의견이 저장된 다음에 따로 보내요. 메일이 실패해도 의견과 포인트는 그대로예요.
--   - 메일에는 의견 글, 번호, 시각만 넣어요. 누가 보냈는지는 넣지 않아요.
--   - 메일을 놓쳐도 모든 의견은 Table Editor > app_feedback 에 있어요.

-- 1) 열쇠를 비밀 보관함에 넣기. 열쇠를 안 바꿨으면 아무것도 안 넣고, 전에 넣은 열쇠는 그대로 둬요.
do $$
declare
  k text := btrim('여기에_열쇠_붙여넣기');
  old uuid;
begin
  if k !~ '^re_' then return; end if;
  select id into old from vault.secrets where name = 'nk_resend_key';
  if old is null then
    perform vault.create_secret(k, 'nk_resend_key', '운영자에게 알림 메일 보내기 (Resend)');
  else
    perform vault.update_secret(old, k);
  end if;
end $$;

-- 2) 운영자에게 메일 보내기 (서버 안에서만). 열쇠가 없으면 보내지 않고 null, 있으면 요청 번호
create or replace function public.nk_mail_operator(p_subject text, p_text text)
returns bigint language plpgsql security definer set search_path = public as $$
declare k text;
begin
  select decrypted_secret into k from vault.decrypted_secrets where name = 'nk_resend_key';
  if k is null or k = '' then return null; end if;
  return net.http_post(
    url := 'https://api.resend.com/emails',
    body := jsonb_build_object(
      'from', '냉큼 <onboarding@resend.dev>',
      'to', jsonb_build_array('fridzip.help@gmail.com'),
      'subject', p_subject,
      'text', p_text),
    headers := jsonb_build_object('Content-Type', 'application/json', 'Authorization', 'Bearer ' || k),
    timeout_milliseconds := 10000);
end; $$;
revoke all on function public.nk_mail_operator(text, text) from public, anon, authenticated;

-- 3) 의견이 들어오면 알리기. 여기서 어떤 오류가 나도 의견 저장은 막지 않아요.
create or replace function public.nk_feedback_mail()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  begin
    perform public.nk_mail_operator(
      '새 의견이 왔어요 (' || new.id || '번)',
      new.body || E'\n\n──────────\n'
        || to_char(new.created_at at time zone 'Asia/Seoul', 'YYYY-MM-DD HH24:MI') || '에 보냈어요.'
        || E'\n모든 의견 보기: https://supabase.com/dashboard/project/suigjjecubdwhzgyqfss/editor (app_feedback 표)');
  exception when others then
    raise warning 'feedback mail failed: %', sqlerrm;
  end;
  return null;
end; $$;
revoke all on function public.nk_feedback_mail() from public, anon, authenticated;
drop trigger if exists app_feedback_mail on public.app_feedback;
create trigger app_feedback_mail after insert on public.app_feedback
  for each row execute function public.nk_feedback_mail();

-- 4) 시험 메일 보내고 결과 보기
select case when public.nk_mail_operator('의견 알림이 켜졌어요', '이제 새 의견이 오면 이 메일로 알려 드려요.') is null
            then '열쇠가 없어요. 위의 여기에_열쇠_붙여넣기를 바꾸고 다시 실행해 주세요'
            else '시험 메일을 보내 달라고 했어요. 1분 안에 메일이 오면 끝이에요. 스팸함도 봐 주세요' end as "결과";
