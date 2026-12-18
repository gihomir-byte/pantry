import { test, expect, signUp, waitSaved, tab } from './helpers.mjs';

const modal = page => page.locator('#modalContent');
const active = page => page.locator('[id^=page-].active');

async function writeRecipe(page, name, ingredients) {
  await tab(page, '레시피');
  // 레시피가 하나라도 있으면 위에 [레시피 담기·레시피북·식단] 칸이 생겨요
  const addTab = active(page).locator('.seg, [role=tablist]').getByRole('button', { name: '레시피 담기', exact: true });
  if (await addTab.count()) { await addTab.click(); await expect(page.locator('#page-recipick')).toHaveClass(/active/); }
  await page.getByRole('button', { name: '링크 없이 직접 쓰기' }).click();
  await page.locator('#reName').fill(name);
  await page.locator('#reIng').fill(ingredients.join('\n'));
  await page.locator('#reSteps').fill('만들어요');
  await page.getByRole('button', { name: '레시피북에 넣기' }).click();
  const save = modal(page).getByRole('button', { name: '이렇게 저장' });
  if (await save.waitFor({ timeout: 3000 }).then(() => true, () => false)) await save.click();
  await expect(modal(page)).toContainText(name);
  await page.evaluate(() => closeModal());
}

async function openBook(page) {
  await tab(page, '레시피');
  await active(page).getByRole('button', { name: '레시피북', exact: true }).click();
  // 칸 버튼을 누르면 옆으로 미끄러져 간 뒤에 바뀌어요(0.27초). 다 바뀐 뒤에 다음 일을 해요
  await expect(page.locator('#page-recipes')).toHaveClass(/active/);
}


test('레시피북에서 요리 이름이나 재료로 찾을 수 있어요', async ({ page }) => {
  await signUp(page);
  await writeRecipe(page, '김치볶음밥', ['김치 1컵', '밥 1공기']);
  await writeRecipe(page, '된장찌개', ['두부 1모', '애호박 1개']);
  await openBook(page);
  await expect(active(page)).toContainText('김치볶음밥');
  await expect(active(page)).toContainText('된장찌개');

  await page.locator('#recipeSearch').fill('두부');
  await expect(active(page)).toContainText('된장찌개');
  await expect(active(page)).not.toContainText('김치볶음밥');

  await page.locator('#recipeSearch').fill('볶음');
  await expect(active(page)).toContainText('김치볶음밥');
  await expect(active(page)).not.toContainText('된장찌개');

  // 찾는 동안 글자가 지워지거나 커서가 빠지면 안 돼요
  await expect(page.locator('#recipeSearch')).toHaveValue('볶음');
  await expect(page.locator('#recipeSearch')).toBeFocused();
});

test('인분을 늘리면 재료 양도 같이 늘어요', async ({ page }) => {
  await signUp(page);
  await writeRecipe(page, '계란말이', ['계란 4개']);
  await openBook(page);
  await active(page).getByText('계란말이').first().click();
  await expect(modal(page)).toContainText('원래 레시피는 2인분이에요');
  await expect(modal(page)).toContainText('1인분');
  await expect(modal(page)).toContainText('계란 2개');
  await modal(page).getByRole('button', { name: '1인분 늘리기' }).click();
  await expect(modal(page)).toContainText('2인분');
  await expect(modal(page)).toContainText('계란 4개');
  await modal(page).getByRole('button', { name: '1인분 늘리기' }).click();
  await expect(modal(page)).toContainText('계란 6개');
});

test('레시피를 고치면 바뀐 이름과 재료가 저장돼요', async ({ page }) => {
  await signUp(page);
  await writeRecipe(page, '계란말이', ['계란 4개']);
  await openBook(page);
  await active(page).getByText('계란말이').first().click();
  await modal(page).getByRole('button', { name: '레시피 고치기' }).click();
  await page.locator('#reName').fill('치즈 계란말이');
  await page.locator('#reIng').fill('계란 4개\n치즈 2장');
  await modal(page).getByRole('button', { name: /저장|넣기/ }).last().click();
  const save = modal(page).getByRole('button', { name: '이렇게 저장' });
  if (await save.waitFor({ timeout: 2000 }).then(() => true, () => false)) await save.click();
  await expect(modal(page)).toContainText('치즈 계란말이');
  await expect(modal(page)).toContainText('치즈');

  await waitSaved(page);
  await page.reload();
  await openBook(page);
  await expect(active(page)).toContainText('치즈 계란말이');
  // 고치기 전 레시피가 따로 남으면 안 돼요
  await expect(active(page).getByText('계란말이', { exact: true })).toHaveCount(0);
});

test('단골로 넣고 뺄 수 있어요', async ({ page }) => {
  await signUp(page);
  await writeRecipe(page, '계란말이', ['계란 4개']);
  await openBook(page);
  await active(page).getByText('계란말이').first().click();
  await modal(page).getByRole('button', { name: '단골로 넣기' }).click();
  await expect(modal(page).getByRole('button', { name: '단골에서 빼기' })).toBeVisible();
  await modal(page).getByRole('button', { name: '단골에서 빼기' }).click();
  await expect(modal(page).getByRole('button', { name: '단골로 넣기' })).toBeVisible();
});

test('링크로 넣은 레시피는 사진을 눌러 원본을 볼 수 있어요', async ({ page }) => {
  await signUp(page);
  await tab(page, '레시피');
  const url = 'https://www.instagram.com/p/naengkeum-test/';
  // 링크 가져오기 대신 같은 고치기 창을 바로 열어요 (사진은 큰 그림이어야 보여요)
  await page.evaluate((url) => {
    const c = document.createElement('canvas'); c.width = c.height = 240;
    const g = c.getContext('2d'); g.fillStyle = '#c0502a'; g.fillRect(0, 0, 240, 240);
    openRecipeEditor({ url, source: 'instagram', name: '닭갈비', image: c.toDataURL('image/jpeg') });
  }, url);
  await page.locator('#reIng').fill('닭다리살 500g');
  await page.locator('#reSteps').fill('볶아요');
  await page.getByRole('button', { name: '레시피북에 넣기' }).click();
  const save = modal(page).getByRole('button', { name: '이렇게 저장' });
  if (await save.waitFor({ timeout: 3000 }).then(() => true, () => false)) await save.click();
  await expect(modal(page)).toContainText('닭갈비');

  // 사진 자체가 원본 링크예요. 원본 보기 상자는 따로 없어요
  const hero = modal(page).locator('a.rd-hero');
  await expect(hero).toHaveAttribute('href', url);
  await expect(hero).toContainText('인스타그램에서 보기');
  await expect(modal(page).locator('.rd-source')).toHaveCount(0);
  await expect(modal(page).getByText('사진과 자세한 설명이 있어요')).toHaveCount(0);
  // 사진이 있으면 글자 링크는 숨어 있어요 (겹치는 버튼 없이)
  await expect(modal(page).locator('.rd-src-link')).toBeHidden();

  // 사진을 못 불러오면 글자 링크가 대신 나와요
  await page.evaluate(() => { const img = document.querySelector('a.rd-hero img'); img.dataset.alt = ''; thumbFail(img); });
  await expect(modal(page).locator('a.rd-hero')).toHaveCount(0);
  await expect(modal(page).getByRole('link', { name: '인스타그램에서 원본 보기' })).toHaveAttribute('href', url);
});
