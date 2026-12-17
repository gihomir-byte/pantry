import { test, expect, signUp, addIngredient, waitSaved, tab } from './helpers.mjs';

const modal = page => page.locator('#modalContent');
const mission = (page, text) => page.locator('#page-home .ms-row').filter({ hasText: text });

async function pickSeasonings(page) {
  await tab(page, '홈');
  await page.getByRole('button', { name: '양념 고르기' }).click();
  await modal(page).getByRole('button', { name: /간장/ }).first().click();
  await modal(page).getByRole('button', { name: '이렇게 저장' }).click();
}

test('미션 3개를 다 하면 100P가 쌓이고, 다시 들어와도 그대로예요', async ({ page }) => {
  await signUp(page);
  await addIngredient(page, '두부');
  await pickSeasonings(page);

  // 1번: 새 재료를 넣었으니 이미 끝
  await expect(mission(page, '새로 들어온 재료')).toContainText('했어요');
  // 3번은 1·2번 전에는 잠겨 있어요
  await expect(mission(page, '실제 냉장고').getByRole('button')).toBeDisabled();

  // 2번
  await mission(page, '오늘 사용한 재료').getByRole('button', { name: '확인하기' }).click();
  await modal(page).getByRole('button', { name: '오늘은 사용한 재료가 없어요' }).click();

  // 3번
  await mission(page, '실제 냉장고').getByRole('button', { name: '확인하기' }).click();
  await page.locator('#qcDone').click();

  await tab(page, '홈');
  await expect(page.locator('#page-home')).toContainText('100P', { timeout: 15_000 });

  // 포인트는 서버가 세요. 새로 고침해도 100P
  await waitSaved(page);
  await page.reload();
  await tab(page, '홈');
  await expect(page.locator('#page-home')).toContainText('100P', { timeout: 15_000 });
});

test('빈 냉장고에서는 미션 대신 채우기 안내가 나와요', async ({ page }) => {
  await signUp(page);
  await expect(page.locator('#page-home')).toContainText('새로 사는 것부터 넣어 주세요');
  await expect(page.locator('#page-home .ms-row:visible')).toHaveCount(0);
});
