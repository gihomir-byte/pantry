import { test, expect, signUp, addIngredient, waitSaved, tab } from './helpers.mjs';

const modal = page => page.locator('#modalContent');
const mission = (page, text) => page.locator('#page-home .ms-row').filter({ hasText: text });

async function pickSeasonings(page) {
  await tab(page, '홈');
  await page.getByRole('button', { name: '양념 고르기' }).click();
  await modal(page).getByRole('button', { name: /간장/ }).first().click();
  await modal(page).getByRole('button', { name: '이렇게 저장' }).click();
}

test('미션 3개를 다 하면 100P가 쌓이고, 다시 들어와도 그대로예요', async ({ page }) => {
  await signUp(page);
  await addIngredient(page, '두부');
  await pickSeasonings(page);

  // 1번: 새 재료를 넣었으니 이미 끝
  await expect(mission(page, '새로 들어온 재료')).toContainText('했어요');
  // 3번은 1·2번 전에는 잠겨 있어요
  await expect(mission(page, '실제 냉장고').getByRole('button')).toBeDisabled();

  // 2번
  await mission(page, '오늘 사용한 재료').getByRole('button', { name: '확인하기' }).click();
  await modal(page).getByRole('button', { name: '오늘은 사용한 재료가 없어요' }).click();

  // 3번: 냉장고 탭으로 가서, 평소처럼 고치고 [다 맞아요]
  await mission(page, '실제 냉장고').getByRole('button', { name: '확인하기' }).click();
  await expect(page.locator('#page-storage')).toHaveClass(/active/);
  await expect(page.locator('#fridgeCheckBar')).toBeVisible();
  await page.locator('#fcDone').click();
  await expect(page.locator('#page-home')).toHaveClass(/active/);
  await expect(mission(page, '실제 냉장고')).toContainText('했어요');
  // 3개 다 하면 축하 창이 떠요. 닫고 나서 아래 탭을 눌러요
  await modal(page).getByRole('button', { name: '좋아요' }).click();

  await tab(page, '홈');
  await expect(page.locator('#page-home')).toContainText('100P', { timeout: 15_000 });

  // 포인트는 서버가 세요. 새로 고침해도 100P
  await waitSaved(page);
  await page.reload();
  await tab(page, '홈');
  await expect(page.locator('#page-home')).toContainText('100P', { timeout: 15_000 });
});

test('빈 냉장고에서는 미션 대신 채우기 안내가 나와요', async ({ page }) => {
  await signUp(page);
  await expect(page.locator('#page-home')).toContainText('새로 사는 것부터 넣어 주세요');
  await expect(page.locator('#page-home .ms-row:visible')).toHaveCount(0);
});

test('미션 3번은 냉장고 탭에서 이름·소비기한까지 제대로 고치고 끝내요', async ({ page }) => {
  await signUp(page);
  await addIngredient(page, '두부');
  await pickSeasonings(page);
  await mission(page, '오늘 사용한 재료').getByRole('button', { name: '확인하기' }).click();
  await modal(page).getByRole('button', { name: '오늘은 사용한 재료가 없어요' }).click();

  await mission(page, '실제 냉장고').getByRole('button', { name: '확인하기' }).click();
  const bar = page.locator('#fridgeCheckBar');
  await expect(bar).toBeVisible();

  // 냉장고 탭의 고치기 화면 그대로: 이름과 소비기한을 바꿔요
  await page.locator('#storageList .food-info').filter({ hasText: '두부' }).click();
  await modal(page).getByRole('button', { name: '고치기', exact: true }).click();
  await page.locator('#editName').fill('연두부');
  await modal(page).locator('input[name=expiry]').fill('2030-01-01');
  await modal(page).getByRole('button', { name: '저장하기' }).click();
  await expect(page.locator('#storageList')).toContainText('연두부');

  // 고쳐도 미션은 [다 맞아요]를 눌러야 끝나요
  await expect(bar).toBeVisible();
  await page.locator('#fcDone').click();
  await expect(mission(page, '실제 냉장고')).toContainText('했어요');
  await modal(page).getByRole('button', { name: '좋아요' }).click();
  await tab(page, '냉장고');
  await expect(bar).toBeHidden();
});

test('레시피 없이 요리했어요: 바로 쓴 재료를 고르고, 미션 2번엔 [재료 고치기]가 없어요', async ({ page }) => {
  await signUp(page);
  await addIngredient(page, '두부', 2);
  await pickSeasonings(page);

  await mission(page, '오늘 사용한 재료').getByRole('button', { name: '확인하기' }).click();
  await modal(page).getByRole('button', { name: '요리했어요' }).click();
  await modal(page).getByRole('button', { name: '레시피 없이 기록하기' }).click();

  // 쓴 재료 고르기 창이 바로 열려요
  await expect(modal(page)).toContainText('오늘 쓴 재료 고치기');
  await modal(page).getByRole('button', { name: '+ 쓴 재료 더 고르기' }).click();
  await modal(page).getByRole('button', { name: /두부/ }).click();
  await modal(page).getByRole('button', { name: '이렇게 고치기' }).click();

  const row2 = mission(page, '오늘 사용한 재료');
  await expect(row2).toContainText('했어요');
  await expect(row2.getByRole('button', { name: '재료 고치기' })).toHaveCount(0);
  await tab(page, '냉장고');
  await expect(page.locator('#storageList .food-row').filter({ hasText: '두부' })).toContainText(/1\s?(개|모)/);
});

