import { test, expect, signUp, addIngredient, waitSaved, tab, foodRow } from './helpers.mjs';

const modal = page => page.locator('#modalContent');
const active = page => page.locator('[id^=page-].active');

async function writeRecipe(page, name, ingredients) {
  await tab(page, '레시피');
  await page.getByRole('button', { name: '링크 없이 직접 쓰기' }).click();
  await page.locator('#reName').fill(name);
  await page.locator('#reIng').fill(ingredients.join('\n'));
  await page.locator('#reSteps').fill('만들어요');
  await page.getByRole('button', { name: '레시피북에 넣기' }).click();
  const save = modal(page).getByRole('button', { name: '이렇게 저장' });
  if (await save.waitFor({ timeout: 3000 }).then(() => true, () => false)) await save.click();
  await expect(modal(page)).toContainText(name);
  await page.evaluate(() => closeModal());
}

async function openMealPlan(page) {
  await tab(page, '레시피');
  await active(page).getByRole('button', { name: '식단', exact: true }).click();
  await expect(active(page)).toContainText('앞으로 7일 저녁');
}

// 아직 메뉴가 없는 날 중 n번째(0 = 가장 빠른 날)에 메뉴 넣기
async function planMeal(page, dayIndex, recipe) {
  await active(page).getByRole('button', { name: '＋ 메뉴' }).nth(dayIndex).click();
  await modal(page).getByText(recipe).first().click();
  await expect(page.locator('#modalBackdrop')).not.toHaveClass(/show/);
}

test('식단에 메뉴를 넣고 살 재료를 장보기에 넣으면, 어느 요리 몫인지 보여요', async ({ page }) => {
  await signUp(page);
  await writeRecipe(page, '파전', ['대파 2대', '부침가루 1컵']);
  await openMealPlan(page);
  await planMeal(page, 0, '파전');
  await expect(active(page)).toContainText('파전');

  await active(page).getByRole('button', { name: /모두 장보기에 넣기/ }).click();
  await tab(page, '장보기');
  await expect(page.locator('#shoppingList')).toContainText('대파');
  await expect(page.locator('#shoppingList')).toContainText('파전');

  // 새로 고침해도 식단이 남아 있어요
  await waitSaved(page);
  await page.reload();
  await openMealPlan(page);
  await expect(active(page)).toContainText('파전');
});

test('식단에서 메뉴를 빼면 그 요리 몫으로 넣은 살 재료도 장보기에서 빠져요', async ({ page }) => {
  await signUp(page);
  await writeRecipe(page, '파전', ['대파 2대']);
  await openMealPlan(page);
  await planMeal(page, 1, '파전');
  await active(page).getByRole('button', { name: /모두 장보기에 넣기/ }).click();
  await tab(page, '장보기');
  await expect(page.locator('#shoppingList')).toContainText('대파');

  await openMealPlan(page);
  await active(page).getByRole('button', { name: '바꾸기' }).first().click();
  await modal(page).getByRole('button', { name: '이 날 메뉴 빼기' }).click();
  await expect(active(page)).not.toContainText('파전');

  await tab(page, '장보기');
  await expect(page.locator('#shoppingList')).not.toContainText('대파');
});

test('식단의 [했어요]를 누르면 그 요리만큼 냉장고 재료가 줄어요', async ({ page }) => {
  await signUp(page);
  await addIngredient(page, '두부', 3);
  await writeRecipe(page, '두부부침', ['두부 1모']);
  await openMealPlan(page);
  await planMeal(page, 0, '두부부침');
  await active(page).getByRole('button', { name: '했어요' }).first().click();
  await expect(modal(page)).toContainText('레시피만큼 줄였어요');
  await modal(page).getByRole('button', { name: '건너뛰기' }).click();

  await tab(page, '냉장고');
  // 레시피는 2인분 기준이에요. 식단은 몇 인분으로 만들든 두부가 3모보다 줄어야 해요.
  await expect(foodRow(page, '두부')).not.toContainText('3모');
});

test('[했어요]는 오늘 식단에만 있고, 내일 식단에는 [바꾸기]만 있어요', async ({ page }) => {
  await signUp(page);
  await writeRecipe(page, '두부부침', ['두부 1모']);
  await openMealPlan(page);
  await planMeal(page, 0, '두부부침');
  await planMeal(page, 0, '두부부침'); // 오늘을 채우면 첫 번째 [＋ 메뉴]가 내일이에요
  const rows = page.locator('#weekGrid .meal-row');
  await expect(rows.nth(0).getByRole('button', { name: '했어요' })).toBeVisible();
  await expect(rows.nth(1)).toContainText('두부부침');
  await expect(rows.nth(1).getByRole('button', { name: '바꾸기' })).toBeVisible();
  await expect(rows.nth(1).getByRole('button', { name: '했어요' })).toHaveCount(0);
});
