import { test, expect, signUp, addIngredient, waitSaved, tab, foodRow } from './helpers.mjs';

const modal = page => page.locator('#modalContent');

async function writeRecipe(page) {
  await tab(page, '레시피');
  await page.getByRole('button', { name: '링크 없이 직접 쓰기' }).click();
  await page.locator('#reName').fill('두부조림');
  await page.locator('#reIng').fill('두부 1모\n대파 1대');
  await page.locator('#reSea').fill('간장 2큰술');
  await page.locator('#reSteps').fill('두부를 썰어요\n졸여요');
  await page.getByRole('button', { name: '레시피북에 넣기' }).click();
  // 레시피에 나온 양념 중 집에 있는 것 묻기
  await modal(page).getByRole('button', { name: '이렇게 저장' }).click();
  await expect(modal(page)).toContainText('두부조림');
}

test('직접 쓴 레시피로 요리하면 없는 재료는 장보기에, 쓴 재료는 냉장고에서 줄어요', async ({ page }) => {
  await signUp(page);
  await addIngredient(page, '두부', 2);
  await writeRecipe(page);

  // 1인분: 두부 1/2모 있음, 대파 없음
  await expect(modal(page)).toContainText('있는 재료 1개 · 사야 할 재료 1개');
  await modal(page).getByRole('button', { name: '이 요리 만들기' }).click();
  await expect(modal(page)).toContainText('살 재료 1개를 장보기에 넣었어요');

  // 만드는 동안: 장보기에 대파가 두부조림 몫으로 들어가 있어요
  await page.evaluate(() => closeModal());
  await tab(page, '장보기');
  await expect(page.locator('#shoppingList')).toContainText('대파');
  await expect(page.locator('#shoppingList')).toContainText('두부조림'); // 어느 레시피에서 왔는지
  await waitSaved(page);
  await page.reload();
  await tab(page, '장보기');
  await expect(page.locator('#shoppingList')).toContainText('대파');

  // 요리 끝내기: 두부가 1/2모 줄고, 다 먹은 요리 몫의 대파는 장보기에서 빠져요
  await tab(page, '레시피');
  await page.locator('.ck-row').filter({ hasText: '두부조림' }).getByRole('button', { name: '요리 끝내기' }).click();
  await expect(modal(page)).toContainText('레시피만큼 줄였어요');
  await modal(page).getByRole('button', { name: '건너뛰기' }).click();

  await tab(page, '냉장고');
  await expect(foodRow(page, '두부')).toContainText('1.5');
  await tab(page, '장보기');
  await expect(page.locator('#shoppingList')).not.toContainText('대파');
});

test('레시피를 지우면 레시피북에서 사라져요', async ({ page }) => {
  await signUp(page);
  await writeRecipe(page);
  await modal(page).getByRole('button', { name: '레시피 지우기' }).click();
  // 정말 지울지 한 번 더 물어요
  await modal(page).getByRole('button', { name: '지울게요' }).click();
  await expect(page.locator('#page-recipes')).not.toContainText('두부조림');
});

test('만드는 중인 요리를 그만 만들면 그 요리 몫 장보기 재료도 빠지고, 빠졌다고 알려 줘요', async ({ page }) => {
  await signUp(page);
  await addIngredient(page, '두부', 2);
  await writeRecipe(page);
  await modal(page).getByRole('button', { name: '이 요리 만들기' }).click();
  await expect(modal(page)).toContainText('살 재료 1개를 장보기에 넣었어요');
  // 누르기 전에 미리 알려 줘요
  await expect(modal(page)).toContainText('그만 만들기를 누르면 이 요리 때문에 장보기에 넣은 재료도 빠져요');

  await modal(page).getByRole('button', { name: '그만 만들기' }).click();
  await expect(modal(page)).toContainText('장보기에서 이 요리 재료 1개도 뺐어요');
  await page.evaluate(() => closeModal());
  await tab(page, '장보기');
  await expect(page.locator('#shoppingList')).not.toContainText('대파');
});

