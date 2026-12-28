// 2026-12-28 앱 전체 점검에서 찾은 자잘한 오류들
import { test, expect, signUp, addIngredient, tab, foodRow, waitSaved } from './helpers.mjs';

test('다 썼다고 하면 장보기에 넣었다는 틀린 말을 하지 않아요', async ({ page }) => {
  await signUp(page);
  await addIngredient(page, '우유');
  await page.evaluate(() => pickLevel(inventory[0].id, 0));
  await expect(page.locator('#toast')).toContainText('우유를 다 썼어요');
  await expect(page.locator('#toast')).not.toContainText('장보기');
  expect(await page.evaluate(() => shopping.length)).toBe(0);
});

test('요리 뒤 다 쓴 양념을 누르면 정말 장보기에 들어가고, 레시피를 지우면 앞으로의 식단에서도 빠져요', async ({ page }) => {
  await signUp(page);
  await page.evaluate(() => {
    inventory.push({ id: 'a1', name: '계란', qty: 10, unit: '개', category: '유제품', location: '냉장' });
    recipes = normRecipes([{ id: 'r1', name: '계란찜', ingredients: [['계란', 2, '개']], seasonings: [['소금', 1, '작은술']], steps: ['쪄요'] }]);
    pantry.setup = true; pantry.items = { 소금: 'have' };
    mealPlan[datePlus(0)] = { recipeId: 'r1', name: '계란찜', done: false };
    mealPlan[datePlus(1)] = { recipeId: 'r1', name: '계란찜', done: false };
    save(); renderAll();
    openCookConfirm('r1'); closeModal(); openCookEdit();
  });
  await page.locator('#modalContent .chip', { hasText: '소금' }).click();
  await page.getByRole('button', { name: '이렇게 고치기' }).click();
  await expect(page.locator('#toast')).toContainText('장보기에 넣었어요');
  expect(await page.evaluate(() => shopping.map(x => x.name))).toEqual(['소금']);

  const before = await page.evaluate(() => { mealPlan[datePlus(0)].done = true; save(); return [datePlus(0), datePlus(1)]; });
  await page.evaluate(() => deleteRecipe('r1'));
  expect(await page.evaluate(() => Object.keys(mealPlan))).toEqual([before[0]]); // 해 먹은 날은 기록으로 남아요
  await page.evaluate(() => undoLast());
  expect(await page.evaluate(() => Object.keys(mealPlan).sort())).toEqual(before);
});

test('고기를 이름만 적고 넣으면 1g이 아니라 요리 1번쯤으로 보여요', async ({ page }) => {
  await signUp(page);
  await addIngredient(page, '삼겹살');
  await expect(foodRow(page, '삼겹살')).not.toContainText('1g');
  await expect(foodRow(page, '삼겹살')).toContainText('요리');
  await addIngredient(page, '목살', 600);
  expect(await page.evaluate(() => inventory.find(x => x.name === '목살')).then(x => [x.qty, x.unit])).toEqual([600, 'g']);
});

test('이름이 아주 길어도 남은 양 버튼이 화면 밖으로 안 나가요', async ({ page }) => {
  await page.setViewportSize({ width: 320, height: 640 });
  await signUp(page);
  await page.evaluate(() => {
    pantry.setup = true;
    [['아주아주긴이름의유기농무항생제닭가슴살', -1], ['유기농무항생제동물복지방사유정란대란', 1], ['두부', 0]].forEach(([name, d]) =>
      inventory.push({ id: uid(), name, qty: 1, unit: '팩', category: '기타', location: '냉장', expiry: datePlus(d) }));
    save(); renderAll();
  });
  const outside = sel => page.locator(sel).evaluateAll(els => els.filter(e => e.offsetParent && e.getBoundingClientRect().right > innerWidth + 0.5).length);
  await tab(page, '홈');
  expect(await outside('#homeExpiry *')).toBe(0);
  await tab(page, '냉장고');
  expect(await outside('#storageList *')).toBe(0);
  await page.evaluate(() => openExpiredSheet());
  expect(await page.locator('#modalContent').evaluate(m => [...m.querySelectorAll('*')].filter(e => e.getBoundingClientRect().right > m.getBoundingClientRect().right + 0.5).length)).toBe(0);
});

test('냉장고를 바꾸면 찾던 글자와 고른 종류가 비워져요', async ({ page }) => {
  await signUp(page);
  await addIngredient(page, '두부');
  await waitSaved(page);
  await page.locator('#searchInput').fill('두부');
  await page.locator('#categoryTabs').getByRole('button', { name: '채소' }).click();
  await page.evaluate(async () => { const { data } = await sb.rpc('create_fridge', { p_name: '둘째' }); await switchFridge(data); });
  await addIngredient(page, '사과');
  await expect(page.locator('#searchInput')).toHaveValue('');
  await expect(foodRow(page, '사과')).toHaveCount(1);
});

test('가계부 분류 이름이 다른 화면과 같아요', async ({ page }) => {
  await signUp(page);
  await page.evaluate(() => { ledger.purchases.push({ id: 'p', name: '삼겹살', category: '육류', price: 9000, date: datePlus(0) }); save(); navigate('ledger'); });
  await expect(page.locator('#ledgerBody')).toContainText('고기·생선');
  await expect(page.locator('#ledgerBody')).not.toContainText('육류');
});

test('냉장고가 있는 사람이 틀린 초대 링크를 열면 틀렸다고 알려 줘요', async ({ page }) => {
  await signUp(page);
  await page.goto('/?invite=ABCDEF');
  await expect(page.locator('#toast')).toContainText('초대장이 맞지 않아요', { timeout: 15_000 });
  await expect(page.locator('#onboard')).not.toHaveClass(/show/);
  expect(await page.evaluate(() => localStorage.getItem('nk_invite'))).toBeNull();
});
