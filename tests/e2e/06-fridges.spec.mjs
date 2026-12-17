import { test, expect, signUp, addIngredient, waitSaved, tab, foodRow } from './helpers.mjs';

const modal = page => page.locator('#modalContent');
const header = page => page.locator('header');

async function openFridgeSheet(page) {
  await page.locator('#menuBtn').click();
  await page.locator('.dr-fridge').click();
  await expect(modal(page)).toContainText('냉장고 고르기');
}

async function newFridge(page, name) {
  await openFridgeSheet(page);
  await modal(page).getByRole('button', { name: /새 냉장고 만들기/ }).click();
  await page.locator('#newFridgeName').fill(name);
  await page.locator('#newFridgeBtn').click();
  await expect(header(page)).toContainText(name, { timeout: 15_000 });
}

async function switchTo(page, name) {
  await openFridgeSheet(page);
  await modal(page).getByRole('button', { name: new RegExp(name) }).first().click();
  await expect(header(page)).toContainText(name, { timeout: 15_000 });
}

async function inviteCode(page) {
  await page.locator('#menuBtn').click();
  await page.getByRole('button', { name: /가족 초대하기/ }).click();
  const code = page.locator('#obCode');
  await expect(code).toHaveText(/^[A-Z0-9]{3}\s?[A-Z0-9]{3}$/, { timeout: 15_000 });
  const text = (await code.innerText()).replace(/\s/g, '');
  await page.locator('#obInviteLater').click();
  return text;
}

async function joinWithCode(page, code) {
  await page.locator('#menuBtn').click();
  await page.getByRole('button', { name: /초대 번호 넣기/ }).click();
  await page.locator('#inviteCode').fill(code);
  await page.locator('[data-screen="code"]').getByRole('button', { name: '다음' }).click();
  await page.locator('#obJoinName').fill('짝꿍');
  await page.locator('#obJoinBtn').click();
  await expect(page.locator('#onboard')).not.toHaveClass(/show/, { timeout: 15_000 });
}

test('새 냉장고를 만들면 빈 냉장고로 바뀌고, 재료는 냉장고마다 따로예요', async ({ page }) => {
  await signUp(page);
  await addIngredient(page, '두부');
  await waitSaved(page);

  await newFridge(page, '회사 냉장고');
  await tab(page, '냉장고');
  await expect(foodRow(page, '두부')).toHaveCount(0);
  await addIngredient(page, '사과');
  await waitSaved(page);

  await switchTo(page, '우리 집 냉장고');
  await tab(page, '냉장고');
  await expect(foodRow(page, '두부')).toHaveCount(1);
  await expect(foodRow(page, '사과')).toHaveCount(0);

  // 새로 고침하면 마지막에 보던 냉장고가 열려요
  await page.reload();
  await expect(header(page)).toContainText('우리 집 냉장고', { timeout: 15_000 });
});

test('초대 번호로 들어온 가족은 같은 냉장고를 보고, 넣은 재료가 서로 보여요', async ({ browser }) => {
  const ctxA = await browser.newContext();
  const ctxB = await browser.newContext();
  const a = await ctxA.newPage();
  const b = await ctxB.newPage();

  await signUp(a);
  await addIngredient(a, '두부');
  await waitSaved(a);
  const code = await inviteCode(a);

  await signUp(b);
  await addIngredient(b, '내 사과'); // B의 원래 냉장고
  await waitSaved(b);
  await joinWithCode(b, code);

  await tab(b, '냉장고');
  await expect(foodRow(b, '두부')).toHaveCount(1);
  await expect(foodRow(b, '내 사과')).toHaveCount(0);

  // B가 넣은 재료가 A에게도 보여요 (새로 고침 없이 또는 새로 고침 후)
  await addIngredient(b, '계란');
  await waitSaved(b);
  await a.reload();
  await tab(a, '냉장고');
  await expect(foodRow(a, '계란')).toHaveCount(1);
  await expect(foodRow(a, '내 사과')).toHaveCount(0);

  // B는 원래 냉장고로 돌아갈 수 있어요
  await switchTo(b, '우리 집 냉장고');
  await ctxA.close();
  await ctxB.close();
});

test('함께 쓰는 냉장고에서 나가면 그 냉장고가 목록에서 빠져요', async ({ browser }) => {
  const ctxA = await browser.newContext();
  const ctxB = await browser.newContext();
  const a = await ctxA.newPage();
  const b = await ctxB.newPage();

  await signUp(a);
  await newFridge(a, '같이 쓰는 냉장고');
  const code = await inviteCode(a);

  await signUp(b);
  await joinWithCode(b, code);
  await expect(header(b)).toContainText('같이 쓰는 냉장고');

  await b.locator('#menuBtn').click();
  await b.getByRole('button', { name: /내 정보/ }).click();
  await b.getByRole('button', { name: /이 냉장고에서 나가기/ }).click();
  await modal(b).getByRole('button', { name: /나가기|나갈게요/ }).last().click();
  await expect(header(b)).not.toContainText('같이 쓰는 냉장고', { timeout: 15_000 });

  await openFridgeSheet(b);
  await expect(modal(b)).not.toContainText('같이 쓰는 냉장고');
  await ctxA.close();
  await ctxB.close();
});
