import { test, expect, signUp, addIngredient, waitSaved, tab, foodRow } from './helpers.mjs';

const modal = page => page.locator('#modalContent');

test('재료를 눌러 자세히 보고, 소비기한을 고치면 저장돼요', async ({ page }) => {
  await signUp(page);
  await addIngredient(page, '우유');
  await foodRow(page, '우유').locator('.food-info').click();
  await expect(modal(page)).toContainText('소비기한');
  await expect(modal(page)).toContainText('날짜 없음');

  await modal(page).getByRole('button', { name: '고치기' }).click();
  await modal(page).locator('input[name=expiry]').fill('2030-01-15');
  await modal(page).getByRole('button', { name: '저장하기' }).click();

  // 다시 열어도 바뀐 날짜가 보여요 (새로 고침해도)
  await waitSaved(page);
  await page.reload();
  await tab(page, '냉장고');
  await foodRow(page, '우유').locator('.food-info').click();
  await expect(modal(page)).not.toContainText('날짜 없음');
  await expect(modal(page)).toContainText(/2030|1월 15일|1\.15/);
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
  await modal(page).getByRole('button', { name: '고치기' }).click();
  await modal(page).getByRole('button', { name: '이 재료 지우기' }).click();
  await expect(foodRow(page, '양파')).toHaveCount(0);
  await page.getByRole('button', { name: '되돌리기' }).first().click();
  await expect(foodRow(page, '양파')).toHaveCount(1);
});
