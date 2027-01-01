import { execFileSync } from 'node:child_process';
import { test, expect, signUp, addIngredient, waitSaved, tab } from './helpers.mjs';

const DB_URL = process.env.TEST_DB_URL || 'postgresql://postgres:postgres@127.0.0.1:54322/postgres';
const sql = q => execFileSync('psql', [DB_URL, '-X', '-q', '-t', '-A', '-v', 'ON_ERROR_STOP=1', '-c', q], { encoding: 'utf8' }).trim();
const modal = page => page.locator('#modalContent');
const mission = (page, text) => page.locator('#page-home .ms-row').filter({ hasText: text });

async function pickSeasonings(page) {
  await tab(page, '홈');
  await page.getByRole('button', { name: '양념 고르기' }).click();
  await modal(page).getByRole('button', { name: /간장/ }).first().click();
  await modal(page).getByRole('button', { name: '이렇게 저장' }).click();
}

test('미션 3개를 다 하면 얼음 2개를 받고, 다시 들어와도 그대로예요', async ({ page }) => {
  await signUp(page);
  await addIngredient(page, '두부');
  await pickSeasonings(page);

  const head = page.locator('#homeMission');
  await expect(head).toContainText('3개 다 하면 얼음 2개를 받아요', { timeout: 15_000 });
  await expect(head.locator('.ms-uses')).toContainText(/남은 얼음\s*20개/);
  await expect(page.locator('body')).not.toContainText('100P');

  // 1번: 새 재료를 넣었으니 이미 끝
  await expect(mission(page, '새로 들어온 재료')).toContainText('했어요');
  // 3번은 1·2번 전에는 잠겨 있어요
  await expect(mission(page, '실제 냉장고').getByRole('button')).toBeDisabled();

  // 2번
  await mission(page, '오늘 사용한 재료').getByRole('button', { name: '확인하기' }).click();
  await modal(page).getByRole('button', { name: '오늘은 사용한 재료가 없어요' }).click();

  // 3번: 냉장고 탭으로 가서, 평소처럼 고치고 [다 맞아요]
  await mission(page, '실제 냉장고').getByRole('button', { name: '확인하기' }).click();
  await expect(page.locator('#page-storage')).toHaveClass(/active/);
  await expect(page.locator('#fridgeCheckBar')).toBeVisible();
  await page.locator('#fcDone').click();
  await expect(page.locator('#page-home')).toHaveClass(/active/);
  await expect(mission(page, '실제 냉장고')).toContainText('했어요');
  // 3개 다 하면 축하 창이 떠요. 닫고 나서 아래 탭을 눌러요
  await expect(modal(page).locator('#celeUses')).toContainText('얼음 2개를 받았어요', { timeout: 15_000 });
  await modal(page).getByRole('button', { name: '좋아요' }).click();

  await tab(page, '홈');
  await expect(page.locator('#homeMission .ms-uses')).toContainText(/남은 얼음\s*22개/, { timeout: 15_000 });
  await expect(page.locator('#homeMission .ms-head')).toContainText('얼음 2개를 받았어요');

  // 횟수는 서버가 세요. 새로 고침해도 그대로예요
  await waitSaved(page);
  await page.reload();
  await tab(page, '홈');
  await expect(page.locator('#homeMission .ms-uses')).toContainText(/남은 얼음\s*22개/, { timeout: 15_000 });
});

test('빈 냉장고에서는 미션 대신 채우기 안내가 나와요', async ({ page }) => {
  await signUp(page);
  await expect(page.locator('#page-home')).toContainText('새로 사는 것부터 넣어 주세요');
  await expect(page.locator('#page-home .ms-row:visible')).toHaveCount(0);
});

