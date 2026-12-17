import { test, expect, signUp, waitSaved, tab, foodRow } from './helpers.mjs';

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
  // 넣을 때 묻는 창이 있으면 넣기로 끝내요
  const put = modal(page).getByRole('button', { name: /넣기|저장/ }).last();
  if (await put.isVisible().catch(() => false)) await put.click();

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