test('옛날에 재료 칸에 들어간 페퍼론치노도 우리 집 양념에 있다고 하면 레시피에 있어요로 나와요', async ({ page }) => {
  await signUp(page);
  // 12/02 전에 저장한 레시피처럼 페퍼론치노가 재료 칸에 들어 있어요 (기기에 저장된 옛 모양 그대로 불러와요)
  await page.evaluate(() => {
    pantry.setup = true; pantry.items = Object.assign({}, pantry.items, { '페퍼론치노': 'out' });
    save();
    localStorage.setItem('ms_recipebook', JSON.stringify([{ id: 'rold1', name: '알리오올리오', ingredients: [['파스타면', 100, 'g'], ['페퍼론치노', 3, '개']], seasonings: [['올리브유', 3, '큰술']], steps: ['면을 삶아요'] }]));
    load(); renderAll(); showRecipe('rold1');
  });
  await modal(page).getByRole('button', { name: '이 요리 만들기' }).click();
  await page.evaluate(() => closeModal());
  await tab(page, '장보기');
  await expect(page.locator('#shoppingList')).toContainText('페퍼론치노');

  // 우리 집 양념에서 페퍼론치노를 있다고 표시해요
  await page.evaluate(() => openPantrySheet());
  await page.locator('#pantrySearch').fill('페퍼론치노');
  await page.locator('#pantryChips .pchip', { hasText: '페퍼론치노' }).click();
  await page.locator('#pantrySaveBtn').click();

  await page.evaluate(() => showRecipe('rold1'));
  const row = modal(page).locator('.rd-ing', { hasText: '페퍼론치노' });
  await expect(row).toContainText('있어요');
  await expect(row).not.toContainText('장보기에 있어요');
});

test('레시피 정리 기다림 문구는 두 줄: 꼼꼼히 정리한다는 말과 30초', async ({ page }) => {
  await signUp(page);
  const html = await page.evaluate(() => importLoadingHtml());
  expect(html).toContain('30초쯤 걸려요');
  expect(html).toContain('AI가 레시피를 꼼꼼히 정리하고 있어요');
  expect(html).not.toContain('앱을 나가도'); // 최대 두 줄 (사용자 결정 12/17)
  expect(html).not.toContain('10초');
});

test('레시피·영수증 기다림은 진행 막대: 예상 시간에 맞춰 차오르다 끝 직전에 멈추고, 결과가 오면 끝까지 채워요', async ({ page }) => {
  await signUp(page);
  const r = await page.evaluate(async () => {
    const html = importLoadingHtml();
    // 예상 시간 안에서는 끝까지 안 차고, 아무리 오래 걸려도 95%를 넘지 않아요
    const mid = progAt(RECIPE_WAIT_MS, RECIPE_WAIT_MS), late = progAt(10 * 60000, RECIPE_WAIT_MS);
    const box = document.createElement('div');
    box.innerHTML = progressBarHtml(Date.now() - 5000, RECEIPT_WAIT_MS, '사진 읽기 진행');
    document.body.appendChild(box);
    startProgress();
    const before = Number(box.querySelector('.nk-prog').getAttribute('aria-valuenow'));
    await fillProgress(box);
    const after = box.querySelector('.nk-prog').getAttribute('aria-valuenow');
    box.remove();
    return { bar: html.includes('role="progressbar"'), spin: html.includes('spin'), mid, late, before, after };
  });
  expect(r.bar).toBe(true);
  expect(r.spin).toBe(false);
  expect(r.mid).toBeGreaterThan(0.6);
  expect(r.mid).toBeLessThan(0.9);
  expect(r.late).toBeLessThanOrEqual(0.95);
  expect(r.before).toBeGreaterThan(0);
  expect(r.before).toBeLessThan(100);
  expect(r.after).toBe('100');
});
