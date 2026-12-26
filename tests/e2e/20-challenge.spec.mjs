// 7일 냉장고 파먹기 챌린지: 버린 재료 0개 + 다 먹은 재료 3가지 + 미션 5일이면 500P (2026-12-26)
import { execFileSync } from 'node:child_process';
import { test, expect, signUp, waitSaved, tab } from './helpers.mjs';

const DB_URL = process.env.TEST_DB_URL || 'postgresql://postgres:postgres@127.0.0.1:54322/postgres';
const sql = q => execFileSync('psql', [DB_URL, '-X', '-q', '-t', '-A', '-v', 'ON_ERROR_STOP=1', '-c', q], { encoding: 'utf8' }).trim();
const modal = page => page.locator('#modalContent');
const line = page => page.locator('#page-home .ms-ch');
const hidOf = page => page.evaluate(() => currentHouseholdId);
const rpc = (page, name) => page.evaluate(async n => {
  const { data, error } = await sb.rpc(n, { p_household_id: currentHouseholdId });
  return error ? { error: error.message } : data;
}, name);

// 재료를 n개 넣고 양념을 고른 냉장고 (홈에 미션 카드가 보이는 상태)
async function fillFridge(page, n) {
  await page.evaluate(count => {
    ['두부', '우유', '계란', '대파', '양파', '감자'].slice(0, count).forEach(name => {
      const x = { id: uid(), name, category: '채소', location: '냉장', qty: 1, unit: '개', purchase: datePlus(0), expiry: datePlus(5), note: '' };
      inventory.push(x); ensureRough(x);
    });
    pantry = { setup: true, items: { 소금: 'have' } };
    save(); renderAll();
  }, n);
  await waitSaved(page);
  await tab(page, '홈');
}
async function start(page) {
  await line(page).click();
  await modal(page).getByRole('button', { name: '도전하기' }).click();
  await expect(line(page)).toContainText('1일째');
}
// ago일 전에 끝난 것으로 바꿔요(1이면 어제). ate: 다 먹은 재료, waste: 버린 재료, missions: 미션 다 한 날 수
async function rewind(page, { ate = [], waste = [], missions = 0, ago = 1 }) {
  const hid = await hidOf(page);
  await page.evaluate(({ ate, waste }) => {
    const t = new Date(Date.now() - 3 * 864e5).toISOString();
    ate.forEach(item => activity.push({ t, type: 'used_up', item, base: item, by: 'test' }));
    waste.forEach(item => activity.push({ t, type: 'discard', item, base: item, by: 'test' }));
    save();
  }, { ate, waste });
  await waitSaved(page);
  sql(`update public.waste_challenges set start_day = public.nk_kst_today() - ${ago + 6}, end_day = public.nk_kst_today() - ${ago}, started_at = now() - interval '${ago + 6} days'
        where household_id = '${hid}' and status = 'running'`);
  if (missions) sql(`insert into public.mission_steps(household_id, day, user_id, step)
    select '${hid}', public.nk_kst_today() - d, (select user_id from public.household_members where household_id = '${hid}' limit 1), s
      from generate_series(${ago}, ${ago + missions - 1}) d, unnest(array['new','used','check']) s on conflict do nothing`);
  return hid;
}
const balance = hid => sql(`select coalesce((select balance from public.point_wallets where household_id = '${hid}'), 0)`);

test('재료가 5개보다 적으면 챌린지 줄이 안 보이고, 서버에서도 시작할 수 없어요', async ({ page }) => {
  await signUp(page);
  await fillFridge(page, 4);
  await page.evaluate(() => loadChallenge());
  await expect(page.locator('#page-home .ms-row').first()).toBeVisible();
  await expect(line(page)).toHaveCount(0);
  expect((await rpc(page, 'start_waste_challenge')).reason).toBe('NOT_ENOUGH_ITEMS');
});

test('챌린지는 미션 세 줄 아래에 있고, 버리면 다시 도전할 수 있어요', async ({ page }) => {
  await signUp(page);
  await fillFridge(page, 6);
  await expect(line(page)).toContainText('성공하면 500P');
  const lastMission = await page.locator('#page-home .ms-row').last().boundingBox();
  expect((await line(page).boundingBox()).y).toBeGreaterThan(lastMission.y);
  await start(page);
  // 7일이 안 됐는데 결과를 물어봐도 포인트는 없어요
  expect((await rpc(page, 'settle_waste_challenge')).reason).toBe('NOT_YET');

  await tab(page, '냉장고');
  await page.getByRole('button', { name: '두부 남은 양 바꾸기' }).click();
  await modal(page).getByRole('button', { name: '상해서 버렸어요' }).click();
  await tab(page, '홈');
  await expect(line(page)).toContainText('다시 도전할 수 있어요');
  await line(page).click();
  await expect(modal(page)).toContainText('버린 재료가 생겼어요');
  await modal(page).getByRole('button', { name: '다시 도전하기' }).click();
  await expect(line(page)).toContainText('1일째 · 버린 재료 0개');
  const hid = await hidOf(page);
  expect(sql(`select string_agg(status, ',' order by started_at) from public.waste_challenges where household_id = '${hid}'`)).toBe('stopped,running');
});

