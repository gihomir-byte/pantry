import { test, expect, signUp, addIngredient, foodRow, tab } from './helpers.mjs';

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

// ── 2026-12-18: 당겨서 새로 고침, 창 다시 튀어 오르기, 좌우로 밀어 옆 칸 ──
const touchDrag = async (page, x, y, dx, dy, steps = 10) => {
  const cdp = await page.context().newCDPSession(page);
  await cdp.send('Input.dispatchTouchEvent', { type: 'touchStart', touchPoints: [{ x, y }] });
  for (let i = 1; i <= steps; i++) {
    await cdp.send('Input.dispatchTouchEvent', { type: 'touchMove', touchPoints: [{ x: x + (dx * i) / steps, y: y + (dy * i) / steps }] });
    await page.waitForTimeout(16);
  }
  await cdp.send('Input.dispatchTouchEvent', { type: 'touchEnd', touchPoints: [] });
};

test('창을 조금 끌었다 놓아도 아래에서 다시 튀어 오르지 않아요', async ({ page }) => {
  await signUp(page);
  await addIngredient(page, '양파');
  await foodRow(page, '양파').locator('.lv-btn').click();
  await page.waitForTimeout(400);
  const box = await page.locator('#modalContent').boundingBox();
  await touchDrag(page, box.x + box.width / 2, box.y + 20, 0, 40);
  await page.waitForTimeout(50);
  const sheet = page.locator('#modalBackdrop .modal');
  await expect(sheet).toHaveClass(/settled/);
  // 여는 움직임(sheetUp)이 다시 돌지 않아요
  expect(await sheet.evaluate(el => el.getAnimations().filter(a => a.animationName === 'sheetUp').length)).toBe(0);
  // 창 안 목록 끝에서 더 밀어도 창이 늘어나지 않게 막혀 있어요
  expect(await sheet.evaluate(el => getComputedStyle(el).overscrollBehaviorY)).toBe('none');
  await page.evaluate(() => closeModal());
  await expect(sheet).not.toHaveClass(/settled/);
});

// 재료 목록이 있는 높이. 종류 버튼 줄(채소·과일…)은 옆으로 넘기는 줄이라 거기서 밀면 칸이 안 바뀌는 게 맞아서, 그 아래를 짚어요.
const listY = page => page.evaluate(() => Math.round(document.getElementById('storageList').getBoundingClientRect().top + 40));

test('재료 화면에서 옆으로 밀면 양념으로 가고, 비스듬한 세로 밀기로는 넘어가지 않아요', async ({ page }) => {
  await signUp(page);
  await page.evaluate(() => navigate('storage'));
  const vw = page.viewportSize().width, mid = await listY(page);
  // 세로로 내리다 살짝 비스듬한 건 그대로
  await touchDrag(page, vw / 2, mid, -50, 120);
  await page.waitForTimeout(300);
  await expect(page.locator('#page-storage')).toHaveClass(/active/);
  // 짧게 옆으로 민 것도 그대로
  await touchDrag(page, vw / 2 + 30, mid, -50, 0);
  await page.waitForTimeout(300);
  await expect(page.locator('#page-storage')).toHaveClass(/active/);
  // 확실히 옆으로 밀면 옆 칸
  await touchDrag(page, vw - 40, mid, -(vw * 0.6), 6);
  await expect(page.locator('#page-pantry')).toHaveClass(/active/);
  await touchDrag(page, 40, mid, vw * 0.6, 6);
  await expect(page.locator('#page-storage')).toHaveClass(/active/);
});

test('레시피가 없어 레시피북·식단 칸이 숨어 있으면 옆으로 밀어도 넘어가지 않아요', async ({ page }) => {
  await signUp(page);
  await page.evaluate(() => navigate('recipick'));
  await expect(page.locator('#page-recipick .seg3')).toBeHidden();
  const vw = page.viewportSize().width;
  await touchDrag(page, vw - 40, 400, -(vw * 0.6), 0);
  await page.waitForTimeout(300);
  await expect(page.locator('#page-recipick')).toHaveClass(/active/);
});

