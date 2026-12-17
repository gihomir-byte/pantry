import { test, expect, signUp, closeCoach, tab } from './helpers.mjs';

const tut = page => page.locator('#tut');

// 1분 눌러보기: 다섯 장을 하나씩 직접 눌러 보고 끝내요. 연습이라 진짜 냉장고는 그대로여야 해요.
test('1분 눌러보기를 끝까지 해도 진짜 냉장고는 그대로이고, 다 보면 링크가 사라져요', async ({ page }) => {
  await signUp(page, { keepCoach: true });
  await closeCoach(page);

  const link = page.getByRole('button', { name: /1분 눌러보기/ });
  await link.click();
  await expect(tut(page)).toHaveClass(/show/);

  const steps = [
    { title: '사진 한 장이면 정리 끝', act: '이 사진으로 넣어 보기' },
    { title: '요리하면 알아서 줄어요', act: '확인하기' },
    { title: '링크 하나로 내 레시피북', act: '가져오기' },
    { title: '얼마 아꼈는지 보여요', act: '이 영수증 넣어 보기' },
    { title: '같이 살면 함께 써요', act: '가족 초대하기' },
  ];
  for (const [i, s] of steps.entries()) {
    await expect(tut(page)).toContainText(s.title);
    await tut(page).getByRole('button').filter({ hasText: s.act }).first().click();
    if (i < steps.length - 1) {
      await tut(page).getByRole('button', { name: '다음' }).click();
    }
  }
  await tut(page).getByRole('button', { name: '사용법 닫기' }).click();

  await expect(tut(page)).not.toHaveClass(/show/);

  // 연습에서 넣은 재료·영수증이 진짜 냉장고에 들어가면 안 돼요
  await tab(page, '냉장고');
  await expect(page.locator('.food-row:visible')).toHaveCount(0);
  await tab(page, '홈');
  await expect(page.getByRole('button', { name: /1분 눌러보기/ })).toHaveCount(0);

  // 다시 들어와도 링크는 다시 안 나와요 (본 기록은 계정에 남아요)
  await page.reload();
  await expect(page.locator('#onboard')).not.toHaveClass(/show/, { timeout: 20_000 });
  await tab(page, '홈');
  await expect(page.getByRole('button', { name: /1분 눌러보기/ })).toHaveCount(0);
});

test('1분 눌러보기의 작은 영수증도 보이는 금액을 더하면 합계와 같아요', async ({ page }) => {
  await signUp(page);
  await page.evaluate(() => openTutorial());
  for (let i = 0; i < 3; i++) await tut(page).getByRole('button', { name: '다음' }).click();
  await expect(tut(page)).toContainText('얼마 아꼈는지 보여요');
  const nums = await tut(page).locator('.tut-photo-sm .tut-receipt p').evaluateAll(ps => ps
    .filter(p => getComputedStyle(p).display !== 'none')
    .map(p => ({ sum: p.classList.contains('sum'), won: Number(p.lastElementChild.textContent.replace(/[^0-9]/g, '')) })));
  const shown = nums.filter(n => !n.sum).reduce((a, n) => a + n.won, 0);
  const total = nums.find(n => n.sum).won;
  expect(shown).toBe(total);
});

test('1분 눌러보기는 三 메뉴의 [사용법 다시 보기]로 언제든 다시 열 수 있어요', async ({ page }) => {
  await signUp(page);
  await page.locator('#menuBtn').click();
  await page.getByRole('button', { name: /사용법 다시 보기/ }).click();
  await expect(tut(page)).toHaveClass(/show/);
  await expect(tut(page)).toContainText('사진 한 장이면 정리 끝');
  await tut(page).getByRole('button', { name: '닫기' }).first().click();
  await expect(tut(page)).not.toHaveClass(/show/);
});
