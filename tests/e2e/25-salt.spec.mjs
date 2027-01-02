// 소금과 맛소금을 서로 다른 양념으로 봐요 (사용자 요청 2027-01-02)
import { test, expect, signUp } from './helpers.mjs';

test('양념 고르기 창에 소금과 맛소금이 따로 있고, 따로 켜고 끌 수 있어요', async ({ page }) => {
  await signUp(page);
  await page.evaluate(() => { pantry.setup = true; pantry.items = { 소금: 'have' }; save(); renderAll(); openPantrySheet(); });
  const salt = page.locator('#pantryChips .chip[data-k="소금"]'), msgSalt = page.locator('#pantryChips .chip[data-k="맛소금"]');
  await expect(salt).toHaveClass(/\bon\b/);
  await expect(msgSalt).not.toHaveClass(/\bon\b/);
  await msgSalt.click();
  await salt.click();
  await page.locator('#pantrySaveBtn').click();
  expect(await page.evaluate(() => [seasonStatus('소금'), seasonStatus('맛소금')])).toEqual(['out', 'have']);
});

test('레시피에 맛소금이 나오면 소금만 있는 집에는 없다고 나오고, 장보기에도 따로 들어가요', async ({ page }) => {
  await signUp(page);
  await page.evaluate(() => {
    recipes = normRecipes([{ id: 'r1', name: '계란찜', ingredients: [['계란', 2, '개']], seasonings: [['소금', 1, '작은술'], ['맛소금', 1, '작은술']], steps: ['쪄요'] }]);
    pantry.setup = true; pantry.items = { 소금: 'have' };
    save(); renderAll();
  });
  expect(await page.evaluate(() => seasoningsOut(recipes[0]))).toEqual(['맛소금']);
  await page.evaluate(() => { addShoppingOnce('소금'); addShoppingOnce('맛소금'); });
  expect(await page.evaluate(() => shopping.map(x => x.name))).toEqual(['소금', '맛소금']);
  await page.evaluate(() => checkSeasoningBought('맛소금'));
  expect(await page.evaluate(() => shopping.filter(x => x.checked).map(x => x.name))).toEqual(['맛소금']);
});

test('천일염·꽃소금은 그대로 소금이고, 맛소금만 달라요', async ({ page }) => {
  await signUp(page);
  expect(await page.evaluate(() => ['소금', '천일염', '꽃소금', '구운 소금', '맛소금', '구운 맛소금'].map(seasonKey))).toEqual(['소금', '소금', '소금', '소금', '맛소금', '맛소금']);
  expect(await page.evaluate(() => [sameIngredient('소금', '맛소금'), sameIngredient('청정원 맛소금', '소금'), sameIngredient('소금', '꽃소금'), sameIngredient('청정원 맛소금', '맛소금')])).toEqual([false, false, true, true]);
});