test('미션 3번은 냉장고 탭에서 이름·소비기한까지 제대로 고치고 끝내요', async ({ page }) => {
  await signUp(page);
  await addIngredient(page, '두부');
  await pickSeasonings(page);
  await mission(page, '오늘 사용한 재료').getByRole('button', { name: '확인하기' }).click();
  await modal(page).getByRole('button', { name: '오늘은 사용한 재료가 없어요' }).click();

  await mission(page, '실제 냉장고').getByRole('button', { name: '확인하기' }).click();
  const bar = page.locator('#fridgeCheckBar');
  await expect(bar).toBeVisible();

  // 냉장고 탭의 재료 창 그대로: 이름과 소비기한을 바로 바꿔요
  await page.locator('#storageList .food-info').filter({ hasText: '두부' }).click();
  await modal(page).locator('#itemExpiry').fill('2030-01-01');
  await modal(page).locator('#itemName').fill('연두부');
  await modal(page).locator('#itemName').blur();
  await modal(page).getByRole('button', { name: '다 했어요' }).click();
  await expect(page.locator('#storageList')).toContainText('연두부');

  // 고쳐도 미션은 [다 맞아요]를 눌러야 끝나요
  await expect(bar).toBeVisible();
  await page.locator('#fcDone').click();
  await expect(mission(page, '실제 냉장고')).toContainText('했어요');
  await modal(page).getByRole('button', { name: '좋아요' }).click();
  await tab(page, '냉장고');
  await expect(bar).toBeHidden();
});

test('레시피 없이 요리했어요: 바로 쓴 재료를 고르고, 미션 2번엔 [재료 고치기]가 없어요', async ({ page }) => {
  await signUp(page);
  await addIngredient(page, '두부', 2);
  await pickSeasonings(page);

  await mission(page, '오늘 사용한 재료').getByRole('button', { name: '확인하기' }).click();
  await modal(page).getByRole('button', { name: '요리했어요' }).click();
  await modal(page).getByRole('button', { name: '레시피 없이 기록하기' }).click();

  // 쓴 재료 고르기 창이 바로 열려요
  await expect(modal(page)).toContainText('오늘 쓴 재료 고치기');
  await modal(page).getByRole('button', { name: '+ 쓴 재료 더 고르기' }).click();
  await modal(page).getByRole('button', { name: /두부/ }).click();
  await modal(page).getByRole('button', { name: '이렇게 고치기' }).click();

  const row2 = mission(page, '오늘 사용한 재료');
  await expect(row2).toContainText('했어요');
  await expect(row2.getByRole('button', { name: '재료 고치기' })).toHaveCount(0);
  await tab(page, '냉장고');
  await expect(page.locator('#storageList .food-row').filter({ hasText: '두부' })).toContainText(/1\s?(개|모)/);
});

// ── 2026-12-18 사용자 제보: 장보기·요리로 미션이 끝나는지 헷갈림 ──
async function addShopping(page, name) {
  await tab(page, '장보기');
  await page.getByRole('button', { name: '＋ 직접 넣기' }).click();
  await modal(page).getByPlaceholder('예: 우유').fill(name);
  await modal(page).getByRole('button', { name: '장보기에 넣기' }).click();
  await expect(page.locator('#shoppingList')).toContainText(name);
}

test('장보기 [샀어요]만 눌러도 미션 1번이 끝나고, 같은 알림에서 알려 줘요', async ({ page }) => {
  await signUp(page);
  await addIngredient(page, '두부');
  await pickSeasonings(page);
  // 오늘 1번을 아직 안 한 상태로 만들려고, 재료 넣기는 어제 한 것처럼 지워요
  await page.evaluate(() => { delete ledger.missions[datePlus(0)]; renderAll(); });
  await expect(mission(page, '새로 들어온 재료')).toContainText('[샀어요]를 눌러도');

  await addShopping(page, '계란');
  await expect(page.locator('#shopMissionHint')).toContainText('미션');
  await page.locator('.shopping-row').filter({ hasText: '계란' }).getByRole('button', { name: '샀어요' }).click();
  await expect(page.locator('#toast')).toContainText('오늘 미션 1개 끝');
  await expect(page.locator('#shopMissionHint')).toBeEmpty();

  await tab(page, '홈');
  await expect(mission(page, '새로 들어온 재료')).toContainText('했어요');
});

test('[버렸어요]도 미션 2번(사용한 재료)으로 쳐요', async ({ page }) => {
  await signUp(page);
  await addIngredient(page, '두부');
  await addIngredient(page, '양파');
  await pickSeasonings(page);
  await tab(page, '냉장고');
  await page.getByRole('button', { name: '두부 남은 양 바꾸기' }).click();
  await modal(page).getByRole('button', { name: '상해서 버렸어요' }).click();
  await tab(page, '홈');
  await expect(mission(page, '오늘 사용한 재료')).toContainText('했어요');
});