// ── 2026-12-18 사용자 제보: 장보기·요리로 미션이 끝나는지 헷갈림 ──
async function addShopping(page, name) {
  await tab(page, '장보기');
  await page.getByRole('button', { name: '＋ 직접 넣기' }).click();
  await modal(page).getByPlaceholder('예: 우유').fill(name);
  await modal(page).getByRole('button', { name: '장보기에 넣기' }).click();
  await expect(page.locator('#shoppingList')).toContainText(name);
}

test('장보기 [샀어요]만 눌러도 미션 1번이 끝나고, 같은 알림에서 알려 줘요', async ({ page }) => {
  await signUp(page);
  await addIngredient(page, '두부');
  await pickSeasonings(page);
  // 오늘 1번을 아직 안 한 상태로 만들려고, 재료 넣기는 어제 한 것처럼 지워요
  await page.evaluate(() => { delete ledger.missions[datePlus(0)]; renderAll(); });
  await expect(mission(page, '새로 들어온 재료')).toContainText('[샀어요]를 눌러도');

  await addShopping(page, '계란');
  await expect(page.locator('#shopMissionHint')).toContainText('미션');
  await page.locator('.shopping-row').filter({ hasText: '계란' }).getByRole('button', { name: '샀어요' }).click();
  await expect(page.locator('#toast')).toContainText('오늘 미션 1개 끝');
  await expect(page.locator('#shopMissionHint')).toBeEmpty();

  await tab(page, '홈');
  await expect(mission(page, '새로 들어온 재료')).toContainText('했어요');
});

test('[버렸어요]도 미션 2번(사용한 재료)으로 쳐요', async ({ page }) => {
  await signUp(page);
  await addIngredient(page, '두부');
  await addIngredient(page, '양파');
  await pickSeasonings(page);
  await tab(page, '냉장고');
  await page.getByRole('button', { name: '두부 남은 양 바꾸기' }).click();
  await modal(page).getByRole('button', { name: '상해서 버렸어요' }).click();
  await tab(page, '홈');
  await expect(mission(page, '오늘 사용한 재료')).toContainText('했어요');
});

test('[요리했어요]는 바로 줄이지 않고, 만든 요리를 먼저 골라요', async ({ page }) => {
  await signUp(page);
  await addIngredient(page, '두부', 2);
  // 직접 쓴 레시피를 만드는 중으로 (03-recipe-cook 과 같은 방법)
  await tab(page, '레시피');
  await page.getByRole('button', { name: '링크 없이 직접 쓰기' }).click();
  await page.locator('#reName').fill('두부조림');
  await page.locator('#reIng').fill('두부 1모\n대파 1대');
  await page.locator('#reSea').fill('간장 2큰술');
  await page.locator('#reSteps').fill('두부를 썰어요\n졸여요');
  await page.getByRole('button', { name: '레시피북에 넣기' }).click();
  await modal(page).getByRole('button', { name: '이렇게 저장' }).click();
  await modal(page).getByRole('button', { name: '이 요리 만들기' }).click();
  await page.evaluate(() => closeModal());
  await pickSeasonings(page);

  await mission(page, '오늘 사용한 재료').getByRole('button', { name: '확인하기' }).click();
  await modal(page).getByRole('button', { name: '요리했어요' }).click();
  await expect(modal(page)).toContainText('오늘 뭐 만들었어요?');
  const pick = modal(page).locator('.pick-row').filter({ hasText: '두부조림' });
  await expect(pick).toContainText('만드는 중');
  await pick.click();
  // 별점 창 안에 미션이 끝났다고 적혀 있어요
  await expect(modal(page)).toContainText('오늘 미션 1개 끝');
});

test('가족 중 한 명이 미션을 하면 같은 냉장고 가족도 끝난 걸로 보여요', async ({ browser }) => {
  const ctxA = await browser.newContext();
  const ctxB = await browser.newContext();
  const a = await ctxA.newPage();
  const b = await ctxB.newPage();

  await signUp(a);
  await addIngredient(a, '두부');
  await pickSeasonings(a);
  await waitSaved(a);
  await a.locator('#menuBtn').click();
  await a.getByRole('button', { name: /가족 초대하기/ }).click();
  const codeEl = a.locator('#obCode');
  await expect(codeEl).toHaveText(/^[A-Z0-9]{3}\s?[A-Z0-9]{3}$/, { timeout: 15_000 });
  const code = (await codeEl.innerText()).replace(/\s/g, '');
  await a.locator('#obInviteLater').click();

  await signUp(b);
  await b.locator('#menuBtn').click();
  await b.getByRole('button', { name: /초대 번호 넣기/ }).click();
  await b.locator('#inviteCode').fill(code);
  await b.locator('[data-screen="code"]').getByRole('button', { name: '다음' }).click();
  await b.locator('#obJoinName').fill('짝꿍');
  await b.locator('#obJoinBtn').click();
  await expect(b.locator('#onboard')).not.toHaveClass(/show/, { timeout: 15_000 });

  // B가 오늘 사용한 재료 미션을 해요
  await tab(b, '홈');
  await mission(b, '오늘 사용한 재료').getByRole('button', { name: '확인하기' }).click();
  await modal(b).getByRole('button', { name: '오늘은 사용한 재료가 없어요' }).click();
  await waitSaved(b);

  // A에게도 끝난 걸로 보이고, 누가 했는지 작게 보여요
  await a.reload();
  await tab(a, '홈');
  await expect(mission(a, '오늘 사용한 재료')).toContainText('했어요');
  await expect(mission(a, '오늘 사용한 재료')).toContainText('짝꿍님이 했어요');
  await ctxA.close();
  await ctxB.close();
});
