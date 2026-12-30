import { test, expect, signUp, waitSaved, tab, foodRow, addIngredient } from './helpers.mjs';

const modal = page => page.locator('#modalContent');

async function addShopping(page, name, amount) {
  await tab(page, '장보기');
  await page.getByRole('button', { name: '＋ 직접 넣기' }).click();
  await modal(page).getByPlaceholder('예: 우유').fill(name);
  if (amount) await modal(page).getByPlaceholder('예: 1팩').fill(amount);
  await modal(page).getByRole('button', { name: '장보기에 넣기' }).click();
  await expect(page.locator('#shoppingList')).toContainText(name);
}

test('장보기에 넣고 [샀어요]를 누르면 냉장고로 들어가요', async ({ page }) => {
  await signUp(page);
  await addShopping(page, '계란', '1판');
  await expect(page.locator('#shopListTitle')).toHaveText('살 재료 1개');

  const row = page.locator('.shopping-row').filter({ hasText: '계란' });
  await row.getByRole('button', { name: '샀어요' }).click();

  await expect(page.locator('#shoppingList')).not.toContainText('계란');
  await tab(page, '냉장고');
  await expect(foodRow(page, '계란')).toHaveCount(1);
});

test('살 재료 모두 지우기는 확인한 뒤 지우고 되돌릴 수 있어요', async ({ page }) => {
  await signUp(page);
  await addShopping(page, '대파');
  await addShopping(page, '양파');
  await page.getByRole('button', { name: /살 재료 모두 지우기/ }).click();
  await modal(page).getByRole('button', { name: /지우기|지울게요/ }).last().click();
  await expect(page.locator('#shoppingList')).not.toContainText('대파');
  await page.getByRole('button', { name: '되돌리기' }).first().click();
  await expect(page.locator('#shoppingList')).toContainText('대파');
  await expect(page.locator('#shoppingList')).toContainText('양파');
});

// 다 쓴 재료를 장보기에서 추천하기 (사용자 요청 2026-12-30)
const soonRow = (page, name) => page.locator('#buySoon .shopping-row').filter({ hasText: name });

async function useUp(page, name) {
  await tab(page, '냉장고');
  await page.evaluate(n => pickLevel(inventory.find(x => x.name === n).id, 0), name);
  await expect(foodRow(page, name)).toHaveCount(0);
}

test('다 쓴 재료는 [미리 사 두면 좋아요] 맨 위에 나오고, [담기]를 눌러야 장보기에 들어가요', async ({ page }) => {
  await signUp(page);
  await addIngredient(page, '두부', 10);
  await addIngredient(page, '계란', 10);
  await page.evaluate(() => pickLevel(inventory.find(x => x.name === '두부').id, 10));
  await useUp(page, '계란');

  await tab(page, '장보기');
  const rows = page.locator('#buySoon .shopping-row');
  await expect(rows).toHaveCount(2);
  await expect(rows.first()).toContainText('계란');
  await expect(rows.first()).toContainText('오늘 다 썼어요');
  await expect(page.locator('#shoppingList')).not.toContainText('계란');

  await soonRow(page, '계란').getByRole('button', { name: '담기' }).click();
  await expect(page.locator('#shoppingList')).toContainText('계란');
  await expect(soonRow(page, '계란')).toHaveCount(0);

  // 사서 냉장고에 들어가면 추천에서도 빠져 있어요
  await page.locator('#shoppingList .shopping-row').filter({ hasText: '계란' }).getByRole('button', { name: '샀어요' }).click();
  await expect(page.locator('#shoppingList')).not.toContainText('계란');
  await expect(soonRow(page, '계란')).toHaveCount(0);
});

test('[안 살래요]를 누른 재료는 일주일이 지나도 안 나오고, 다시 사서 또 다 쓰면 나와요', async ({ page }) => {
  await signUp(page);
  await addIngredient(page, '계란', 10);
  await useUp(page, '계란');
  // 12일 전에 사서 10일 전에 다 쓴 걸로 (산 날이 다 쓴 날보다 뒤면 다시 산 것으로 봐요)
  await page.evaluate(() => {
    ledger.purchases.forEach(p => { p.date = datePlus(-12); });
    activity.forEach(a => { if (a.type === 'used_up') a.t = new Date(Date.now() - 10 * 864e5).toISOString(); });
    save(); renderAll();
  });
  await tab(page, '장보기');
  await expect(soonRow(page, '계란')).toContainText('10일 전에 다 썼어요');
  await soonRow(page, '계란').getByRole('button', { name: '안 살래요' }).click();
  await expect(soonRow(page, '계란')).toHaveCount(0);

  // [안 살래요]를 8일 전에 누른 걸로 바꿔도 그대로 숨겨져요
  await page.evaluate(() => { ledger.skipUsed['계란'] = new Date(Date.now() - 8 * 864e5).toISOString(); save(); renderAll(); });
  await expect(soonRow(page, '계란')).toHaveCount(0);

  await addIngredient(page, '계란', 10);
  await useUp(page, '계란');
  await tab(page, '장보기');
  await expect(soonRow(page, '계란')).toContainText('오늘 다 썼어요');
});

test('버린 재료도 장보기에 추천하고, 잘못 넣어서 지운 재료는 추천하지 않아요', async ({ page }) => {
  await signUp(page);
  await addIngredient(page, '상추');
  await addIngredient(page, '계란');
  await page.evaluate(() => {
    pickLevel(inventory.find(x => x.name === '상추').id, 0, 'discarded');
    removeItem(inventory.find(x => x.name === '계란').id);
  });
  await tab(page, '장보기');
  await expect(soonRow(page, '상추')).toContainText('오늘 버렸어요');
  await expect(page.locator('#buySoon .shopping-row')).toHaveCount(1);
});

test('버터처럼 양념이기도 한 재료도 다 쓰면 추천하고, [샀어요]를 누르면 빠져요', async ({ page }) => {
  await signUp(page);
  await addIngredient(page, '버터');
  await useUp(page, '버터');
  await tab(page, '장보기');
  await expect(soonRow(page, '버터')).toContainText('오늘 다 썼어요');
  await soonRow(page, '버터').getByRole('button', { name: '담기' }).click();
  await page.locator('#shoppingList .shopping-row').filter({ hasText: '버터' }).getByRole('button', { name: '샀어요' }).click();
  await expect(page.locator('#shoppingList')).not.toContainText('버터');
  await expect(soonRow(page, '버터')).toHaveCount(0);
});

test('[샀어요]를 되돌리면 냉장고에서도 빠지고 살 재료로 돌아와요', async ({ page }) => {
  await signUp(page);
  await addShopping(page, '상추');
  await page.locator('#shoppingList .shopping-row').filter({ hasText: '상추' }).getByRole('button', { name: '샀어요' }).click();
  await page.locator('#toast').getByRole('button', { name: '되돌리기' }).click();
  await expect(page.locator('#shoppingList')).toContainText('상추');
  await tab(page, '냉장고');
  await expect(foodRow(page, '상추')).toHaveCount(0);
});
