// 냉장고 구독(월 5,900원)과 포인트 쿠폰 → 스토어 결제 잇기 (2026-12-17)
// 구독은 사람이 아니라 냉장고에 붙어요. 가족 모두 혜택, 다른 냉장고에는 안 넘어가요.
// 진짜 애플 결제는 시험할 수 없어서, 결제 알림(store-webhook)이 하는 일은 서버 함수를 직접 불러서 흉내 내요.
import { execFileSync } from 'node:child_process';
import { test, expect, signUp } from './helpers.mjs';

const DB_URL = process.env.TEST_DB_URL || 'postgresql://postgres:postgres@127.0.0.1:54322/postgres';
// 서버 관리자(service_role) 자리에서 SQL 실행 → 첫 칸 값
function sql(q) {
  return execFileSync('psql', [DB_URL, '-X', '-q', '-t', '-A', '-v', 'ON_ERROR_STOP=1', '-c', q], { encoding: 'utf8' }).trim();
}
const lit = s => `'${String(s).replace(/'/g, "''")}'`;
function setSub(hid, { days = 30, renew = true } = {}) {
  sql(`select public.store_set_subscription(${lit(hid)}::uuid, 'naengkeum_monthly', 'APP_STORE', 'SANDBOX', 'NORMAL',
       now() + interval '${days} days', ${renew}, false, null)`);
}
const modal = page => page.locator('#modalContent');
async function openSub(page) {
  await page.locator('#menuBtn').click();
  await page.getByRole('button', { name: /냉장고 구독/ }).click();
  await expect(modal(page)).toContainText('냉장고 구독');
}

test('웹에서는 구독 안내와 약관·개인정보 링크가 보이고, 결제 버튼은 없어요', async ({ page }) => {
  await signUp(page);
  await openSub(page);
  await expect(modal(page)).toContainText('냉장고 하나에 월 5,900원');
  await expect(modal(page)).toContainText('가족 모두 함께');
  await expect(modal(page)).toContainText('구독은 냉큼 앱(아이폰)에서 할 수 있어요');
  await expect(modal(page)).toContainText('저절로 결제돼요');
  await expect(modal(page).getByRole('button', { name: '이용약관' })).toBeVisible();
  await expect(modal(page).getByRole('button', { name: '개인정보 처리방침' })).toBeVisible();
  await expect(modal(page).getByRole('button', { name: /구독하기/ })).toHaveCount(0);
});

test('구독은 그 냉장고에만: 구독한 냉장고는 무료 횟수 대신 넉넉하게, 다른 냉장고는 그대로예요', async ({ page }) => {
  await signUp(page);
  const hidA = await page.evaluate(() => currentHouseholdId);
  const before = await page.evaluate(async hid => (await sb.rpc('get_subscription', { p_household_id: hid })).data, hidA);
  expect(before.active).toBe(false);

  setSub(hidA);
  const after = await page.evaluate(async hid => {
    const s = (await sb.rpc('get_subscription', { p_household_id: hid })).data;
    const c = (await sb.rpc('get_ai_credits', { p_household_id: hid })).data;
    return { active: s.active, renew: s.will_renew, unlimited: c._unlimited };
  }, hidA);
  expect(after).toEqual({ active: true, renew: true, unlimited: true });

  await page.reload();
  await openSub(page);
  await expect(modal(page)).toContainText('이 냉장고는 구독 중이에요');
  await expect(modal(page)).toContainText('다음 결제일은');
  await page.locator('#modalContent .modal-x').click();

  // 새 냉장고를 만들면 그 냉장고는 구독이 아니에요
  await page.locator('#menuBtn').click();
  await page.locator('.dr-fridge').click();
  await modal(page).getByRole('button', { name: /새 냉장고 만들기/ }).click();
  await page.locator('#newFridgeName').fill('회사 냉장고');
  await page.locator('#newFridgeBtn').click();
  await expect(page.locator('header')).toContainText('회사 냉장고', { timeout: 15_000 });
  await expect.poll(() => page.evaluate(() => currentHouseholdId), { timeout: 15_000 }).not.toBe(hidA);
  const hidB = await page.evaluate(() => currentHouseholdId);
  const b = await page.evaluate(async hid => {
    const s = (await sb.rpc('get_subscription', { p_household_id: hid })).data;
    const c = (await sb.rpc('get_ai_credits', { p_household_id: hid })).data;
    return { active: s.active, unlimited: c._unlimited };
  }, hidB);
  expect(b).toEqual({ active: false, unlimited: false });
  await openSub(page);
  await expect(modal(page)).not.toContainText('구독 중이에요');

  // 구독이 끝나면(결제 실패 포함) 바로 무료로 돌아가요
  setSub(hidA, { days: -1, renew: false });
  const ended = await page.evaluate(async hid => {
    const c = (await sb.rpc('get_ai_credits', { p_household_id: hid })).data;
    return c._unlimited;
  }, hidA);
  expect(ended).toBe(false);
});

