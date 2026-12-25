import { test, expect, signUp, signIn, addIngredient, waitSaved, tab, foodRow, PASSWORD } from './helpers.mjs';

const modal = page => page.locator('#modalContent');
const active = page => page.locator('[id^=page-].active');

async function menu(page, name) {
  await page.locator('#menuBtn').click();
  await page.getByRole('button', { name }).first().click();
}

test('三 메뉴의 내 포인트 창과 포인트 내역이 열려요', async ({ page }) => {
  await signUp(page);
  await menu(page, /내 포인트/);
  await expect(modal(page)).toContainText('모은 포인트');
  await expect(modal(page)).toContainText('5,900P');
  await modal(page).getByRole('button', { name: '포인트 내역 보기' }).click();
  await expect(modal(page)).toContainText(/내역|아직/);
});

test('우리 집 양념을 체크하면 양념 칸에 저장되고 새로 고침해도 남아요', async ({ page }) => {
  await signUp(page);
  await menu(page, /우리 집 양념/);
  await active(page).getByRole('button', { name: '체크하기' }).click();
  // 많이 쓰는 양념은 미리 골라져 있어요. 굴소스·된장을 더하고 설탕은 빼요.
  const chip = name => modal(page).locator('.pchip').filter({ hasText: new RegExp(`^✓${name}$`) });
  await expect(chip('설탕')).toHaveClass(/\bon\b/);
  await chip('굴소스').click();
  await chip('된장').click();
  await chip('설탕').click();
  await expect(chip('굴소스')).toHaveClass(/\bon\b/);
  await expect(chip('설탕')).not.toHaveClass(/\bon\b/);
  await modal(page).getByRole('button', { name: '이렇게 저장' }).click();
  await expect(active(page)).toContainText('굴소스');
  await expect(active(page)).toContainText('된장');
  await expect(active(page)).not.toContainText('설탕');

  await waitSaved(page);
  await page.reload();
  await menu(page, /우리 집 양념/);
  await expect(active(page)).toContainText('굴소스');
  await expect(active(page)).not.toContainText('설탕');
});

test('내 정보에서 냉장고 이름과 내 이름을 바꾸면 위쪽 줄에 바로 보이고 저장돼요', async ({ page }) => {
  await signUp(page);
  await menu(page, /내 정보/);
  await page.locator('#householdName').fill('자취방 냉장고');
  await page.locator('#householdName').press('Enter');
  await page.locator('#householdName').blur();
  await expect(page.locator('header')).toContainText('자취방 냉장고');

  await page.locator('#myNameInput').fill('민지');
  await page.locator('#myNameInput').blur();
  await expect(page.locator('#fridgeMembers')).toContainText('민지');

  await waitSaved(page);
  await page.reload();
  await expect(page.locator('header')).toContainText('자취방 냉장고', { timeout: 15_000 });
  await menu(page, /내 정보/);
  await expect(page.locator('#myNameInput')).toHaveValue('민지');
});

test('궁금한 점 물어보기와 오픈소스·출처가 열려요', async ({ page }) => {
  await signUp(page);
  await menu(page, /궁금한 점/);
  await expect(modal(page)).toContainText('fridzip.help@gmail.com');
  await page.evaluate(() => closeModal());
  await menu(page, /오픈소스/);
  await expect(modal(page)).toContainText('Pretendard');
  await expect(modal(page)).toContainText('SIL Open Font License');
});

test('로그아웃하면 첫 화면으로 가고, 다시 로그인하면 내 재료가 그대로예요', async ({ page }) => {
  const email = await signUp(page);
  await addIngredient(page, '두부');
  await waitSaved(page);
  await menu(page, /내 정보/);
  await active(page).getByRole('button', { name: '로그아웃' }).click();
  await expect(page.locator('#onboard')).toHaveClass(/show/);
  await expect(page.locator('#obEmailStart')).toBeVisible();

  await signIn(page, email);
  await tab(page, '냉장고');
  await expect(foodRow(page, '두부')).toHaveCount(1);
});

