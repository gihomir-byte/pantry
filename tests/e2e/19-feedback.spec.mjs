// 앱 안에서 의견을 보내면 냉장고마다 처음 한 번 레시피 3번, 영수증 3번 (2026-12-31부터 1,000P 대신 횟수)
import { execFileSync } from 'node:child_process';
import { test, expect, signUp } from './helpers.mjs';

const DB_URL = process.env.TEST_DB_URL || 'postgresql://postgres:postgres@127.0.0.1:54322/postgres';
const sql = q => execFileSync('psql', [DB_URL, '-X', '-q', '-t', '-A', '-v', 'ON_ERROR_STOP=1', '-c', q], { encoding: 'utf8' }).trim();
const modal = page => page.locator('#modalContent');
const row = page => page.locator('#menuFeedbackRow');
const send = (page, hid, body, req = null) => page.evaluate(async ([h, b, r]) => {
  const { data, error } = await sb.rpc('send_feedback', { p_household_id: h, p_request_id: r || crypto.randomUUID(), p_body: b });
  return error ? { error: error.message } : data;
}, [hid, body, req]);
const extra = hid => sql(`select coalesce((select left_count from public.ai_extra where household_id = '${hid}' and kind = 'recipe'), 0)`);
const hidOf = page => page.evaluate(() => currentHouseholdId);

test('의견을 보내면 처음 한 번 레시피 3번, 영수증 3번을 더 받고, 두 번째부터는 선물 없이 보내져요', async ({ page }) => {
  await signUp(page);
  await page.locator('#menuBtn').click();
  await expect(row(page)).toContainText('레시피 3번, 영수증 3번');
  await row(page).click();
  const btn = modal(page).getByRole('button', { name: '의견 보내기' });
  await expect(btn).toBeDisabled();
  await page.locator('#fbText').fill('좋아요');
  await expect(btn).toBeDisabled();
  await expect(page.locator('#fbMsg')).toContainText('7글자만 더');
  await page.locator('#fbText').fill('장보기 글씨가 더 크면 좋겠어요');

  // 쓰다 닫아도 글이 남아 있어요
  await page.locator('#modalContent .modal-x').click();
  await page.locator('#menuBtn').click();
  await row(page).click();
  await expect(page.locator('#fbText')).toHaveValue('장보기 글씨가 더 크면 좋겠어요');

  await btn.click();
  await expect(modal(page)).toContainText('의견 고마워요');
  await expect(modal(page)).toContainText('레시피 3번, 영수증 3번');
  await expect(modal(page)).not.toContainText(/후기|별점/);
  await modal(page).locator('.modal-actions .btn').click();

  await page.locator('#menuBtn').click();
  await expect(page.locator('#menuUses')).toContainText('남은 레시피 담기13번');
  await expect(page.locator('#menuUses')).toContainText('남은 영수증 찍기13번');
  await expect(row(page)).not.toContainText('레시피 3번, 영수증 3번');
  await row(page).click();
  await expect(modal(page)).toContainText('이미 받았어요');
  await page.locator('#fbText').fill('레시피를 더 빨리 찾고 싶어요');
  await btn.click();
  await expect(modal(page)).toContainText('의견 고마워요');
  await expect(modal(page)).not.toContainText('레시피 3번, 영수증 3번');
  await modal(page).locator('.modal-actions .btn').click();

  // 서버에는 의견 두 개, 선물은 한 번
  const hid = await hidOf(page);
  expect(sql(`select count(*) || '/' || sum(earned) from public.app_feedback where household_id = '${hid}'`)).toBe('2/1');
  expect(extra(hid)).toBe('3');
});

test('앱에서는 보너스 함수를 직접 못 불러요', async ({ page }) => {
  await signUp(page);
  const hid = await hidOf(page);
  const blocked = await page.evaluate(async h => {
    const { error } = await sb.rpc('nk_give_bonus', { p_household_id: h, p_type: 'feedback', p_key: 'x', p_points: 1000 });
    return !!error;
  }, hid);
  expect(blocked).toBe(true);
});