test('3가지를 다 채우면 500P를 한 번만 받고 결과 카드가 나와요', async ({ page }) => {
  await signUp(page);
  await fillFridge(page, 6);
  await start(page);
  const hid = await rewind(page, { ate: ['시금치', '콩나물', '사과'], missions: 5 });
  await page.reload();
  await tab(page, '홈');
  await expect(line(page)).toContainText('500P 받았어요', { timeout: 15_000 });
  expect(balance(hid)).toBe('500');
  expect((await rpc(page, 'settle_waste_challenge')).reason).toBe('NO_CHALLENGE');
  expect(balance(hid)).toBe('500');
  expect(sql(`select count(*) from public.admin_points_audit() where household_id = '${hid}'`)).toBe('0');

  await line(page).click();
  await expect(modal(page).locator('.ch-card img')).toHaveAttribute('alt', /버린 재료 0개, 끝까지 먹은 재료 3가지/);
  await expect(modal(page).getByRole('button', { name: '카드 자랑하기' })).toBeEnabled();

  // 이번 달에 시작해서 성공한 냉장고는 이번 달에 또 시작할 수 없어요
  sql(`update public.waste_challenges set start_day = public.nk_kst_today(), end_day = public.nk_kst_today() + 6 where household_id = '${hid}'`);
  expect((await rpc(page, 'start_waste_challenge')).reason).toBe('WON_THIS_MONTH');
});

for (const [why, rec] of [
  ['버린 재료가 있으면', { ate: ['시금치', '콩나물', '사과'], waste: ['두부'], missions: 5 }],
  ['앱을 안 써서 미션이 모자라면', { ate: ['시금치', '콩나물', '사과'], missions: 4, ago: 2 }],
  ['같은 재료만 여러 번 다 먹었으면', { ate: ['사과', '사과', '사과'], missions: 5, ago: 2 }],
]) {
  test(`${why} 7일이 지나도 포인트가 없어요`, async ({ page }) => {
    await signUp(page);
    await fillFridge(page, 6);
    await start(page);
    const hid = await rewind(page, rec);
    expect((await rpc(page, 'settle_waste_challenge')).won).toBe(false);
    expect(balance(hid)).toBe('0');
    await page.evaluate(() => loadChallenge());
    await line(page).click();
    await expect(modal(page)).toContainText('이번엔 조금 모자랐어요');
  });
}

test('끝난 다음 날에는 늦게 온 미션을 기다렸다가 성공으로 쳐요', async ({ page }) => {
  await signUp(page);
  await fillFridge(page, 6);
  await start(page);
  const hid = await rewind(page, { ate: ['시금치', '콩나물', '사과'], missions: 4 });
  expect((await rpc(page, 'settle_waste_challenge')).reason).toBe('WAIT_LATE');
  sql(`insert into public.mission_steps(household_id, day, user_id, step)
    select '${hid}', public.nk_kst_today() - 5, (select user_id from public.household_members where household_id = '${hid}' limit 1), s
      from unnest(array['new','used','check']) s`);
  expect((await rpc(page, 'settle_waste_challenge')).won).toBe(true);
  expect(balance(hid)).toBe('500');
});

test('다른 냉장고의 챌린지는 볼 수도 시작할 수도 없어요', async ({ page, browser }) => {
  await signUp(page);
  const hid = await hidOf(page);
  const ctx = await browser.newContext();
  const other = await ctx.newPage();
  await signUp(other);
  const res = await other.evaluate(async h => {
    const out = [];
    for (const n of ['get_waste_challenge', 'start_waste_challenge', 'settle_waste_challenge']) out.push((await sb.rpc(n, { p_household_id: h })).error?.message);
    out.push(!!(await sb.from('waste_challenges').select('id')).error);
    return out;
  }, hid);
  expect(res).toEqual(['NOT_A_MEMBER', 'NOT_A_MEMBER', 'NOT_A_MEMBER', true]);
  await ctx.close();
});
