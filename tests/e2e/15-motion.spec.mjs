import { test, expect, signUp, addIngredient, foodRow } from './helpers.mjs';

// 움직임 (2026-12-17): 누른 자리에서 열리는 창, 바뀐 양 반짝, 끌어내려 닫기, 창이 떠 있으면 뒤 화면 잠그기
const modal = page => page.locator('#modalContent');

test('재료 줄을 눌러 연 창은 그 줄 자리에서 열리고, 뒤 화면은 잠겨요', async ({ page }) => {
  await signUp(page);
  await addIngredient(page, '두부');
  await foodRow(page, '두부').locator('.food-info').click();
  await expect(page.locator('#modalBackdrop')).toHaveClass(/from-origin/);
  await expect.poll(() => page.evaluate(() => document.querySelector('main').inert)).toBe(true);
  await page.evaluate(() => closeModal());
  await expect.poll(() => page.evaluate(() => document.querySelector('main').inert)).toBe(false);
  // 양 버튼으로 연 창은 그냥 아래에서 올라와요
  await foodRow(page, '두부').locator('.lv-btn').click();
  await expect(modal(page)).toBeVisible();
  await expect(page.locator('#modalBackdrop')).not.toHaveClass(/from-origin/);
});

test('양을 바꾸면 그 재료의 양 버튼이 잠깐 반짝여요', async ({ page }) => {
  await signUp(page);
  await addIngredient(page, '계란', 7);
  await foodRow(page, '계란').locator('.lv-btn').click();
  await modal(page).getByRole('button', { name: '하나 빼기' }).click();
  await modal(page).getByRole('button', { name: '이렇게 바꾸기' }).click();
  await expect(foodRow(page, '계란').locator('.lv-btn')).toHaveClass(/nk-flash/);
  await expect(foodRow(page, '계란')).toContainText('6');
});

test('창 위쪽을 아래로 끌어내리면 닫히고, 조금만 끌면 그대로예요', async ({ page }) => {
  await signUp(page);
  await addIngredient(page, '양파');
  await foodRow(page, '양파').locator('.lv-btn').click();
  await expect(modal(page)).toBeVisible();
  await page.waitForTimeout(400); // 올라오는 움직임이 끝날 때까지
  const cdp = await page.context().newCDPSession(page);
  const box = await page.locator('#modalContent').boundingBox();
  const x = box.x + box.width / 2, y = box.y + 20;
  const drag = async (dist) => {
    await cdp.send('Input.dispatchTouchEvent', { type: 'touchStart', touchPoints: [{ x, y }] });
    for (let i = 1; i <= 10; i++) {
      await cdp.send('Input.dispatchTouchEvent', { type: 'touchMove', touchPoints: [{ x, y: y + (dist * i) / 10 }] });
      await page.waitForTimeout(16);
    }
    await cdp.send('Input.dispatchTouchEvent', { type: 'touchEnd', touchPoints: [] });
  };
  await drag(40);
  await page.waitForTimeout(300);
  await expect(modal(page)).toBeVisible();
  await drag(260);
  await expect(modal(page)).toBeHidden();
});

test('움직임 줄이기를 켠 폰에서는 창이 그냥 열려요', async ({ page }) => {
  await page.emulateMedia({ reducedMotion: 'reduce' });
  await signUp(page);
  await addIngredient(page, '당근');
  await foodRow(page, '당근').locator('.food-info').click();
  await expect(modal(page)).toBeVisible();
  await expect(page.locator('#modalBackdrop')).not.toHaveClass(/from-origin/);
});

test('우리 집 양념 창은 종류를 바꿔도 높이가 그대로이고, 밑줄이 고른 종류로 옮겨 가요', async ({ page }) => {
  await signUp(page);
  await page.evaluate(() => openPantrySheet());
  const sheet = page.locator('#modalBackdrop .modal');
  await expect(page.locator('#pantryTabs .ptab.on')).toHaveText('전체');
  const h1 = await sheet.evaluate(el => el.offsetHeight);
  await page.locator('#pantryTabs .ptab', { hasText: '장류' }).click();
  await expect(page.locator('#pantryTabs .ptab.on')).toContainText('장류');
  await page.waitForTimeout(400);
  expect(await sheet.evaluate(el => el.offsetHeight)).toBe(h1);
  const [inkX, tabX] = await page.evaluate(() => {
    const t = document.querySelector('#pantryTabs .ptab.on');
    return [new DOMMatrix(getComputedStyle(document.querySelector('#pantryTabs .ptab-ink')).transform).m41, t.offsetLeft];
  });
  expect(Math.round(inkX)).toBe(tabX);
});