test('인터넷이 끊겨 못 보내면 글이 남고, 다시 누르면 보내져요', async ({ page }) => {
  await signUp(page);
  await page.locator('#menuBtn').click();
  await row(page).click();
  await page.locator('#fbText').fill('장보기 글씨가 더 크면 좋겠어요');
  await page.route('**/rpc/send_feedback', r => r.abort());
  const btn = modal(page).getByRole('button', { name: '의견 보내기' });
  await btn.click();
  await expect(page.locator('#fbMsg')).toContainText('못 보냈어요');
  await expect(page.locator('#fbText')).toHaveValue('장보기 글씨가 더 크면 좋겠어요');
  await page.unroute('**/rpc/send_feedback');
  await btn.click();
  await expect(modal(page)).toContainText('의견 고마워요');
  await expect(modal(page)).toContainText('레시피 3번, 영수증 3번');
});

test('보내는 동안 냉장고를 바꿔도 새 냉장고의 의견 창은 그대로예요', async ({ page }) => {
  await signUp(page);
  const hidA = await hidOf(page);
  await page.locator('#menuBtn').click();
  await row(page).click();
  await page.locator('#fbText').fill('장보기 글씨가 더 크면 좋겠어요');
  let go; const wait = new Promise(r => { go = r; });
  await page.route('**/rpc/send_feedback', async r => { await wait; await r.continue(); });
  await modal(page).getByRole('button', { name: '의견 보내기' }).click();
  await page.locator('#modalContent .modal-x').click();
  await page.locator('#menuBtn').click();
  await page.locator('.dr-fridge').click();
  await modal(page).getByRole('button', { name: /새 냉장고 만들기/ }).click();
  await page.locator('#newFridgeName').fill('회사 냉장고');
  await page.locator('#newFridgeBtn').click();
  await expect(page.locator('header')).toContainText('회사 냉장고', { timeout: 15_000 });
  await expect.poll(() => hidOf(page), { timeout: 15_000 }).not.toBe(hidA);
  const hidB = await hidOf(page);
  await expect.poll(() => page.evaluate(() => !!feedbackInfo())).toBe(true);
  await page.evaluate(() => openFeedback());
  go();
  await expect(modal(page).getByRole('button', { name: '의견 보내기' })).toBeEnabled();
  await expect(modal(page)).not.toContainText('의견 고마워요');
  await modal(page).getByRole('button', { name: '의견 보내기' }).click();
  await expect(modal(page)).toContainText('의견 고마워요');
  expect([extra(hidA), extra(hidB)]).toEqual(['3', '3']);
});

test('같은 요청이 두 번 오거나 여러 개가 한꺼번에 와도 선물은 한 번, 하루 5개까지예요', async ({ page }) => {
  await signUp(page);
  const hid = await hidOf(page);
  const req = await page.evaluate(() => crypto.randomUUID());
  const body = '냉장고 칸을 나누면 좋겠어요';
  const same = await Promise.all([send(page, hid, body, req), send(page, hid, body, req), send(page, hid, body, req)]);
  expect(same.map(r => r.earned)).toEqual([1, 1, 1]);   // 처음 결과를 그대로 돌려줘요
  const more = await Promise.all([1, 2, 3, 4].map(() => send(page, hid, body)));
  expect(more.map(r => r.earned)).toEqual([0, 0, 0, 0]);
  expect(await send(page, hid, body)).toMatchObject({ ok: false, reason: 'TOO_MANY' });
  expect(await send(page, hid, '짧 아 요')).toMatchObject({ ok: false, reason: 'TOO_SHORT' });
  expect(extra(hid)).toBe('3');
});

