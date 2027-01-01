import { test, expect, signUp, addIngredient, waitSaved, tab } from './helpers.mjs';

// 검은 칸 + 3D 그림 (2026-12-28): 홈 가운데, 가계부 이달 쓴 돈. 냉장고 [사진으로 넣기]는 연한 칸 + 초록 버튼(2026-12-31). 빈 화면에는 3D 그림만.
const banner = page => page.locator('#homeBanner');
const loaded = img => expect.poll(() => img.evaluate(e => e.complete && e.naturalWidth > 0)).toBe(true);

// 양념을 고른 냉장고로 만들어서 '시작 준비' 대신 평소 홈이 보이게 해요
async function readyFridge(page) {
  await signUp(page);
  await addIngredient(page, '두부', 2);
  await page.evaluate(() => { pantry.setup = true; save(); renderAll(); });
  await tab(page, '홈');
}
const addRecipe = (page, id, name, ing) => page.evaluate(([id, name, ing]) => {
  recipes.push(...normRecipes([{ id, name, url: '', time: 10, servings: 2, cat: '반찬', ingredients: ing.map(lineToIng), seasonings: [], steps: ['만들어요'], addedAt: datePlus(0) }]));
  save(); renderAll();
}, [id, name, ing]);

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

  await addRecipe(page, 'bn_tofu', '두부조림', ['두부 1모']);
  await expect(banner(page)).toContainText('두부조림 어때요?');
  await loaded(banner(page).locator('img'));
  await banner(page).click();
  await expect(page.locator('#modalContent')).toContainText('두부조림');
  await page.evaluate(() => closeModal());

  await page.evaluate(() => { mealPlan[datePlus(0)] = { recipeId: 'bn_tofu', name: '두부조림', done: false }; save(); renderAll(); });
  await expect(banner(page)).toContainText('오늘 저녁 메뉴');
  await banner(page).click();
  await expect(page.locator('#modalContent')).toContainText('두부조림');
  await page.evaluate(() => closeModal());

  // 식단에 넣은 레시피를 지웠으면 식단 화면이 열려요
  await page.evaluate(() => { mealPlan[datePlus(0)].recipeId = 'gone'; save(); renderAll(); });
  await banner(page).click();
  await expect(page.locator('#page-meal')).toHaveClass(/active/);
  await tab(page, '홈');

  await page.evaluate(() => { mealPlan[datePlus(0)].done = true; shopping.push({ id: uid(), name: '대파', qty: '', checked: false }); save(); renderAll(); });
  await expect(banner(page)).toContainText('1개 남았어요');
  await banner(page).click();
  await expect(page.locator('#page-shopping')).toHaveClass(/active/);
});

test('추천한 요리를 오늘 만들었으면 다른 요리를 추천하고, 다 만들었을 때만 살 재료가 나와요', async ({ page }) => {
  await readyFridge(page);
  await addRecipe(page, 'bn_a', '두부조림', ['두부 1모']);
  await addRecipe(page, 'bn_b', '두부구이', ['두부 1모']);
  await page.evaluate(() => { shopping.push({ id: uid(), name: '대파', qty: '', checked: false }); save(); renderAll(); });
  const first = await page.evaluate(() => todayPick().name);
  const other = first === '두부조림' ? '두부구이' : '두부조림';
  await expect(banner(page)).toContainText(`${first} 어때요?`);

  const cooked = name => page.evaluate(name => { cookStats[name] = { n: 1, last: datePlus(0) }; save(); renderAll(); }, name);
  await cooked(first);
  await expect(banner(page)).toContainText(`${other} 어때요?`);
  // 오늘 식단을 끝냈을 때도 남은 요리를 추천해요
  await page.evaluate(name => { mealPlan[datePlus(0)] = { recipeId: 'x', name, done: true }; save(); renderAll(); }, first);
  await expect(banner(page)).toContainText(`${other} 어때요?`);

  await cooked(other);
  await expect(banner(page)).toContainText('1개 남았어요');
});

test('홈 검은 칸은 미션 아래, 먼저 먹을 재료 위에 있어요', async ({ page }) => {
  await readyFridge(page);
  const y = async sel => (await page.locator(sel).boundingBox()).y;
  expect(await y('#homeMission')).toBeLessThan(await y('#homeBanner'));
  expect(await y('#homeBanner')).toBeLessThan(await y('#homeExpiry'));
});

test('냉장고 [사진으로 넣기]와 가계부 검은 칸에 그림이 나오고, 쓴 돈이 크게 보여요', async ({ page }) => {
  await signUp(page);
  await tab(page, '냉장고');
  await loaded(page.locator('.photo-cta img'));
  await expect(page.locator('.photo-cta .photo-cta-btn')).toBeVisible();
  await tab(page, '장보기');
  await page.locator('.seg').getByRole('button', { name: '가계부' }).click();
  await loaded(page.locator('.lg-sum img'));
  await expect(page.locator('.lg-sum .lg-total')).toHaveText('0원');
});

test('냉장고를 바꾸면 앞 냉장고의 요리가 홈 검은 칸에 남지 않아요', async ({ page }) => {
  await readyFridge(page);
  await addRecipe(page, 'bn_tofu', '두부조림', ['두부 1모']);
  await expect(banner(page)).toContainText('두부조림');
  await waitSaved(page);

  await page.locator('#menuBtn').click();
  await page.locator('.dr-fridge').click();
  await page.locator('#modalContent').getByRole('button', { name: /새 냉장고 만들기/ }).click();
  await page.locator('#newFridgeName').fill('회사 냉장고');
  await page.locator('#newFridgeBtn').click();
  await expect(page.locator('header')).toContainText('회사 냉장고', { timeout: 15_000 });
  await tab(page, '홈');
  await expect(banner(page)).toBeHidden();

  // 새 냉장고를 채워도 앞 냉장고 요리는 안 나와요
  await addIngredient(page, '사과');
  await page.evaluate(() => { pantry.setup = true; save(); renderAll(); });
  await tab(page, '홈');
  await expect(banner(page)).toContainText('요리 링크만 넣으면');
  await expect(banner(page)).not.toContainText('두부조림');
});
