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

// 유튜브 사진 서버를 흉내 내요. ok(주소)가 참이면 사진을, 아니면 실패를 줘요.
async function fakeYoutubePhotos(page, ok) {
  const photo = Buffer.from('<svg xmlns="http://www.w3.org/2000/svg" width="480" height="360"><rect width="480" height="360" fill="#c0502a"/></svg>');
  await page.route(/^https:\/\/(i\.ytimg|img\.youtube)\.com\//, route =>
    ok(route.request().url()) ? route.fulfill({ contentType: 'image/svg+xml', body: photo }) : route.abort());
}
const showThumb = (page, r) => page.evaluate(r => {
  document.getElementById('thumbTest')?.remove();
  document.body.insertAdjacentHTML('beforeend', `<div id="thumbTest" class="rb-thumb">${recipeThumb(r)}</div>`);
}, r);
const YT = 'https://www.youtube.com/watch?v=abcdefghijk';

test('저장된 사진이 없어도 유튜브 링크가 있으면 영상 사진이 나와요', async ({ page }) => {
  await fakeYoutubePhotos(page, url => url.includes('img.youtube.com')); // 앞 주소들이 다 막혀도 마지막 주소로 받아요
  await page.goto('/');
  await showThumb(page, { id: 'a', name: '계란볶음밥', image: '', url: YT });
  await expect(page.locator('#thumbTest img')).toHaveAttribute('src', 'https://img.youtube.com/vi/abcdefghijk/hqdefault.jpg');
  await expect(page.locator('#thumbTest img.dish-art')).toHaveCount(0);
});

test('사진을 못 받으면 요리 그림이 나오고, 인터넷이 돌아오면 사진으로 바뀌어요', async ({ page }) => {
  let online = false;
  await fakeYoutubePhotos(page, () => online);
  await page.goto('/');
  await showThumb(page, { id: 'a', name: '계란볶음밥', image: '', url: YT });
  await expect(page.locator('#thumbTest img.dish-art')).toHaveAttribute('src', '/icons/food/fried_rice.svg');
  online = true;
  await page.evaluate(() => window.dispatchEvent(new Event('online')));
  await expect(page.locator('#thumbTest img')).toHaveAttribute('src', /ytimg\.com\/vi\/abcdefghijk/);
});

test('사진도 링크도 없는 레시피는 요리에 맞는 그림이 나와요', async ({ page }) => {
  await page.goto('/');
  const icons = await page.evaluate(() => ['된장찌개', '토마토 파스타', '감자채볶음', '김치전', '이름 모를 요리']
    .map((name, i) => recipeThumb({ id: 't' + i, name }).match(/food\/(\w+)\.svg/)[1]));
  expect(icons).toEqual(['miso_soup', 'fettuccine_pasta', 'frying_pan', 'okonomiyaki', 'frying_pan']);
  for (const i of new Set(icons)) expect((await page.request.get(`/icons/food/${i}.svg`)).ok()).toBeTruthy();
});

test('인터넷 신호가 없어도 몇 초 뒤 스스로 사진을 다시 받아요', async ({ page }) => {
  let round = 0;
  // 처음과 첫 번째 다시 받기는 실패하고, 두 번째 다시 받기에서 돼요
  await fakeYoutubePhotos(page, url => { if (url.includes('maxres')) round++; return round >= 3; });
  await page.goto('/');
  await showThumb(page, { id: 'a', name: '계란볶음밥', image: '', url: YT });
  await expect(page.locator('#thumbTest img.dish-art')).toHaveCount(1);
  await expect(page.locator('#thumbTest img.dish-art')).toHaveCount(0, { timeout: 20_000 });
});

test('인스타그램 사진은 가져온 날 작게 저장하고, 먼저 저장해도 바뀌어요', async ({ page }) => {
  await signUp(page);
  await tab(page, '레시피');
  const src = 'https://scontent.cdninstagram.com/photo.jpg';
  let release; const wait = new Promise(r => { release = r; });
  await page.route(src, async route => {
    await wait;
    await route.fulfill({ contentType: 'image/svg+xml', headers: { 'access-control-allow-origin': '*' },
      body: '<svg xmlns="http://www.w3.org/2000/svg" width="480" height="360"><rect width="480" height="360" fill="#c0502a"/></svg>' });
  });
  await page.evaluate(src => openRecipeEditor({ url: 'https://www.instagram.com/p/x/', source: 'instagram', name: '닭갈비', image: src }), src);
  await page.locator('#reIng').fill('닭다리살 500g');
  await page.getByRole('button', { name: '레시피북에 넣기' }).click();
  release();
  await expect.poll(() => page.evaluate(() => recipes.find(r => r.name === '닭갈비')?.image.slice(0, 15))).toBe('data:image/jpeg');
});

test('유튜브 영상이 비공개돼도 저장해 둔 사진이 나와요', async ({ page }) => {
  let open = true;
  const photo = '<svg xmlns="http://www.w3.org/2000/svg" width="480" height="360"><rect width="480" height="360" fill="#c0502a"/></svg>';
  await page.route(/^https:\/\/(i\.ytimg|img\.youtube)\.com\//, route => open
    ? route.fulfill({ contentType: 'image/svg+xml', headers: { 'access-control-allow-origin': '*' }, body: photo }) : route.abort());
  await signUp(page);
  await tab(page, '레시피');
  await page.evaluate(url => openRecipeEditor({ url, source: 'youtube', name: '계란볶음밥' }), YT);
  await page.locator('#reIng').fill('계란 2개');
  await page.getByRole('button', { name: '레시피북에 넣기' }).click();
  const kept = () => page.evaluate(async () => (await sb.from('recipe_photos').select('photo').eq('household_id', currentHouseholdId)).data?.[0]?.photo.slice(0, 15));
  await expect.poll(kept).toBe('data:image/jpeg');
  await waitSaved(page);

  open = false; // 영상 주인이 비공개로 바꿨어요
  await page.reload();
  await openBook(page);
  await expect(active(page).locator('.rb-thumb img').first()).toHaveAttribute('src', /^data:image\/jpeg/);
  await active(page).getByText('계란볶음밥').first().click();
  await expect(modal(page).locator('a.rd-hero img')).toHaveAttribute('src', /^data:image\/jpeg/);
});

test('저장해 둔 레시피 사진은 다른 냉장고에서 못 봐요', async ({ page, browser }) => {
  await signUp(page);
  const hid = await page.evaluate(async () => {
    const { error } = await sb.from('recipe_photos').insert({ household_id: currentHouseholdId, video_id: 'abcdefghijk', photo: 'data:image/jpeg;base64,AAAA' });
    if (error) throw new Error(error.message);
    return currentHouseholdId;
  });
  const other = await (await browser.newContext()).newPage();
  await signUp(other);
  const seen = await other.evaluate(async hid => {
    const read = await sb.from('recipe_photos').select('video_id').eq('household_id', hid);
    const write = await sb.from('recipe_photos').insert({ household_id: hid, video_id: 'zzzzzzzzzzz', photo: 'data:image/jpeg;base64,AAAA' });
    return { rows: read.data.length, blocked: !!write.error };
  }, hid);
  expect(seen).toEqual({ rows: 0, blocked: true });
  await other.context().close();
});

test('쇼츠 레시피에 직접 넣은 사진은 잘리지 않고 통째로 보여요', async ({ page }) => {
  await page.goto('/');
  expect(await page.evaluate(() => /class="thumb-v"/.test(recipeThumb({ id: 'a', name: '닭갈비', url: 'https://www.youtube.com/shorts/abcdefghijk', image: 'data:image/png;base64,AAAA' })))).toBe(true);
});
