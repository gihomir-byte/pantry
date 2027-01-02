import { test, expect, signUp, addIngredient, waitSaved, tab, foodRow, closeFirstTimePopup, allowConsoleError } from './helpers.mjs';

const modal = page => page.locator('#modalContent');

test('재료를 눌러 자세히 보고, 소비기한을 고치면 저장돼요', async ({ page }) => {
  await signUp(page);
  await addIngredient(page, '우유');
  await foodRow(page, '우유').locator('.food-info').click();
  await expect(modal(page)).toContainText('소비기한');
  await expect(modal(page).locator('#itemExpiry')).toHaveValue('');

  // [고치기]를 따로 누르지 않고 바로 고쳐요. 바꾸면 바로 저장돼요
  await modal(page).locator('#itemExpiry').fill('2030-01-15');

  // 다시 열어도 바뀐 날짜가 보여요 (새로 고침해도)
  await waitSaved(page);
  await page.reload();
  await tab(page, '냉장고');
  await foodRow(page, '우유').locator('.food-info').click();
  await expect(modal(page).locator('#itemExpiry')).toHaveValue('2030-01-15');
});

test('재료 그림이나 이름을 눌러도 자세히 보기가 열려요', async ({ page }) => {
  await signUp(page);
  await addIngredient(page, '두부');
  await foodRow(page, '두부').locator('b').click();
  await expect(modal(page)).toContainText('두부');
  await page.evaluate(() => closeModal());
  await foodRow(page, '두부').locator('.food-icon').click();
  await expect(modal(page)).toContainText('남은 양');
});

test('재료를 지우면 목록에서 사라지고 되돌릴 수 있어요', async ({ page }) => {
  await signUp(page);
  await addIngredient(page, '양파', 3);
  await foodRow(page, '양파').locator('.food-info').click();
  await modal(page).getByRole('button', { name: '이 재료 지우기' }).click();
  await expect(foodRow(page, '양파')).toHaveCount(0);
  await page.getByRole('button', { name: '되돌리기' }).first().click();
  await expect(foodRow(page, '양파')).toHaveCount(1);
});

test('직접 넣기에서 어떻게 셀지(개수·인분·요리 횟수) 고르면 그대로 저장돼요', async ({ page }) => {
  await signUp(page);
  await tab(page, '냉장고');
  await page.getByRole('button', { name: /직접 넣기/ }).first().click();
  await page.locator('#ingName').fill('쌀');
  const pick = page.locator('#ingModePick');
  // 쌀은 앱이 인분을 먼저 골라 두고, 기준을 한 줄로 알려 줘요
  await expect(pick.getByRole('button', { name: '인분' })).toHaveClass(/on/);
  await expect(page.locator('#ingModeNote')).toContainText('1인분');
  // 요리 횟수로 바꿔서 넣어요
  await pick.getByRole('button', { name: '요리 횟수' }).click();
  await expect(pick.getByRole('button', { name: '요리 횟수' })).toHaveClass(/on/);
  // "얼마나 있어요?" 칸도 요리 횟수로 바뀌어요
  await expect(page.locator('#ingQtyLbl')).toHaveText('요리 몇 번쯤 할 수 있어요?');
  await expect(page.locator('#ingQtyWord')).toHaveText('번');
  await page.locator('#ingQty').fill('3');
  await page.getByRole('button', { name: '냉장고에 넣기' }).click();
  await expect(page.locator('#ingName')).toBeHidden();
  await closeFirstTimePopup(page);

  // 새로 고침해도 자세히 보기에서 요리 횟수가 골라져 있어요
  await waitSaved(page);
  await page.reload();
  await tab(page, '냉장고');
  await foodRow(page, '쌀').locator('.food-info').click();
  await expect(modal(page).locator('.mode-pick:not(.cat-pick) button.on')).toHaveText('요리 횟수');
  await expect(modal(page)).toContainText('요리 3번');
});

