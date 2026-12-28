// 아직 서버에 못 보낸 것이 사라지지 않는지 봐요 (2026-12-28 점검에서 찾은 오류)
import { test, expect, signUp, signIn, addIngredient, tab, foodRow, waitSaved, allowConsoleError } from './helpers.mjs';

const serverNames = page => page.evaluate(async () => {
  const { data } = await sb.from('households').select('id, state').eq('id', currentHouseholdId).single();
  return (data.state.inventory || []).map(x => x.name).sort();
});
// 화면을 안 거치고 바로 넣기 (저장은 앱과 같은 save()로)
const quickAdd = (page, name) => page.evaluate(n => {
  inventory.push({ id: uid(), name: n, qty: 1, unit: '개', category: '채소', location: '냉장' });
  save(); renderAll();
}, name);
const newFridgeId = page => page.evaluate(async () => {
  const { data, error } = await sb.rpc('create_fridge', { p_name: '둘째 냉장고' });
  if (error) throw error;
  await loadMyFridges();
  return data;
});
const ready = page => page.waitForFunction(() => cloudReady, null, { timeout: 15_000 });

test('인터넷이 끊긴 채 고치고 앱을 다시 열어도 그대로 있어요', async ({ page, context }) => {
  allowConsoleError(page, /./);
  await signUp(page);
  await addIngredient(page, '두부');
  await addIngredient(page, '사과');
  await waitSaved(page);

  await context.setOffline(true);
  await addIngredient(page, '오이');
  await page.evaluate(() => pickLevel(inventory.find(x => x.name === '사과').id, 0));
  await page.evaluate(() => { persistCloudState = async () => {}; }); // 다시 이어지기 전에 앱이 꺼진 것처럼
  await context.setOffline(false);

  await page.reload();
  await ready(page);
  await tab(page, '냉장고');
  await expect(foodRow(page, '두부')).toHaveCount(1);
  await expect(foodRow(page, '오이')).toHaveCount(1);
  await expect(foodRow(page, '사과')).toHaveCount(0);
  await expect.poll(() => serverNames(page)).toEqual(['두부', '오이']);
  expect(await page.evaluate(() => localStorage.getItem('ms_base'))).toBeNull();
});

test('끊긴 사이 가족이 고친 것과 내가 고친 것이 둘 다 남아요', async ({ page, browser }) => {
  allowConsoleError(page, /./);
  const email = await signUp(page);
  await addIngredient(page, '두부');
  await addIngredient(page, '사과');
  await waitSaved(page);
  await page.evaluate(() => { persistCloudState = async () => {}; });
  await quickAdd(page, '오이');
  const saved = await page.evaluate(() => ({ ...localStorage }));
  await page.goto('about:blank');

  // 다른 휴대폰에서 사과를 지우고 배를 넣어요
  const ctx = await browser.newContext();
  const other = await ctx.newPage();
  await signIn(other, email);
  await ready(other);
  await other.evaluate(() => { inventory = inventory.filter(x => x.name !== '사과'); save(); });
  await quickAdd(other, '배');
  await waitSaved(other);

  await page.goto('/');
  expect(Object.keys(saved)).toContain('ms_base');
  await ready(page);
  await expect.poll(() => serverNames(page)).toEqual(['두부', '배', '오이']);
  expect(await page.evaluate(() => inventory.map(x => x.name).sort())).toEqual(['두부', '배', '오이']);
  await ctx.close();
});

test('냉장고를 불러오는 중에 넣은 재료도 남아요', async ({ page }) => {
  await signUp(page);
  await addIngredient(page, '두부');
  await waitSaved(page);
  await page.route('**/rest/v1/household_members*', async r => { await new Promise(s => setTimeout(s, 2500)); await r.continue(); });
  await page.reload();
  await page.waitForFunction(() => currentUser && !cloudReady && inventory.length === 1);
  await quickAdd(page, '오이');
  await ready(page);
  await expect.poll(() => serverNames(page)).toEqual(['두부', '오이']);
});

test('저장 공간이 모자라도 멈추지 않고 서버에 저장해요', async ({ page }) => {
  await signUp(page);
  await addIngredient(page, '두부');
  await waitSaved(page);
  await page.evaluate(() => {
    const real = Storage.prototype.setItem;
    Storage.prototype.setItem = function (k, v) {
      if (['ms_base', 'ms_recipebook', 'ms_pantry'].includes(k)) throw new DOMException('full', 'QuotaExceededError');
      return real.call(this, k, v);
    };
  });
  await quickAdd(page, '오이');
  await expect.poll(() => serverNames(page)).toEqual(['두부', '오이']);
});

test('끊긴 동안에는 냉장고가 안 바뀌고, 고친 것도 안 사라져요', async ({ page, context }) => {
  allowConsoleError(page, /./);
  await signUp(page);
  await addIngredient(page, '두부');
  await waitSaved(page);
  const first = await page.evaluate(() => currentHouseholdId);
  const second = await newFridgeId(page);

  await context.setOffline(true);
  await quickAdd(page, '오이');
  await page.evaluate(h => switchFridge(h), second);
  await expect(page.locator('#toast')).toContainText('인터넷이 연결되면 바꿀 수 있어요');
  expect(await page.evaluate(() => currentHouseholdId)).toBe(first);

  await context.setOffline(false);
  await expect.poll(() => serverNames(page)).toEqual(['두부', '오이']);
  await page.evaluate(h => switchFridge(h), second);
  expect(await page.evaluate(() => ({ hid: currentHouseholdId, n: inventory.length }))).toEqual({ hid: second, n: 0 });
  expect(await serverNames(page)).toEqual([]);
});

