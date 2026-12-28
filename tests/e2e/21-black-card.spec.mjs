import { test, expect, signUp, addIngredient, tab } from './helpers.mjs';

// 검은 칸 + 3D 그림 (2026-12-28): 홈 가운데, 냉장고 [사진으로 넣기], 가계부 이달 쓴 돈. 빈 화면에는 3D 그림만.
const banner = page => page.locator('#homeBanner');
const loaded = img => expect.poll(() => img.evaluate(e => e.complete && e.naturalWidth > 0)).toBe(true);

// 양념을 고른 냉장고로 만들어서 '시작 준비' 대신 평소 홈이 보이게 해요
async function readyFridge(page) {
  await signUp(page);
  await addIngredient(page, '두부', 2);
  await page.evaluate(() => { pantry.setup = true; save(); renderAll(); });
  await tab(page, '홈');
}
const addRecipe = (page, name, ing) => page.evaluate(([name, ing]) => {
  recipes.push(...normRecipes([{ id: 'bn_' + name, name, url: '', time: 10, servings: 2, cat: '반찬', ingredients: ing.map(lineToIng), seasonings: [], steps: ['만들어요'], addedAt: datePlus(0) }]));
  save(); renderAll();
}, [name, ing]);

test('빈 냉장고·빈 장보기·빈 레시피 화면에 3D 그림이 나오고, 홈 검은 칸은 숨어요', async ({ page }) => {
  await signUp(page);
  await expect(banner(page)).toBeHidden();
  await loaded(page.locator('#homeSetup .nk-3d'));
  await tab(page, '장보기');
  await loaded(page.locator('#shoppingList .nk-3d'));
  await tab(page, '레시피');
  await loaded(page.locator('#recipeWelcome .nk-3d'));
});

test('홈 검은 칸은 레시피 넣기 → 추천 메뉴 → 오늘 식단 → 살 재료로 바뀌고, 누르면 그 화면이 열려요', async ({ page }) => {
  await readyFridge(page);
  await expect(banner(page)).toContainText('요리 링크만 넣으면');

  await addRecipe(page, '두부조림', ['두부 1모']);
  await expect(banner(page)).toContainText('두부조림 어때요?');
  await loaded(banner(page).locator('img'));
  await banner(page).click();
  await expect(page.locator('#modalContent')).toContainText('두부조림');
  await page.evaluate(() => closeModal());

  await page.evaluate(() => { mealPlan[datePlus(0)] = { recipeId: 'bn_두부조림', name: '두부조림', done: false }; save(); renderAll(); });
  await expect(banner(page)).toContainText('오늘 저녁 메뉴');

  await page.evaluate(() => { mealPlan[datePlus(0)].done = true; shopping.push({ id: uid(), name: '대파', qty: '', checked: false }); save(); renderAll(); });
  await expect(banner(page)).toContainText('1개 남았어요');
  await banner(page).click();
  await expect(page.locator('#page-shopping')).toHaveClass(/active/);
});

test('홈 검은 칸은 미션 아래, 먼저 먹을 재료 위에 있어요', async ({ page }) => {
  await readyFridge(page);
  const y = async sel => (await page.locator(sel).boundingBox()).y;
  expect(await y('#homeMission')).toBeLessThan(await y('#homeBanner'));
  expect(await y('#homeBanner')).toBeLessThan(await y('#homeExpiry'));
});

test('냉장고와 가계부의 검은 칸에 그림이 나오고, 쓴 돈이 크게 보여요', async ({ page }) => {
  await signUp(page);
  await tab(page, '냉장고');
  await loaded(page.locator('.photo-cta img'));
  await tab(page, '장보기');
  await page.locator('.seg').getByRole('button', { name: '가계부' }).click();
  await loaded(page.locator('.lg-sum img'));
  await expect(page.locator('.lg-sum .lg-total')).toHaveText('0원');
});