test('직접 넣기에서 인분을 고르면 몇 인분인지 적고, 개수로 돌아가면 처음 숫자로 돌아와요', async ({ page }) => {
  await signUp(page);
  await tab(page, '냉장고');
  await page.getByRole('button', { name: /직접 넣기/ }).first().click();
  await page.locator('#ingName').fill('쌀');
  await expect(page.locator('#ingQtyLbl')).toHaveText('몇 인분쯤 있어요?');
  await page.locator('#ingModePick').getByRole('button', { name: '무게' }).click();
  await expect(page.locator('#ingQtyLbl')).toHaveText('얼마나 있어요?');
  await expect(page.locator('#ingQty')).toHaveValue('1');
  await expect(page.locator('select[name=unit]')).toBeVisible();
  await expect(page.locator('#ingQtyWord')).toBeHidden();
});

test('화면 확대가 막혀 있어요: [+]를 빨리 두 번 누르거나 두 손가락으로 벌려도 안 커져요', async ({ page }) => {
  await signUp(page);
  // 밀기만 되고, 두 번 눌러 키우기·두 손가락 키우기는 꺼져 있어야 해요
  const html = await page.evaluate(() => getComputedStyle(document.documentElement).touchAction);
  expect(html).toBe('pan-x pan-y');
  const vp = await page.locator('meta[name=viewport]').getAttribute('content');
  expect(vp).toContain('user-scalable=no');
  expect(vp).toContain('maximum-scale=1');
});

test('창이 떠 있으면 끌어도 새로 고침되지 않게 막아요', async ({ page }) => {
  await signUp(page);
  const pull = () => page.evaluate(() => getComputedStyle(document.documentElement).overscrollBehaviorY);
  await tab(page, '냉장고');
  await page.getByRole('button', { name: /직접 넣기/ }).first().click();
  await expect(page.locator('#ingName')).toBeVisible();
  expect(await pull()).toBe('none');
  await page.evaluate(() => closeModal());
  await expect.poll(pull).toBe('auto');
});

test('자세히 보기에서 단위를 팩에서 개로 바꾸고 개수를 맞추면 그대로 저장돼요', async ({ page }) => {
  await signUp(page);
  await tab(page, '냉장고');
  await page.getByRole('button', { name: /직접 넣기/ }).first().click();
  await page.locator('#ingName').fill('짜파게티');
  await page.locator('select[name=unit]').selectOption('팩');
  await page.getByRole('button', { name: '냉장고에 넣기' }).click();
  await expect(page.locator('#ingName')).toBeHidden();
  await closeFirstTimePopup(page);

  await foodRow(page, '짜파게티').locator('.food-info').click();
  await expect(modal(page).locator('.unit-pick')).toHaveValue('팩');
  // 단위를 개로 고르면 바로 "몇 개 있어요?"를 물어요
  await modal(page).locator('.unit-pick').selectOption('개');
  await expect(modal(page)).toContainText('몇 개 있어요?');
  await expect(modal(page).locator('.stepper .unit-pick')).toHaveValue('개');
  await modal(page).locator('#countValue').fill('5');
  await modal(page).getByRole('button', { name: '이렇게 바꾸기' }).click();
  await expect(foodRow(page, '짜파게티').locator('.lv-btn')).toContainText('5개');

  // 새로 고침해도 개로 남아 있어요
  await waitSaved(page);
  await page.reload();
  await tab(page, '냉장고');
  await expect(foodRow(page, '짜파게티').locator('.lv-btn')).toContainText('5개');
  // 목록에서 양 버튼을 눌러도 단위를 바꿀 수 있어요
  await foodRow(page, '짜파게티').locator('.lv-btn').click();
  await expect(modal(page).locator('.stepper .unit-pick')).toHaveValue('개');
});

