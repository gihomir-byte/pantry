// 친구에게 추천하면: 친구가 처음 가입하면 바로 둘 다 1,000P (사용자 결정 2026-12-28)
import { execFileSync } from 'node:child_process';
import { test, expect, signUp, closeCoach, skipGuides, newEmail } from './helpers.mjs';

const DB_URL = process.env.TEST_DB_URL || 'postgresql://postgres:postgres@127.0.0.1:54322/postgres';
const sql = q => execFileSync('psql', [DB_URL, '-X', '-q', '-t', '-A', '-v', 'ON_ERROR_STOP=1', '-c', q], { encoding: 'utf8' }).trim();
const modal = page => page.locator('#modalContent');
const hidOf = page => page.evaluate(() => currentHouseholdId);
const claim = (page, code) => page.evaluate(async c => {
  const { data, error } = await sb.rpc('claim_friend_invite', { p_household_id: currentHouseholdId, p_code: c });
  return error ? { error: error.message } : data;
}, code);
const balance = hid => sql(`select coalesce((select balance from public.point_wallets where household_id = '${hid}'), 0)`);
const audit = hid => sql(`select count(*) from public.admin_points_audit() where household_id = '${hid}'`);

// 지난 날에 미션 3개를 다 한 것처럼 100P를 넣어요 (from일 전부터 to일 전까지)
function missionDays(hid, from, to) {
  sql(`do $$ declare i int; begin
         perform public.nk_lock_wallet('${hid}');
         for i in reverse ${from}..${to} loop
           perform public.nk_points_move('${hid}', 100, 'mission_day', public.nk_kst_today() - i, null, null, null);
         end loop; end $$`);
}

async function friendCode(page) {
  await page.locator('#menuBtn').click();
  await page.getByRole('button', { name: /친구에게 추천하기/ }).click();
  await expect(page.locator('#friendCode')).toHaveText(/^[A-Z2-9]{4} [A-Z2-9]{4}$/, { timeout: 15_000 });
  return (await page.locator('#friendCode').innerText()).replace(/\s/g, '');
}

// 초대 링크를 열고 처음 가입해요
async function signUpWithLink(page, code) {
  await page.goto(`/?friend=${code}`);
  await expect(page.locator('#obInviteBanner')).toContainText('추천했어요');
  await page.locator('#obEmailStart').click();
  await expect(page.locator('#authEmail')).toBeFocused();
  await page.locator('#authEmail').fill(newEmail('friend'));
  await page.locator('#authPassword').fill('test1234abc');
  await page.locator('#obAgree').check();
  await page.locator('#obEmailSubmit').click();
  await expect(page.locator('#onboard')).not.toHaveClass(/show/, { timeout: 20_000 });
  // 냉장고가 생긴 뒤 초대가 저절로 이어져요
  await expect.poll(() => page.evaluate(() => localStorage.getItem('nk_friend')), { timeout: 15_000 }).toBeNull();
  await closeCoach(page);
  await skipGuides(page);
}

test('추천 링크로 가입하면 바로 두 냉장고에 1,000P씩 한 번만 들어와요', async ({ browser }) => {
  const ctxA = await browser.newContext(), ctxB = await browser.newContext();
  const a = await ctxA.newPage(), b = await ctxB.newPage();
  await signUp(a);
  await a.evaluate(() => saveMyName('기호'));
  const code = await friendCode(a);
  await expect(modal(a)).toContainText('친구가 가입하면');
  await expect(modal(a).getByRole('button', { name: '링크 복사하기' })).toBeVisible();
  await expect(modal(a)).not.toContainText('가족 초대하기');
  const hidA = await hidOf(a);

  await signUpWithLink(b, code);
  const hidB = await hidOf(b);
  expect(hidB).not.toBe(hidA);          // 가족 초대와 달리 냉장고는 따로예요
  await expect.poll(() => balance(hidA)).toBe('1000');
  expect(balance(hidB)).toBe('1000');

  // 다시 열거나 미션을 해도 또 주지 않아요
  await b.reload();
  await friendCode(b);
  missionDays(hidB, 7, 1);
  expect(balance(hidA)).toBe('1000');
  expect(balance(hidB)).toBe('1700');
  expect(audit(hidA)).toBe('0');
  expect(audit(hidB)).toBe('0');

  await a.reload();
  await a.locator('#menuBtn').click();
  await expect(a.locator('#menuPoints')).toContainText('1,000P');
  await a.getByRole('button', { name: /친구에게 추천하기/ }).click();
  await expect(modal(a).getByRole('img', { name: '이번 달 3명 중 1명' })).toBeVisible();
  await ctxA.close();
  await ctxB.close();
});

test('같은 휴대폰에서 계정을 하나 더 만들면 추천 포인트를 안 줘요', async ({ browser }) => {
  const ctxA = await browser.newContext(), ctxB = await browser.newContext();
  const a = await ctxA.newPage(), b = await ctxB.newPage();
  await signUp(a);
  await a.evaluate(() => saveMyName('기호'));   // 이름이 있어야 받는 쪽에 '기호님이 냉큼을 추천했어요'가 보여요
  const code = await friendCode(a);
  const hidA = await hidOf(a);
  await signUp(b);
  await b.evaluate(() => sb.auth.signOut());
  await signUpWithLink(b, code);
  const hidB = await hidOf(b);
  expect(sql(`select count(*) from public.friend_invites where inviter_household_id = '${hidA}'`)).toBe('0');
  expect(balance(hidA)).toBe('0');
  expect(balance(hidB)).toBe('0');
  await ctxA.close();
  await ctxB.close();
});