test('가족이 아니면 남의 냉장고 구독 상태를 볼 수 없고, 구독을 직접 바꿀 수도 없어요', async ({ browser }) => {
  const a = await (await browser.newContext()).newPage();
  const b = await (await browser.newContext()).newPage();
  await signUp(a);
  const hidA = await a.evaluate(() => currentHouseholdId);
  await signUp(b);
  const r = await b.evaluate(async hid => {
    const get = await sb.rpc('get_subscription', { p_household_id: hid });
    const set = await sb.rpc('store_set_subscription', {
      p_household_id: hid, p_product_id: 'x', p_store: 'APP_STORE', p_environment: 'PRODUCTION', p_period_type: 'NORMAL',
      p_expires_at: '2099-01-01T00:00:00Z', p_will_renew: true, p_billing_issue: false, p_buyer_user_id: null });
    const mine = await sb.rpc('store_set_subscription', {
      p_household_id: currentHouseholdId, p_product_id: 'x', p_store: 'APP_STORE', p_environment: 'PRODUCTION', p_period_type: 'NORMAL',
      p_expires_at: '2099-01-01T00:00:00Z', p_will_renew: true, p_billing_issue: false, p_buyer_user_id: null });
    const table = await sb.from('household_subscriptions').select('*');
    return { getErr: !!get.error, setErr: !!set.error, mineErr: !!mine.error, rows: (table.data || []).length };
  }, hidA);
  expect(r).toEqual({ getErr: true, setErr: true, mineErr: true, rows: 0 });
});

test('포인트 쿠폰: 구독 전이면 1회용 코드를 받고, 그 코드로 결제되면 쿠폰을 쓴 것으로 정리돼요', async ({ page }) => {
  await signUp(page);
  const hid = await page.evaluate(() => currentHouseholdId);
  const code = `NKTEST${Date.now()}`;
  sql(`insert into public.store_offer_codes(code, created_at) values (${lit(code)}, now() - interval '10 years')`);
  sql(`select public.admin_adjust_points(${lit(hid)}::uuid, 5900, '구독 시험')`);

  const got = await page.evaluate(async hid => {
    const claim = await sb.rpc('claim_free_month', { p_household_id: hid, p_request_id: crypto.randomUUID() });
    const pts = (await sb.rpc('get_points', { p_household_id: hid })).data;
    const coupon = pts.coupon;
    const t1 = (await sb.rpc('take_offer_code', { p_household_id: hid, p_coupon_id: coupon.id })).data;
    const t2 = (await sb.rpc('take_offer_code', { p_household_id: hid, p_coupon_id: coupon.id })).data;
    const after = (await sb.rpc('get_points', { p_household_id: hid })).data;
    return { claimErr: !!claim.error, couponId: coupon.id, t1, t2, status: after.coupon && after.coupon.status };
  }, hid);
  expect(got.claimErr).toBe(false);
  expect(got.t1).toEqual({ ok: true, code });
  expect(got.t2).toEqual({ ok: true, code });   // 두 번 눌러도 같은 코드
  expect(got.status).toBe('sent');

  // 애플에서 그 코드로 첫 결제 → 결제 알림이 쿠폰을 "썼음"으로
  sql(`select public.store_settle_coupons(${lit(hid)}::uuid, 'INITIAL_PURCHASE', 'PROMOTIONAL', ${lit(code)}, 'tx-${code}')`);
  expect(sql(`select status from public.free_month_coupons where id = ${lit(got.couponId)}::uuid`)).toBe('used');
});

