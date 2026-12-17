import { test, expect, signUp, signIn, addIngredient, waitSaved, tab, foodRow } from './helpers.mjs';

test('가입하면 냉장고가 생기고 빈 홈이 보여요', async ({ page }) => {
  await signUp(page);
  await expect(page.getByText('새로 사는 것부터 넣어 주세요')).toBeVisible();
  await expect(page.locator('header')).toContainText('우리 집 냉장고');
});

test('처음 화면 안내를 끝까지 넘길 수 있어요', async ({ page }) => {
  await signUp(page, { keepCoach: true });
  const coach = page.locator('.coach.on');
  await expect(coach).toBeVisible();
  await coach.getByRole('button', { name: /닫기/ }).click();
  await expect(coach).toHaveCount(0);
});

test('넣은 재료는 로그아웃 후 다시 로그인해도 남아 있어요', async ({ page }) => {
  const email = await signUp(page);
  await addIngredient(page, '두부', 2);
  await expect(foodRow(page, '두부')).toContainText('2');
  await waitSaved(page);

  // 새 창(다른 기기처럼)에서 로그인
  await page.context().clearCookies();
  await page.evaluate(() => localStorage.clear());
  await signIn(page, email);
  await tab(page, '냉장고');
  await expect(foodRow(page, '두부')).toContainText('2');
});