test('[요리했어요]는 바로 줄이지 않고, 만든 요리를 먼저 골라요', async ({ page }) => {
  await signUp(page);
  await addIngredient(page, '두부', 2);
  // 직접 쓴 레시피를 만드는 중으로 (03-recipe-cook 과 같은 방법)
  await tab(page, '레시피');
  await page.getByRole('button', { name: '링크 없이 직접 쓰기' }).click();
  await page.locator('#reName').fill('두부조림');
  await page.locator('#reIng').fill('두부 1모\n대파 1대');
  await page.locator('#reSea').fill('간장 2큰술');
  await page.locator('#reSteps').fill('두부를 썰어요\n졸여요');
  await page.getByRole('button', { name: '레시피북에 넣기' }).click();
  await modal(page).getByRole('button', { name: '이렇게 저장' }).click();
  await modal(page).getByRole('button', { name: '이 요리 만들기' }).click();
  await page.evaluate(() => closeModal());
  await pickSeasonings(page);

  await mission(page, '오늘 사용한 재료').getByRole('button', { name: '확인하기' }).click();
  await modal(page).getByRole('button', { name: '요리했어요' }).click();
  await expect(modal(page)).toContainText('오늘 뭐 만들었어요?');
  const pick = modal(page).locator('.pick-row').filter({ hasText: '두부조림' });
  await expect(pick).toContainText('만드는 중');
  await pick.click();
  // 별점 창 안에 미션이 끝났다고 적혀 있어요
  await expect(modal(page)).toContainText('오늘 미션 1개 끝');
});

test('가족 중 한 명이 미션을 하면 같은 냉장고 가족도 끝난 걸로 보여요', async ({ browser }) => {
  const ctxA = await browser.newContext();
  const ctxB = await browser.newContext();
  const a = await ctxA.newPage();
  const b = await ctxB.newPage();

  await signUp(a);
  await addIngredient(a, '두부');
  await pickSeasonings(a);
  await waitSaved(a);
  await a.locator('#menuBtn').click();
  await a.getByRole('button', { name: /가족 초대하기/ }).click();
  const codeEl = a.locator('#obCode');
  await expect(codeEl).toHaveText(/^[A-Z0-9]{3}\s?[A-Z0-9]{3}$/, { timeout: 15_000 });
  const code = (await codeEl.innerText()).replace(/\s/g, '');
  await a.locator('#obInviteLater').click();

  await signUp(b);
  await b.locator('#menuBtn').click();
  await b.getByRole('button', { name: /초대 코드 넣기/ }).click();
  await b.locator('#inviteCode').fill(code);
  await b.locator('[data-screen="code"]').getByRole('button', { name: '다음' }).click();
  await b.locator('#obJoinName').fill('짝꿍');
  await b.locator('#obJoinBtn').click();
  await expect(b.locator('#onboard')).not.toHaveClass(/show/, { timeout: 15_000 });

  // B가 오늘 사용한 재료 미션을 해요
  await tab(b, '홈');
  await mission(b, '오늘 사용한 재료').getByRole('button', { name: '확인하기' }).click();
  await modal(b).getByRole('button', { name: '오늘은 사용한 재료가 없어요' }).click();
  await waitSaved(b);

  // A에게도 끝난 걸로 보이고, 누가 했는지 작게 보여요
  await a.reload();
  await tab(a, '홈');
  await expect(mission(a, '오늘 사용한 재료')).toContainText('했어요');
  await expect(mission(a, '오늘 사용한 재료')).toContainText('짝꿍님이 했어요');
  await ctxA.close();
  await ctxB.close();
});

// ── 2026-12-31 사용자 결정: 100P 대신 횟수 ──
const steps = (page, day) => page.evaluate(async d => {
  const out = [];
  for (const s of ['new', 'used', 'check', 'check']) {
    const { data, error } = await sb.rpc('record_mission_step', { p_household_id: currentHouseholdId, p_step: s, p_day: d });
    out.push(error ? { error: error.message } : data);
  }
  return out;
}, day);
const extra = hid => sql(`select coalesce((select left_count from public.ai_extra where household_id = '${hid}'), 0)`);

