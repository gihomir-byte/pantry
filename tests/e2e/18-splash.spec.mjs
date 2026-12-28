import { test, expect, signUp, newEmail } from './helpers.mjs';

// 앱을 켤 때 나오는 첫 화면 (2026-12-28, 로고와 과일)
// 하루에 처음 켤 때는 다 보여 주고, 그다음부터는 멈춘 화면만 잠깐 보여 주고, 새로고침 때는 안 보여 줘요.
const splash = page => page.locator('#splash');
const mode = page => page.evaluate(() => document.documentElement.dataset.splash);

test('처음 켜면 초록 첫 화면이 보였다가 사라지고 시작 화면이 나와요', async ({ page }) => {
  await page.goto('/', { waitUntil: 'commit' });
  await expect(splash(page)).toBeVisible();
  expect(await mode(page)).toBe('full');
  await expect(splash(page)).toHaveCount(0, { timeout: 10_000 });
  await expect(page.locator('#obEmailStart')).toBeVisible();
  // 위쪽 줄 색도 원래대로 돌아와요
  expect(await page.locator('meta[name="theme-color"]').getAttribute('content')).toBe('#FFFFFF');
});

test('새로고침하면 초록 화면이 다시 나오지 않고, 같은 날 새로 켜면 잠깐만 보여요', async ({ page, context }) => {
  await page.goto('/');
  await expect(splash(page)).toHaveCount(0, { timeout: 10_000 });
  await page.reload();
  expect(await mode(page)).toBe('off');
  await expect(splash(page)).toBeHidden();
  const again = await context.newPage();
  await again.goto('/');
  expect(await mode(again)).toBe('quick');
  await expect(splash(again)).toHaveCount(0, { timeout: 10_000 });
});

test('움직임 줄이기를 켠 폰에서도 초록 화면이 사라지고 앱을 쓸 수 있어요', async ({ page }) => {
  await page.emulateMedia({ reducedMotion: 'reduce' });
  await signUp(page, { email: newEmail('splash') });
  await expect(splash(page)).toHaveCount(0);
});

test('로그인 확인이 안 끝나도 초록 화면에서 멈추지 않아요', async ({ page }) => {
  // 앱 코드가 초록 화면을 닫아 주지 못한 때를 흉내 내요
  await page.addInitScript(() => {
    Object.defineProperty(window, 'openSplash', { get: () => () => {}, set: () => {} });
  });
  await page.goto('/');
  await expect(splash(page)).toHaveCount(0, { timeout: 12_000 });
});

test('같은 날 다시 켜도 첫 화면이 번쩍하고 지나가지 않아요', async ({ page, context }) => {
  await page.goto('/');
  await expect(splash(page)).toHaveCount(0, { timeout: 10_000 });
  const again = await context.newPage();
  // 첫 화면이 그려진 때부터 사라지기 시작할 때까지를 재요
  await again.addInitScript(() => {
    requestAnimationFrame(() => requestAnimationFrame(() => { window.seenAt = performance.now(); }));
    document.addEventListener('animationstart', e => { if (e.animationName === 'sp-gone') window.goneAt = performance.now(); });
  });
  await again.goto('/');
  await expect(splash(again)).toHaveCount(0, { timeout: 10_000 });
  expect(await again.evaluate(() => window.goneAt - window.seenAt)).toBeGreaterThan(700);
});
