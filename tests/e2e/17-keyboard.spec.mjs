import { test, expect, signUp, addIngredient, foodRow, tab } from './helpers.mjs';

// 휴대폰 자판은 화면을 줄이지 않고 덮어요. 시험 브라우저에는 자판이 없어서, 자판이 덮은 만큼 '보이는 화면'을 줄여 흉내 내요.
async function setKeyboard(page, height, top = 0) {
  await page.evaluate(([h, t]) => {
    const vv = window.visualViewport;
    Object.defineProperty(vv, 'height', { configurable: true, get: () => innerHeight - h });
    Object.defineProperty(vv, 'offsetTop', { configurable: true, get: () => t });
    vv.dispatchEvent(new Event('resize'));
  }, [height, top]);
}

// 자판이 떠도 창이 남은 자리에 맞고, 맨 아래 버튼까지 밀어서 볼 수 있어요 (사용자 제보 2026-12-25)
test('자판이 떠도 재료 창을 맨 아래 버튼까지 볼 수 있어요', async ({ page }) => {
  await signUp(page);
  await addIngredient(page, '계란');
  await foodRow(page, '계란').locator('.food-info').click();
  const modal = page.locator('#modalContent');
  await page.locator('#itemName').focus();
  await page.waitForTimeout(400); // 창이 열리는 움직임이 끝날 때까지
  const before = (await modal.boundingBox()).height;
  const H = await page.evaluate(() => innerHeight);
  for (const top of [0, 120]) { // 120: 휴대폰이 쓰던 칸을 보여 주려고 화면을 조금 밀어 둔 경우
    await setKeyboard(page, 400, top);
    const box = await modal.boundingBox();
    expect(box.y).toBeGreaterThanOrEqual(top);
    expect(box.y + box.height).toBeLessThanOrEqual(H - 400 + top);
    // 쓰던 칸이 가려지지 않아요
    const name = await page.locator('#itemName').boundingBox();
    expect(name.y).toBeGreaterThanOrEqual(box.y);
    expect(name.y + name.height).toBeLessThanOrEqual(box.y + box.height);
    // 끝까지 밀면 맨 아래 버튼이 자판 위에 보여요
    await modal.evaluate(m => { m.scrollTop = m.scrollHeight; });
    const del = await modal.getByRole('button', { name: '이 재료 지우기' }).boundingBox();
    expect(del.y + del.height).toBeLessThanOrEqual(H - 400 + top);
  }
  // 자판을 내리면 원래 크기로 돌아와요
  await setKeyboard(page, 0);
  await expect(page.locator('html')).not.toHaveClass(/nk-kb/);
  expect((await modal.boundingBox()).height).toBeCloseTo(before, 0);
});

test('자판이 떠 있을 때 알림은 자판 위에 보여요', async ({ page }) => {
  await signUp(page);
  await tab(page, '냉장고');
  await setKeyboard(page, 400);
  await page.evaluate(() => showToast('알림'));
  const H = await page.evaluate(() => innerHeight);
  await page.waitForTimeout(400);
  const t = await page.locator('#toast').boundingBox();
  expect(t.y + t.height).toBeLessThanOrEqual(H - 400);
});

test('자판이 떠도 내 정보 화면과 첫 화면을 끝까지 볼 수 있어요', async ({ page }) => {
  await page.goto('/');
  await page.locator('#obEmailStart').click();
  await expect(page.locator('#authEmail')).toBeFocused();
  await setKeyboard(page, 400);
  const H = await page.evaluate(() => innerHeight);
  const ob = await page.locator('#onboard').boundingBox();
  expect(ob.y + ob.height).toBeLessThanOrEqual(H - 400);
  await setKeyboard(page, 0);
  await signUp(page);
  await page.evaluate(() => navigate('more'));
  await setKeyboard(page, 400);
  await page.evaluate(() => window.scrollTo(0, document.documentElement.scrollHeight));
  const last = await page.locator('#page-more > .panel').last().boundingBox();
  expect(last.y + last.height).toBeLessThanOrEqual(H - 400);
});
