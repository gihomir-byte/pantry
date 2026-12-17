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

  // 3번: 냉장고 탭으로 가서, 평소처럼 고치고 [다 맞아요]
  await mission(page, '실제 냉장고').getByRole('button', { name: '확인하기' }).click();
  await expect(page.locator('#page-storage')).toHaveClass(/active/);
  await expect(page.locator('#fridgeCheckBar')).toBeVisible();
  await page.locator('#fcDone').click();
  await expect(page.locator('#page-home')).toHaveClass(/active/);
  await expect(mission(page, '실제 냉장고')).toContainText('했어요');
  // 3개 다 하면 축하 창이 떠요. 닫고 나서 아래 탭을 눌러요
  await modal(page).getByRole('button', { name: '좋아요' }).click();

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

test('미션 3번은 냉장고 탭에서 이름·소비기한까지 제대로 고치고 끝내요', async ({ page }) => {
  await signUp(page);
  await addIngredient(page, '두부');
  await pickSeasonings(page);
  await mission(page, '오늘 사용한 재료').getByRole('button', { name: '확인하기' }).click();
  await modal(page).getByRole('button', { name: '오늘은 사용한 재료가 없어요' }).click();

  await mission(page, '실제 냉장고').getByRole('button', { name: '확인하기' }).click();
  const bar = page.locator('#fridgeCheckBar');
  await expect(bar).toBeVisible();

  // 냉장고 탭의 고치기 화면 그대로: 이름과 소비기한을 바꿔요
  await page.locator('#storageList .food-info').filter({ hasText: '두부' }).click();
  await modal(page).getByRole('button', { name: '고치기', exact: true }).click();
  await page.locator('#editName').fill('연두부');
  await modal(page).locator('input[name=expiry]').fill('2030-01-01');
  await modal(page).getByRole('button', { name: '저장하기' }).click();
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