test('남의 냉장고로는 못 보내고, 남의 의견도 못 읽어요', async ({ page, browser }) => {
  await signUp(page);
  const hid = await hidOf(page);
  await send(page, hid, '냉장고 칸을 나누면 좋겠어요');
  const other = await browser.newContext();
  const p2 = await other.newPage();
  await signUp(p2);
  expect((await send(p2, hid, '냉장고 칸을 나누면 좋겠어요')).error).toContain('NOT_A_MEMBER');
  const read = await p2.evaluate(async () => { const { data, error } = await sb.from('app_feedback').select('*'); return error ? 'blocked' : data.length; });
  expect(read).toBe('blocked');
  await other.close();
});

test('스토어 후기 줄은 웹에서는 안 보이고, 주소를 넣은 스토어 앱에서만 보여요', async ({ page }) => {
  await signUp(page);
  const review = page.locator('#menuReviewRow');
  await page.locator('#menuBtn').click();
  await expect(row(page)).toBeVisible();
  await expect(review).toBeHidden();
  const states = await page.evaluate(() => {
    const el = document.getElementById('menuReviewRow'), out = [], old = window.Capacitor;
    window.Capacitor = { isNativePlatform: () => true, getPlatform: () => 'ios', Plugins: {} };
    renderMenuReview(); out.push(el.hidden);
    APP_CONFIG.STORE_REVIEW_URL_IOS = 'https://apps.apple.com/app/id1?action=write-review';
    renderMenuReview(); out.push(el.hidden);
    window.Capacitor = old; APP_CONFIG.STORE_REVIEW_URL_IOS = '';
    renderMenuReview(); out.push(el.hidden);
    return out;
  });
  expect(states).toEqual([true, false, true]);
});

// 운영자 메일(20261228_feedback_mail.sql). 진짜로 보내지 않게 모두 되돌려요(rollback). 메일은 commit 뒤에만 나가요.
const inTx = (uid, hid, before, check) => execFileSync('psql', [DB_URL, '-X', '-q', '-t', '-A', '-v', 'ON_ERROR_STOP=1'], { encoding: 'utf8', input: `begin; ${before}
  select set_config('request.jwt.claims', '{"sub":"${uid}"}', true) \\g /dev/null
  select public.send_feedback('${hid}', gen_random_uuid(), '장보기 글씨가 더 크면 좋겠어요') \\g /dev/null
  ${check};
  rollback;\n` }).trim();

test('의견이 오면 운영자에게 메일을 보내고, 메일이 실패해도 의견과 선물은 남아요', async ({ page }) => {
  await signUp(page);
  const hid = await hidOf(page);
  const uid = await page.evaluate(() => currentUser.id);
  const key = `select vault.create_secret('re_test', 'nk_resend_key') \\g /dev/null\n`;
  const saved = `select (select count(*) from public.app_feedback where household_id = '${hid}') || '/' || (select left_count from public.ai_extra where household_id = '${hid}' and kind = 'recipe')`;

  const mail = JSON.parse(inTx(uid, hid, key, `select convert_from(body, 'utf8') from net.http_request_queue where url like '%resend%' order by id desc limit 1`));
  expect(mail.to).toEqual(['fridzip.help@gmail.com']);
  expect(mail.text).toContain('장보기 글씨가 더 크면 좋겠어요');
  expect(mail.text).not.toContain(uid);

  // 열쇠가 없을 때
  expect(inTx(uid, hid, '', saved)).toBe('1/3');
  // 메일 보내기가 오류일 때
  const broken = `create or replace function public.nk_mail_operator(p_subject text, p_text text) returns bigint language plpgsql as $f$ begin raise exception 'boom'; end $f$;`;
  expect(inTx(uid, hid, broken, saved)).toBe('1/3');
});

test('전에 의견 포인트(1,000P)를 받은 냉장고는 선물을 또 받지 않아요', async ({ page }) => {
  await signUp(page);
  const hid = await hidOf(page);
  sql(`select public.nk_give_bonus('${hid}', 'feedback', 'first', 1000, null)`);
  expect(await send(page, hid, '냉장고 칸을 나누면 좋겠어요')).toMatchObject({ ok: true, earned: 0, gift: null });
  expect(extra(hid)).toBe('0');
});