test('저장이 안 됐으면 냉장고를 바꾸지 않고, 못 보낸 것이 다른 냉장고에 섞이지 않아요', async ({ page }) => {
  allowConsoleError(page, /./);
  await signUp(page);
  await addIngredient(page, '두부');
  await waitSaved(page);
  const first = await page.evaluate(() => currentHouseholdId);
  const second = await newFridgeId(page);
  await page.route('**/rpc/save_household_patch', r => r.abort());
  await quickAdd(page, '오이');
  await page.evaluate(h => switchFridge(h), second);
  await expect(page.locator('#toast')).toContainText('아직 저장하지 못했어요');
  expect(await page.evaluate(() => currentHouseholdId)).toBe(first);

  // 못 보낸 것이 남은 채로 다른 냉장고가 열려도, 첫 냉장고 것은 들어가지 않아요
  await page.evaluate(h => localStorage.setItem('nk_household', h), second);
  await page.unroute('**/rpc/save_household_patch');
  await page.evaluate(() => { persistCloudState = async () => {}; });
  await page.reload();
  await ready(page);
  expect(await page.evaluate(() => ({ hid: currentHouseholdId, n: inventory.length, name: household }))).toEqual({ hid: second, n: 0, name: '둘째 냉장고' });
  await waitSaved(page);
  expect(await serverNames(page)).toEqual([]);
});

test('새 냉장고를 못 불러오면 보던 냉장고에 그대로 있어요', async ({ page }) => {
  allowConsoleError(page, /./);
  await signUp(page);
  await addIngredient(page, '두부');
  await waitSaved(page);
  const first = await page.evaluate(() => currentHouseholdId);
  const second = await newFridgeId(page);
  await page.route(u => u.pathname.endsWith('/households') && u.search.includes(second), r => r.abort());
  await page.evaluate(h => switchFridge(h), second);
  expect(await page.evaluate(() => ({ hid: currentHouseholdId, names: inventory.map(x => x.name), ok: cloudReady }))).toEqual({ hid: first, names: ['두부'], ok: true });
});

test('재료를 넣자마자 로그아웃해도 저장돼요', async ({ page }) => {
  const email = await signUp(page);
  await addIngredient(page, '두부');
  await waitSaved(page);
  await quickAdd(page, '오이');
  await page.evaluate(() => signOut());
  await expect(page.locator('#onboard')).toHaveClass(/show/);
  expect(await page.evaluate(() => [localStorage.getItem('ms_inventory'), localStorage.getItem('ms_base')])).toEqual([null, null]);
  await signIn(page, email);
  await ready(page);
  expect(await page.evaluate(() => inventory.map(x => x.name).sort())).toEqual(['두부', '오이']);
});

test('저장을 못 했으면 로그아웃하기 전에 물어봐요', async ({ page }) => {
  allowConsoleError(page, /./);
  await signUp(page);
  await waitSaved(page);
  await page.route('**/rpc/save_household_patch', r => r.abort());
  await quickAdd(page, '오이');
  await page.evaluate(() => signOut());
  await expect(page.locator('#modalContent')).toContainText('아직 저장하지 못한 것이 있어요');
  await page.unroute('**/rpc/save_household_patch');
  await page.getByRole('button', { name: '다시 저장하기' }).click();
  await expect(page.locator('#onboard')).toHaveClass(/show/);
});

test('저장은 됐는데 답을 못 받고 꺼져도, 그 사이 가족이 고친 것을 되돌리지 않아요', async ({ page, browser }) => {
  allowConsoleError(page, /./);
  const email = await signUp(page);
  await addIngredient(page, '두부');
  await waitSaved(page);
  // 서버에는 저장되고 답만 사라져요
  await page.route('**/rpc/save_household_patch', async r => { await r.fetch(); await r.abort(); });
  await quickAdd(page, '오이');
  await expect.poll(() => serverNames(page)).toEqual(['두부', '오이']);
  await page.waitForFunction(() => !cloudSaving);
  await page.goto('about:blank');
  await page.unroute('**/rpc/save_household_patch');

  const ctx = await browser.newContext();
  const other = await ctx.newPage();
  await signIn(other, email);
  await ready(other);
  await other.evaluate(() => { inventory = inventory.filter(x => x.name !== '오이'); save(); });
  await waitSaved(other);
  expect(await serverNames(other)).toEqual(['두부']);

  await page.goto('/');
  await ready(page);
  await waitSaved(page);
  expect(await page.evaluate(() => inventory.map(x => x.name))).toEqual(['두부']);
  expect(await serverNames(page)).toEqual(['두부']);
  await ctx.close();
});

test('처음에 냉장고를 못 불러와도, 앱으로 돌아오면 다시 불러오고 그 사이 넣은 것도 저장돼요', async ({ page }) => {
  allowConsoleError(page, /./);
  await signUp(page);
  await addIngredient(page, '두부');
  await waitSaved(page);
  await page.route('**/rest/v1/household_members*', r => r.abort());
  await page.reload();
  await page.waitForFunction(() => cloudLoadFailed);
  await quickAdd(page, '오이');
  await page.unroute('**/rest/v1/household_members*');
  await page.evaluate(() => document.dispatchEvent(new Event('visibilitychange')));
  await ready(page);
  await expect.poll(() => serverNames(page)).toEqual(['두부', '오이']);
});