test('포인트 쿠폰: 구독 중에 건 다음 달 0원이 안 되고 돈이 나가면 5,900P를 돌려줘요', async ({ page }) => {
  await signUp(page);
  const hid = await page.evaluate(() => currentHouseholdId);
  setSub(hid);
  sql(`select public.admin_adjust_points(${lit(hid)}::uuid, 5900, '구독 시험')`);
  const r = await page.evaluate(async hid => {
    await sb.rpc('claim_free_month', { p_household_id: hid, p_request_id: crypto.randomUUID() });
    const c = (await sb.rpc('get_points', { p_household_id: hid })).data.coupon;
    const m = (await sb.rpc('mark_coupon_promo_sent', { p_household_id: hid, p_coupon_id: c.id, p_store: 'APP_STORE' })).data;
    const p = (await sb.rpc('get_points', { p_household_id: hid })).data;
    return { couponId: c.id, ok: m.ok, balance: p.balance, status: p.coupon && p.coupon.status };
  }, hid);
  expect(r).toMatchObject({ ok: true, balance: 0, status: 'sent' });

  sql(`select public.store_settle_coupons(${lit(hid)}::uuid, 'RENEWAL', 'NORMAL', null, 'tx-normal-${Date.now()}')`);
  expect(sql(`select status from public.free_month_coupons where id = ${lit(r.couponId)}::uuid`)).toBe('returned');
  const bal = await page.evaluate(async hid => (await sb.rpc('get_points', { p_household_id: hid })).data.balance, hid);
  expect(bal).toBe(5900);
});

test('아이폰 앱: [구독하기]로 결제하면 그 냉장고 번호로 결제하고, 서버가 알면 구독 중으로 바뀌어요', async ({ page }) => {
  // 아이폰 앱(Capacitor)과 RevenueCat을 흉내 내요
  await page.addInitScript(() => {
    const calls = [];
    window.__rcCalls = calls;
    let cfg;
    Object.defineProperty(window, 'APP_CONFIG', {
      configurable: true,
      get() { return cfg; },
      set(v) { cfg = Object.assign({}, v, { REVENUECAT_IOS_KEY: 'appl_test' }); },
    });
    const ok = v => Promise.resolve(v);
    const pkg = { identifier: '$rc_monthly', product: { identifier: 'naengkeum_monthly', priceString: '₩5,900', discounts: [] } };
    window.Capacitor = {
      isNativePlatform: () => true,
      getPlatform: () => 'ios',
      Plugins: {
        Purchases: {
          configure: o => { calls.push(['configure', o.appUserID]); return ok(); },
          logIn: o => { calls.push(['logIn', o.appUserID]); return ok({}); },
          setAttributes: o => { calls.push(['setAttributes', o.attributes]); return ok(); },
          getOfferings: () => ok({ current: { monthly: pkg, availablePackages: [pkg] } }),
          purchasePackage: o => { calls.push(['purchasePackage', o.aPackage.identifier]);
            return ok({ customerInfo: { entitlements: { active: { fridge: { isActive: true } } } } }); },
          restorePurchases: () => ok({ customerInfo: { entitlements: { active: {} } } }),
          getCustomerInfo: () => ok({ customerInfo: { entitlements: { active: {} } } }),
        },
      },
    };
  });
  await signUp(page);
  const hid = await page.evaluate(() => currentHouseholdId);
  const uid = await page.evaluate(() => currentUser.id);
  await openSub(page);
  const buy = modal(page).getByRole('button', { name: '월 ₩5,900로 구독하기' });
  await expect(buy).toBeVisible();
  await expect(modal(page).getByRole('button', { name: '구독 다시 불러오기' })).toBeVisible();
  await buy.click();
  // 결제 알림이 서버에 닿은 것처럼
  setSub(hid);
  await expect(modal(page)).toContainText('이 냉장고는 구독 중이에요', { timeout: 15_000 });
  const calls = await page.evaluate(() => window.__rcCalls);
  expect(calls).toContainEqual(['configure', hid]);
  expect(calls).toContainEqual(['setAttributes', { nk_user_id: uid }]);
  expect(calls).toContainEqual(['purchasePackage', '$rc_monthly']);
});

test('앱 소개 페이지와 이용약관 페이지가 열려요', async ({ page }) => {
  await page.goto('/about.html');
  await expect(page.locator('h1')).toHaveText('냉큼');
  await expect(page.locator('body')).toContainText('냉장고 구독 월 5,900원');
  await expect(page.locator('body')).toContainText('fridzip.help@gmail.com');
  await page.getByRole('link', { name: '이용약관' }).click();
  await expect(page.locator('h1')).toContainText('이용약관');
  await expect(page.locator('body')).toContainText('저절로 이어지고 결제돼요');
  await expect(page.getByRole('link', { name: /애플 표준 사용자 라이선스/ })).toBeVisible();
});