test('계정을 지우면 다시 그 이메일로 로그인할 수 없어요', async ({ page }) => {
  const email = await signUp(page);
  await addIngredient(page, '두부');
  await menu(page, /내 정보/);
  await active(page).getByRole('button', { name: '계정 지우기' }).click();
  await expect(modal(page)).toContainText('계정을 지울까요?');
  await page.locator('#delAccBtn').click();
  await expect(page.locator('#onboard')).toHaveClass(/show/, { timeout: 15_000 });

  await page.goto('/');
  await page.locator('#obEmailStart').click();
  await page.locator('#obEmailSwitch').click();
  await expect(page.locator('#authEmail')).toBeFocused();
  await page.locator('#authEmail').fill(email);
  await page.locator('#authPassword').fill(PASSWORD);
  await page.locator('#obEmailSubmit').click();
  await expect(page.locator('#authMessage')).toContainText(/맞지 않아요/);
});

test('있던 양념을 없다고 표시하면 장보기 [미리 사 두면 좋아요]에 나오고, [넣기]로 담을 수 있어요', async ({ page }) => {
  await signUp(page);
  await menu(page, /우리 집 양념/);
  await active(page).getByRole('button', { name: '체크하기' }).click();
  const chip = name => modal(page).locator('.pchip').filter({ hasText: new RegExp(`^✓${name}$`) });
  // 처음 고를 때 뺀 양념(설탕)은 '떨어진 양념'으로 치지 않아요
  await chip('설탕').click();
  await modal(page).getByRole('button', { name: '이렇게 저장' }).click();

  // 있던 간장을 다 썼다고 끄기
  await active(page).getByText(/있는 양념 \d+가지/).click();
  await expect(chip('간장')).toHaveClass(/\bon\b/);
  await chip('간장').click();
  await modal(page).getByRole('button', { name: '이렇게 저장' }).click();

  await tab(page, '장보기');
  const soon = page.locator('#buySoon');
  const row = soon.locator('.shopping-row').filter({ hasText: '간장' });
  await expect(row).toContainText('다 떨어졌어요');
  await expect(soon).not.toContainText('설탕');
  // 저절로 장보기에 들어가지는 않아요
  await expect(page.locator('#shoppingList')).not.toContainText('간장');

  await row.getByRole('button', { name: '넣기' }).click();
  await expect(page.locator('#shoppingList')).toContainText('간장');
  await expect(soon.locator('.shopping-row').filter({ hasText: '간장' })).toHaveCount(0);

  // 사면 양념 칸만 채우고 냉장고 재료로는 넣지 않아요
  await page.locator('#shoppingList .shopping-row').filter({ hasText: '간장' }).getByRole('button', { name: '샀어요' }).click();
  await expect(page.locator('#shoppingList')).not.toContainText('간장');
  await expect(soon.locator('.shopping-row').filter({ hasText: '간장' })).toHaveCount(0);
  await tab(page, '냉장고');
  await expect(foodRow(page, '간장')).toHaveCount(0);
});

test('앱 아이콘 바탕은 앱 안 버튼과 같은 색 하나예요', async ({ page }) => {
  await page.goto('/index.html');
  const r = await page.evaluate(async () => {
    const list = (await (await fetch('/manifest.json')).json()).icons.filter(i => i.purpose === 'maskable');
    const colors = [];
    for (const { src } of list) {
      const img = new Image(); img.src = src; await img.decode();
      const c = document.createElement('canvas'); c.width = img.width; c.height = img.height;
      const g = c.getContext('2d'); g.drawImage(img, 0, 0);
      for (const y of [0, img.height - 1]) colors.push('#' + [...g.getImageData(0, y, 1, 1).data.slice(0, 3)].map(v => v.toString(16).padStart(2, '0')).join('').toUpperCase());
    }
    return { brand: getComputedStyle(document.documentElement).getPropertyValue('--brand').trim().toUpperCase(), colors };
  });
  expect(r.colors).toEqual(Array(4).fill(r.brand));
});