test('요리 횟수로 세는 재료는 횟수를 숫자로 직접 고칠 수 있어요', async ({ page }) => {
  await signUp(page);
  await tab(page, '냉장고');
  await page.getByRole('button', { name: /직접 넣기/ }).first().click();
  await page.locator('#ingName').fill('냉면사리');
  await page.locator('#ingModePick').getByRole('button', { name: '요리 횟수' }).click();
  await page.locator('#ingQty').fill('5');
  await page.getByRole('button', { name: '냉장고에 넣기' }).click();
  await expect(page.locator('#ingName')).toBeHidden();
  await closeFirstTimePopup(page);
  await expect(foodRow(page, '냉면사리').locator('.lv-btn')).toContainText('요리 5번');

  // "3번 넘게"처럼 대충 고르는 대신 숫자를 맞춰요 (처음 횟수보다 많아도 돼요)
  await foodRow(page, '냉면사리').locator('.lv-btn').click();
  await expect(modal(page)).toContainText('요리 1번은');
  await modal(page).locator('#countValue').fill('8');
  await modal(page).getByRole('button', { name: '이렇게 바꾸기' }).click();
  await expect(foodRow(page, '냉면사리').locator('.lv-btn')).toContainText('요리 8번');

  await waitSaved(page);
  await page.reload();
  await tab(page, '냉장고');
  await expect(foodRow(page, '냉면사리').locator('.lv-btn')).toContainText('요리 8번');
});

test('재료를 누르면 바로 고치는 화면이 열리고, 칸을 바꾸면 바로 저장돼요', async ({ page }) => {
  await signUp(page);
  await addIngredient(page, '콜라');
  await foodRow(page, '콜라').locator('.food-info').click();

  // 보관 장소: 버튼 하나만 누르면 바로 바뀌어요
  await modal(page).locator('.loc-pick').getByRole('button', { name: '냉동', exact: true }).click();
  await expect(modal(page).locator('.loc-pick button.on')).toHaveText('냉동');

  // 소비기한·이름·메모도 같은 화면에서 바로 고쳐요
  await modal(page).locator('#itemExpiry').fill('2030-01-15');
  await modal(page).locator('#itemName').fill('제로콜라');
  await modal(page).locator('#itemNote').fill('편의점');
  await modal(page).locator('#itemNote').blur();
  await modal(page).getByRole('button', { name: '다 했어요' }).click();
  await expect(foodRow(page, '제로콜라')).toHaveCount(1);

  // 새로 고침해도 그대로예요
  await waitSaved(page);
  await page.reload();
  await tab(page, '냉장고');
  await foodRow(page, '제로콜라').locator('.food-info').click();
  await expect(modal(page).locator('.loc-pick button.on')).toHaveText('냉동');
  await expect(modal(page).locator('#itemExpiry')).toHaveValue('2030-01-15');
  await expect(modal(page).locator('#itemNote')).toHaveValue('편의점');
});

test('재료 창에서 바로 [다 썼어요]를 누르면 목록에서 빠지고, 되돌릴 수 있어요', async ({ page }) => {
  await signUp(page);
  await addIngredient(page, '콜라');
  const usedUp = async () => {
    await foodRow(page, '콜라').locator('.food-info').click();
    await modal(page).getByRole('button', { name: '다 썼어요', exact: true }).click();
    await expect(page.locator('#toast')).toContainText('콜라를 다 썼어요');
    await expect(foodRow(page, '콜라')).toHaveCount(0);
  };
  await usedUp();
  await page.locator('#toast').getByRole('button', { name: '되돌리기' }).click();
  await expect(foodRow(page, '콜라')).toHaveCount(1);

  // 다시 다 쓰고 새로 고침해도 빠진 그대로예요
  await usedUp();
  await waitSaved(page);
  await page.reload();
  await tab(page, '냉장고');
  await expect(foodRow(page, '콜라')).toHaveCount(0);
});

test('저장이 서버로 가는 동안 이름을 고쳐도 새로 고침하면 그대로예요', async ({ page }) => {
  await signUp(page);
  await addIngredient(page, '휘핑크림');
  await waitSaved(page);
  // 첫 저장을 붙잡아 두고, 그 사이에 이름을 고쳐요 (사용자 제보 2026-12-25)
  let release, started;
  const held = new Promise(r => { release = r; });
  const onWay = new Promise(r => { started = r; });
  let first = true;
  await page.route('**/rpc/save_household_patch', async route => {
    if (first) { first = false; started(); await held; }
    await route.continue();
  });
  await foodRow(page, '휘핑크림').locator('.food-info').click();
  await modal(page).locator('.loc-pick').getByRole('button', { name: '냉동', exact: true }).click();
  await onWay;
  await modal(page).locator('#itemName').fill('생크림');
  await modal(page).locator('#itemName').blur();
  release();
  await modal(page).getByRole('button', { name: '다 했어요' }).click();
  await waitSaved(page);
  await page.reload();
  await tab(page, '냉장고');
  await expect(foodRow(page, '생크림')).toHaveCount(1);
  await expect(foodRow(page, '휘핑크림')).toHaveCount(0);
});