test('앱에서 맨 위를 당기면 새로 고침해요', async ({ page }) => {
  await signUp(page);
  // 시험 브라우저는 크롬 탭이라 앱처럼 켜 줘요. 실제 새로 고침 대신 횟수만 세요.
  await page.evaluate(() => {
    document.documentElement.classList.add('nk-rubber'); setMoveBlocking(true);
    window.__ptr = 0; window.pullRefresh = async () => { window.__ptr++; };
    scrollTo(0, 0);
  });
  const vw = page.viewportSize().width;
  await touchDrag(page, vw / 2, 200, 0, 40); // 조금만 당기면 안 해요
  await page.waitForTimeout(400);
  expect(await page.evaluate(() => window.__ptr)).toBe(0);
  await touchDrag(page, vw / 2, 200, 0, 320);
  await expect.poll(() => page.evaluate(() => window.__ptr)).toBe(1);
  await expect(page.locator('#ptr')).toHaveClass(/spin/);
  await expect(page.locator('#ptr')).not.toHaveClass(/spin/, { timeout: 3000 });
});

test('나눔 칸을 옮기면 밑줄이 새 칸으로 미끄러져 가고, 화면 전체가 깜빡이지 않아요', async ({ page }) => {
  await signUp(page);
  await page.evaluate(() => navigate('storage'));
  const ink = (id) => page.evaluate((id) => {
    const seg = document.querySelector(`#${id} > .seg`), ink = seg.querySelector('.seg-ink'), on = seg.querySelector('button.on');
    return { x: Math.round(new DOMMatrix(getComputedStyle(ink).transform).m41), w: Math.round(parseFloat(ink.style.width)), onX: on.offsetLeft, onW: on.offsetWidth };
  }, id);
  await page.locator('#page-storage .seg button', { hasText: '양념' }).click();
  await expect(page.locator('#page-pantry')).toHaveClass(/seg-sib/);
  await page.waitForTimeout(400);
  const a = await ink('page-pantry');
  expect(a.x).toBe(a.onX);
  expect(a.w).toBe(a.onW);
  // 밀어서 돌아와도 밑줄이 제자리예요
  const vw = page.viewportSize().width;
  await touchDrag(page, 40, 400, vw * 0.6, 4);
  await expect(page.locator('#page-storage')).toHaveClass(/active/);
  await page.waitForTimeout(100);
  const b = await ink('page-storage');
  expect(b.x).toBe(b.onX);
  // 밀고 난 뒤 옆 칸 화면에 남은 자리 고정이 없어요
  expect(await page.evaluate(() => document.getElementById('page-pantry').getAttribute('style') || '')).toBe('');
});

test('아래 탭으로 화면을 바꿔도 하얗게 깜빡이지 않아요(투명에서 나타나는 움직임 없음)', async ({ page }) => {
  await signUp(page);
  await tab(page, '장보기');
  await expect(page.locator('#page-shopping')).toHaveClass(/active/);
  const fades = await page.evaluate(() => document.getElementById('page-shopping').getAnimations().length);
  expect(fades).toBe(0);
  expect(await page.evaluate(() => getComputedStyle(document.getElementById('page-shopping')).opacity)).toBe('1');
});

test('옆으로 밀 때 옆 칸은 넘어간 뒤와 같은 높이에 있어요(끝에 툭 내려가지 않아요)', async ({ page }) => {
  await signUp(page);
  await page.evaluate(() => navigate('storage'));
  const vw = page.viewportSize().width, y = await listY(page);
  const cdp = await page.context().newCDPSession(page);
  await cdp.send('Input.dispatchTouchEvent', { type: 'touchStart', touchPoints: [{ x: vw - 40, y }] });
  for (let i = 1; i <= 6; i++) {
    await cdp.send('Input.dispatchTouchEvent', { type: 'touchMove', touchPoints: [{ x: vw - 40 - i * 12, y }] });
    await page.waitForTimeout(40); // 천천히 조금만: 손을 떼면 제자리로 돌아가요
  }
  const [cur, peek] = await page.evaluate(() => [
    document.querySelector('#page-storage > .seg').getBoundingClientRect().top,
    document.querySelector('#page-pantry > .seg').getBoundingClientRect().top,
  ]);
  expect(Math.round(peek)).toBe(Math.round(cur));
  await cdp.send('Input.dispatchTouchEvent', { type: 'touchEnd', touchPoints: [] });
  await page.waitForTimeout(400);
  await expect(page.locator('#page-storage')).toHaveClass(/active/);
});

test('칸 버튼을 눌러도 옆으로 미끄러져 가고, 다 가면 그 칸이 열려 있어요', async ({ page }) => {
  await signUp(page);
  await tab(page, '장보기');
  await page.locator('#page-shopping .seg button', { hasText: '가계부' }).click();
  await expect(page.locator('#page-ledger')).toHaveClass(/active/);
  await expect(page.locator('#page-ledger .seg button.on')).toHaveText('가계부');
  await expect(page.locator('#page-shopping .seg button.on')).toHaveText('장보기 목록');
});