test('선물은 냉장고마다 하루 한 번이고, 미션으로는 40개까지만 모여요', async ({ page }) => {
  await signUp(page);
  const hid = await page.evaluate(() => currentHouseholdId);
  const r = await steps(page, null);
  expect(r[1].gift).toBeNull();
  expect(r[2]).toMatchObject({ ok: true, steps_done: 3, gift: 2, day_earned: true });
  expect(r[3]).toMatchObject({ gift: null, day_earned: true });
  expect(extra(hid)).toBe('2');

  // 거의 가득 찼으면 남은 자리만큼만
  sql(`update public.ai_extra set left_count = 39 where household_id = '${hid}'`);
  const y = await page.evaluate(() => kstDay(Date.now() - 864e5));
  expect((await steps(page, y))[2].gift).toBe(1);
  expect(extra(hid)).toBe('40');
});

test('매달 주는 얼음을 먼저 쓰고, 다 쓰면 모은 얼음을 써요. 둘 다 없으면 못 써요', async ({ page }) => {
  await signUp(page);
  const hid = await page.evaluate(() => currentHouseholdId);
  await steps(page, null);
  // 레시피든 사진이든 같은 얼음에서 빠져요
  const use = (kind = 'receipt') => page.evaluate(async kind => {
    const id = crypto.randomUUID();
    const a = (await sb.rpc('ai_credit_start', { p_household_id: currentHouseholdId, p_kind: kind, p_request_id: id })).data;
    if (!a.ok) return a;
    const b = (await sb.rpc('ai_credit_finish', { p_request_id: id })).data;
    await sb.rpc('ai_credit_finish', { p_request_id: id });   // 같은 요청이 두 번 와도 한 번만 빠져요
    return b;
  }, kind);
  for (let i = 0; i < 19; i++) expect(await use(i % 2 ? 'recipe' : 'receipt')).toMatchObject({ ok: true, left: 21 - i });
  expect(await use()).toMatchObject({ ok: true, left: 2, used: 20, extra: 2 });
  expect(await use('recipe')).toMatchObject({ ok: true, left: 1, used: 20, extra: 1 });
  expect(await use()).toMatchObject({ ok: true, left: 0, used: 20, extra: 0 });
  expect(await use()).toMatchObject({ ok: false, left: 0 });
  expect(await use('recipe')).toMatchObject({ ok: false, left: 0 });
  expect(extra(hid)).toBe('0');

  // 다 썼으면 화면에도 바로 보여요
  await page.reload();
  await tab(page, '냉장고');
  await expect(page.locator('#storageCredits')).toContainText('다시 채워져요', { timeout: 15_000 });
});

test('모은 얼음 표와 선물 함수는 앱에서 직접 못 바꿔요', async ({ page }) => {
  await signUp(page);
  const r = await page.evaluate(async () => {
    const give = await sb.rpc('nk_give_uses', { p_household_id: currentHouseholdId, p_source: 'mission', p_key: 'x', p_gift: 'friend' });
    const take = await sb.rpc('nk_take_use', { p_household_id: currentHouseholdId, p_limit: 20 });
    const read = await sb.from('ai_extra').select('*');
    const write = await sb.from('ai_extra').insert({ household_id: currentHouseholdId, left_count: 99 });
    const gifts = await sb.from('ai_gifts').select('*');
    return [give, take, read, write, gifts].map(x => !!x.error);
  });
  expect(r).toEqual([true, true, true, true, true]);
});

// 2027-01-01: 그림 주소가 그대로라 새 얼음 그림을 넣어도 휴대폰에 옛 그림이 한 번 더 보였어요.
// 화면이 쓰는 얼음 주소와 미리 받아 두는 주소가 다르면 인터넷이 끊겼을 때 그림이 안 보여요.
test('얼음 그림은 화면과 미리 받기 목록이 같은 주소를 써요', async ({ request }) => {
  const html = await (await request.get('/index.html')).text();
  const sw = await (await request.get('/service-worker.js')).text();
  const used = [...new Set(html.match(/\/icons\/3d\/ice\.webp[^"]*/g))];
  expect(used).toHaveLength(1);
  expect(used[0]).toMatch(/\?v=\d+$/);
  expect(sw).toContain(`'${used[0]}'`);
  expect((await request.get(used[0])).ok()).toBe(true);
});