test('고치자마자 다른 앱으로 가서 저장이 끊겨도, 돌아오면 다시 저장돼요', async ({ page }) => {
  allowConsoleError(page, /가족 데이터 저장 오류/);
  await signUp(page);
  await addIngredient(page, '휘핑크림');
  await waitSaved(page);
  const hide = on => page.evaluate(v => {
    Object.defineProperty(document, 'hidden', { configurable: true, get: () => v });
    document.dispatchEvent(new Event('visibilitychange'));
  }, on);
  let cut = 0;
  await page.route('**/rpc/save_household_patch', route => { cut++; return route.abort(); });
  await foodRow(page, '휘핑크림').locator('.food-info').click();
  await modal(page).locator('#itemName').fill('생크림');
  await hide(true);
  await expect.poll(() => cut).toBeGreaterThan(0);
  await expect.poll(() => page.evaluate(() => nkSaveFailed)).toBe(true);
  await page.unroute('**/rpc/save_household_patch');
  await hide(false);
  await expect.poll(() => page.evaluate(() => nkSaveFailed)).toBe(false);
  await page.reload();
  await tab(page, '냉장고');
  await expect(foodRow(page, '생크림')).toHaveCount(1);
});

test('재료 이름을 다 지우고 닫으면 원래 이름으로 남아요', async ({ page }) => {
  await signUp(page);
  await addIngredient(page, '휘핑크림');
  await foodRow(page, '휘핑크림').locator('.food-info').click();
  const name = modal(page).locator('#itemName');
  await name.press('End');
  for (let i = 0; i < 4; i++) await name.press('Backspace');
  await expect(name).toHaveValue('');
  await modal(page).getByRole('button', { name: '다 했어요' }).click();
  await expect(foodRow(page, '휘핑크림')).toHaveCount(1);
});

test('재료 그림은 재료에 맞고, 그림이 없으면 첫 글자가 나와요', async ({ page }) => {
  await page.goto('/');
  const got = await page.evaluate(() => ['콩나물', '삼겹살', '목살', '돼지고기', '만두', '떡갈비', '우유', '소금', '고사리', '떡국떡', '모닝빵', '크래미', '꽃게', { name: '두릅', category: '채소' }, { name: '처음보는것', category: '기타' }]
    .map(n => { const h = ingredientIcon(n); return [(h.match(/food\/(\w+)\.svg/) || [])[1] || '글자', (h.match(/tone-\w+/) || [''])[0]]; }));
  // 바탕색은 그림이 없는 첫 글자에만 있어요 (사용자 결정 2026-12-25)
  expect(got).toEqual([['bean_sprout', ''], ['pork_belly', ''], ['steak_beef', ''], ['pork', ''], ['dumpling', ''], ['ground_beef', ''],
    ['milk', ''], ['salt', ''], ['bracken', ''], ['rice_cake', ''], ['bread', ''], ['crab_stick', ''], ['crab', ''], ['글자', 'tone-veg'], ['글자', '']]);
  // 규칙에 적힌 그림 파일이 모두 있고, 옛 선 그림이 섞여 있지 않아야 해요
  const files = await page.evaluate(() => [...new Set([...FOOD_ICON_RULES, ...DISH_ICON_RULES].map(r => r[1]).concat(Object.values(DISH_KIND_ICON), 'frying_pan').filter(Boolean))]);
  for (const f of files) {
    const res = await page.request.get(`/icons/food/${f}.svg`);
    expect(res.headers()['content-type'], f).toContain('svg');
    expect(await res.text(), f).toContain('viewBox="0 0 96 96"');
  }
});
