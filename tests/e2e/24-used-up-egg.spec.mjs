// 계란을 다 썼는데 레시피에는 계란이 있다고 나오던 오류 (사용자 제보 2026-12-31)
import { test, expect, signUp, foodRow, tab } from './helpers.mjs';

const recipe = { id: 'r1', name: '계란찜', ingredients: [['계란', 2, '개']], seasonings: [], steps: ['쪄요'] };
async function fill(page, items) {
  await page.evaluate(([r, list]) => {
    list.forEach(([id, name, qty, unit]) => inventory.push({ id, name, qty, unit, category: '유제품', location: '냉장' }));
    recipes = normRecipes([r]);
    pantry.setup = true;
    save(); renderAll();
  }, [recipe, items]);
}

test('계란을 다 쓰면 계란과자·구운 계란이 있어도 레시피에 계란이 없다고 나와요', async ({ page }) => {
  await signUp(page);
  await fill(page, [['e', '계란', 10, '개'], ['s', '계란과자', 1, '봉'], ['b', '구운 계란', 3, '개']]);
  await tab(page, '냉장고');
  await expect(foodRow(page, '계란과자')).toHaveCount(1);
  await page.evaluate(() => { showRecipe('r1'); });
  await expect(page.locator('.rd-ing')).toContainText('있어요');
  await page.evaluate(() => { closeModal(); pickLevel('e', 0); });
  await expect(page.locator('#toast')).toContainText('계란을 다 썼어요');
  await expect(page.locator('#toast')).not.toContainText('아직 있어요');
  await page.evaluate(() => { showRecipe('r1'); });
  await expect(page.locator('.rd-ing')).toContainText('없어요');
});

test('계란이 다른 줄에 또 있으면 다 썼다고 할 때 알려 줘요', async ({ page }) => {
  await signUp(page);
  await fill(page, [['e', '계란', 2, '개'], ['t', '특란', 15, '개']]);
  await page.evaluate(() => { pickLevel('e', 0); });
  await expect(page.locator('#toast')).toContainText('냉장고에 특란이 아직 있어요');
});

test('재료 이름 비교: 같은 재료는 같게, 그 재료로 만든 다른 음식은 다르게', async ({ page }) => {
  await signUp(page);
  const wrong = await page.evaluate(() => {
    const same = [['계란', '달걀'], ['계란', '유기농 달걀'], ['달걀', '동물복지 유정란 10구'], ['소고기', '한우 쇠고기'], ['계란', '특란'], ['삶은 달걀', '계란'], ['돼지고기', '돼지고기 앞다리살'], ['두부', '국산콩두부'], ['우유', '서울우유'], ['파스타', '파스타면'], ['떡볶이', '떡볶이떡'], ['김치', '배추김치'], ['참치', '참치 통조림'], ['우동', '우동 생면'], ['명란', '명란젓'], ['우유', '서울우유 저지방우유'], ['깻잎', '깻잎 30장'], ['돼지고기', '돼지고기 찌개']];
    const other = [['계란', '맥반석 유정란'], ['계란', '달걀버섯'], ['소고기', '쇠고기 다시다'], ['계란', '계란과자'], ['계란', '맥반석 계란'], ['우유', '바나나우유'], ['김치', '김치만두'], ['배추', '양배추'], ['고추', '고추장'], ['계란', '계란과자 45g'], ['배추', '양배추 1통']];
    return same.filter(([a, b]) => !sameIngredient(a, b) || !sameIngredient(b, a)).concat(other.filter(([a, b]) => sameIngredient(a, b) || sameIngredient(b, a)));
  });
  expect(wrong).toEqual([]);
  // 알레르기 주의는 넓게 봐요
  expect(await page.evaluate(() => isAllergen('계란과자') && isAllergen('구운 계란'))).toBe(true);
});

test('냉장고에 달걀이 있으면 계란 레시피에 있어요로 나와요 (반대도)', async ({ page }) => {
  await signUp(page);
  await fill(page, [['d', '유기농 달걀', 10, '개']]);
  await page.evaluate(() => { showRecipe('r1'); });
  await expect(page.locator('.rd-ing')).toContainText('있어요');
  await page.evaluate(() => { closeModal(); inventory[0].name = '계란'; recipes[0].ingredients = [['달걀', 2, '개']]; save(); renderAll(); showRecipe('r1'); });
  await expect(page.locator('.rd-ing')).toContainText('있어요');
});
