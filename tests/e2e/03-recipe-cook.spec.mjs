import { test, expect, signUp, addIngredient, waitSaved, tab, foodRow } from './helpers.mjs';

const modal = page => page.locator('#modalContent');

async function writeRecipe(page) {
  await tab(page, '레시피');
  await page.getByRole('button', { name: '링크 없이 직접 쓰기' }).click();
  await page.locator('#reName').fill('두부조림');
  await page.locator('#reIng').fill('두부 1모\n대파 1대');
  await page.locator('#reSea').fill('간장 2큰술');
  await page.locator('#reSteps').fill('두부를 썰어요\n졸여요');
  await page.getByRole('button', { name: '레시피북에 넣기' }).click();
  // 레시피에 나온 양념 중 집에 있는 것 묻기
  await modal(page).getByRole('button', { name: '이렇게 저장' }).click();
  await expect(modal(page)).toContainText('두부조림');
}

test('직접 쓴 레시피로 요리하면 없는 재료는 장보기에, 쓴 재료는 냉장고에서 줄어요', async ({ page }) => {
  await signUp(page);
  await addIngredient(page, '두부', 2);
  await writeRecipe(page);

  // 1인분: 두부 1/2모 있음, 대파 없음
  await expect(modal(page)).toContainText('있는 재료 1개 · 사야 할 재료 1개');
  await modal(page).getByRole('button', { name: '이 요리 만들기' }).click();
  await expect(modal(page)).toContainText('살 재료 1개를 장보기에 넣었어요');

  // 만드는 동안: 장보기에 대파가 두부조림 몫으로 들어가 있어요
  await page.evaluate(() => closeModal());
  await tab(page, '장보기');
  await expect(page.locator('#shoppingList')).toContainText('대파');
  await expect(page.locator('#shoppingList')).toContainText('두부조림'); // 어느 레시피에서 왔는지
  await waitSaved(page);
  await page.reload();
  await tab(page, '장보기');
  await expect(page.locator('#shoppingList')).toContainText('대파');

  // 요리 끝내기: 두부가 1/2모 줄고, 다 먹은 요리 몫의 대파는 장보기에서 빠져요
  await tab(page, '레시피');
  await page.locator('.ck-row').filter({ hasText: '두부조림' }).getByRole('button', { name: '요리 끝내기' }).click();
  await expect(modal(page)).toContainText('레시피만큼 줄였어요');
  await modal(page).getByRole('button', { name: '건너뛰기' }).click();

  await tab(page, '냉장고');
  await expect(foodRow(page, '두부')).toContainText('1.5');
  await tab(page, '장보기');
  await expect(page.locator('#shoppingList')).not.toContainText('대파');
});

test('레시피를 지우면 레시피북에서 사라져요', async ({ page }) => {
  await signUp(page);
  await writeRecipe(page);
  await modal(page).getByRole('button', { name: '레시피 지우기' }).click();
  // 확인 창이 있으면 한 번 더 눌러요
  const confirm = modal(page).getByRole('button', { name: /지우기|지울게요/ }).last();
  if (await confirm.isVisible().catch(() => false)) await confirm.click();
  await expect(page.locator('#page-recipes')).not.toContainText('두부조림');
});
