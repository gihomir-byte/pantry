import { test, expect, signUp, waitSaved, tab } from './helpers.mjs';

const modal = page => page.locator('#modalContent');
const ledgerPage = page => page.locator('[id^=page-].active');

// 서울 날짜로 YYYY-MM-DD
function kstDate(offsetDays = 0) {
  const d = new Date(Date.now() + 9 * 3600e3 + offsetDays * 864e5);
  return d.toISOString().slice(0, 10);
}
function lastMonthDate() {
  const [y, m] = kstDate().split('-').map(Number);
  const py = m === 1 ? y - 1 : y, pm = m === 1 ? 12 : m - 1;
  return `${py}-${String(pm).padStart(2, '0')}-15`;
}

async function openLedger(page) {
  await tab(page, '장보기');
  await page.locator('.seg').getByRole('button', { name: '가계부' }).click();
  await expect(ledgerPage(page)).toContainText('쓴 돈');
}

async function writePurchase(page, { name, price, date }) {
  await page.getByRole('button', { name: '＋ 직접 적기' }).click();
  await modal(page).locator('input[name=name]').fill(name);
  await modal(page).locator('input[name=price]').fill(String(price));
  if (date) await modal(page).locator('input[name=date]').fill(date);
  await modal(page).getByRole('button', { name: '저장' }).click();
  await expect(page.locator('#modalBackdrop')).not.toHaveClass(/show/);
}

test('가계부에 직접 적으면 이번 달 쓴 돈에 더해지고, 지난달 기록은 지난달에만 보여요', async ({ page }) => {
  await signUp(page);
  await openLedger(page);
  await expect(ledgerPage(page)).toContainText('0원');

  await writePurchase(page, { name: '두부', price: 3500 });
  await expect(ledgerPage(page)).toContainText('3,500원');
  await expect(ledgerPage(page)).toContainText('두부');

  // 지난달 날짜로 적으면 지난달로 넘어가서 보여 줘요
  await writePurchase(page, { name: '지난달 우유', price: 4000, date: lastMonthDate() });
  await expect(ledgerPage(page)).toContainText('지난달 우유');
  await expect(ledgerPage(page)).toContainText('4,000원');
  await expect(ledgerPage(page)).not.toContainText('두부');

  // 이번 달로 돌아오면 이번 달 것만
  await ledgerPage(page).getByRole('button', { name: '다음 달' }).click();
  await expect(ledgerPage(page)).toContainText('3,500원');
  await expect(ledgerPage(page)).not.toContainText('지난달 우유');

  // 새로 고침해도 남아 있어요
  await waitSaved(page);
  await page.reload();
  await openLedger(page);
  await expect(ledgerPage(page)).toContainText('3,500원');
});

test('가계부 기록을 고치고 지울 수 있어요 (지우면 되돌리기)', async ({ page }) => {
  await signUp(page);
  await openLedger(page);
  await writePurchase(page, { name: '두부', price: 3500 });

  await page.locator('.lg-item').filter({ hasText: '두부' }).click();
  await expect(modal(page)).toContainText('산 기록 고치기');
  await modal(page).locator('input[name=price]').fill('5000');
  await modal(page).getByRole('button', { name: '저장' }).click();
  await expect(ledgerPage(page)).toContainText('5,000원');

  await page.locator('.lg-item').filter({ hasText: '두부' }).click();
  await modal(page).getByRole('button', { name: /지우기/ }).click();
  await expect(page.locator('.lg-item')).toHaveCount(0);
  await page.getByRole('button', { name: '되돌리기' }).first().click();
  await expect(page.locator('.lg-item').filter({ hasText: '두부' })).toHaveCount(1);
});

test('장보기에서 [샀어요]를 누르면 가계부에 산 기록이 생겨요', async ({ page }) => {
  await signUp(page);
  await tab(page, '장보기');
  await page.getByRole('button', { name: '＋ 직접 넣기' }).click();
  await modal(page).getByPlaceholder('예: 우유').fill('계란');
  await modal(page).getByRole('button', { name: '장보기에 넣기' }).click();
  await page.locator('.shopping-row').filter({ hasText: '계란' }).getByRole('button', { name: '샀어요' }).click();
  await openLedger(page);
  await expect(ledgerPage(page)).toContainText('계란');
});