test('나 자신, 이미 쓰던 사람, 초대를 한 번 받은 사람은 친구 초대를 받을 수 없어요', async ({ browser }) => {
  const ctxA = await browser.newContext(), ctxB = await browser.newContext(), ctxC = await browser.newContext();
  const a = await ctxA.newPage(), b = await ctxB.newPage(), c = await ctxC.newPage();
  await signUp(a);
  const codeA = await friendCode(a);
  const hidA = await hidOf(a);
  expect(await claim(a, codeA)).toMatchObject({ ok: false, reason: 'SELF' });
  expect(await claim(a, 'AAAABBBB')).toMatchObject({ ok: false, reason: 'INVALID' });

  // 새 냉장고를 하나 더 만들어 자기를 초대해도 안 돼요
  const second = await a.evaluate(async code => {
    const made = await sb.rpc('create_fridge', { p_name: '둘째 냉장고' });
    const { data } = await sb.rpc('claim_friend_invite', { p_household_id: made.data, p_code: code });
    return data;
  }, codeA);
  expect(second).toMatchObject({ ok: false, reason: 'SELF' });

  // 가입한 지 오래된 사람
  await signUp(b);
  const hidB = await hidOf(b);
  sql(`update auth.users set created_at = now() - interval '8 days' where id = (select created_by from public.households where id = '${hidB}')`);
  expect(await claim(b, codeA)).toMatchObject({ ok: false, reason: 'NOT_NEW' });

  // 처음 온 사람은 한 번만, 그리고 서로 초대하기는 안 돼요
  await signUp(c);
  const codeC = await friendCode(c);
  expect(await claim(c, codeA)).toMatchObject({ ok: true, points: 1000, days: 0, paid: true });
  // 같은 요청이 두 번 와도 초대는 하나예요. 다른 사람 초대는 더 못 받아요
  expect(await claim(c, codeA)).toMatchObject({ ok: true, again: true, paid: true });
  expect(sql(`select count(*) from public.friend_invites where inviter_household_id = '${hidA}'`)).toBe('1');
  const codeB = await friendCode(b);
  expect(await claim(c, codeB)).toMatchObject({ ok: false, reason: 'ALREADY' });
  sql(`delete from public.households where name = '둘째 냉장고' and created_by = (select created_by from public.households where id = '${hidA}')`);
  expect(await claim(a, codeC)).toMatchObject({ ok: false, reason: 'NOT_NEW' });
  await ctxA.close();
  await ctxB.close();
  await ctxC.close();
});

test('오래 쓰던 냉장고를 새 계정이 넘겨받아도 친구 초대를 받을 수 없어요', async ({ browser }) => {
  const ctxA = await browser.newContext(), ctxB = await browser.newContext();
  const a = await ctxA.newPage(), b = await ctxB.newPage();
  await signUp(a);
  const code = await friendCode(a);
  await signUp(b);
  const hidB = await hidOf(b);
  sql(`update public.households set created_at = now() - interval '30 days' where id = '${hidB}'`);
  missionDays(hidB, 7, 1);
  expect(await claim(b, code)).toMatchObject({ ok: false, reason: 'NOT_NEW' });
  expect(balance(await hidOf(a))).toBe('0');
  expect(balance(hidB)).toBe('700');
  await ctxA.close();
  await ctxB.close();
});

test('추천한 냉장고는 한 달에 3명까지 받고, 네 번째 친구는 친구만 받아요', async ({ page }) => {
  await signUp(page);
  const code = await friendCode(page);
  const hidA = await hidOf(page);
  // 이번 달에 이미 3명 몫을 받은 것으로 해요
  sql(`insert into public.friend_invites(inviter_household_id, done_at, inviter_paid_at)
       select '${hidA}', now(), now() from generate_series(1, 3)`);
  const ctx = await page.context().browser().newContext();
  const b = await ctx.newPage();
  await signUp(b);
  expect(await claim(b, code)).toMatchObject({ ok: true });
  const hidB = await hidOf(b);
  expect(balance(hidB)).toBe('1000');
  expect(balance(hidA)).toBe('0');
  await page.reload();
  await friendCode(page);
  await expect(modal(page)).toContainText('이번 달은 친구만');
  await ctx.close();
});

test('초대 코드 칸에 8자리를 넣으면 친구 초대로, 6자리를 넣으면 가족 초대로 알아들어요', async ({ page }) => {
  await signUp(page);
  const got = await page.evaluate(() => [
    extractInviteCode('ABCD EFGH'),
    extractInviteCode('기호님이 냉큼을 추천했어요.\n시작하기: https://fridzip.com/?friend=ABCDEFGH\n초대 코드 ABCD EFGH'),
    extractInviteCode('K7M 2QP'),
    extractInviteCode("초대장 열기: https://fridzip.com/?invite=K7M2QP\n초대 번호 K7M 2QP (1월 2일까지)"),
    // 카카오톡 카드에는 주소가 없어요. 이름이 코드처럼 생겨도 초대 코드를 찾아요
    extractInviteCode('SUMMER님이 냉큼으로 초대했어요.\n\n초대 코드 K7M 2QP (1월 2일까지)'),
    extractInviteCode('SUMMER님이 냉큼을 추천했어요.\n\n친구 초대 코드 ABCD EFGH'),
  ]);
  expect(got).toEqual(['ABCDEFGH', 'ABCDEFGH', 'K7M2QP', 'K7M2QP', 'K7M2QP', 'ABCDEFGH']);

  await page.locator('#menuBtn').click();
  await page.getByRole('button', { name: /초대 코드 넣기/ }).click();
  await page.locator('#inviteCode').fill('AAAA BBBB');
  await page.locator('[data-screen="code"]').getByRole('button', { name: '다음' }).click();
  await expect(page.locator('#obCodeMsg')).toContainText('코드가 맞지 않아요');
});
