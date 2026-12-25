import { test, expect, signUp, tab, foodRow, allowConsoleError, kstDate } from './helpers.mjs';

const modal = page => page.locator('#modalContent');

// AI 서버(영수증 읽기)는 시험에서 진짜로 부르지 않고, 정해 둔 답을 돌려줘요.
const FAKE_RECEIPT = {
  items: [
    { name: '우유', original: '서울우유 1L', qty: 1, unit: 'L', category: '유제품', location: '냉장', expiry: '2030-01-02', price: 2500 },
    { name: '대파', original: '대파 1단', qty: 1, unit: '대', category: '채소', location: '냉장', expiry: '2030-01-05', price: 1500 },
  ],
  // 7일이 지난 영수증은 앱이 냉장고에도 넣을지 따로 물어봐서, 늘 오늘 산 것으로 해요.
  purchaseDate: kstDate(), total: 4000, store: '동네마트',
};

test('영수증 사진을 넣으면 확인 화면을 거쳐 냉장고와 가계부에 들어가요', async ({ page }) => {
  await page.route('**/functions/v1/receipt-ocr', r => r.fulfill({ json: FAKE_RECEIPT }));
  await signUp(page);
  await tab(page, '냉장고');
  await page.getByText('사진으로 넣기').first().click();
  await modal(page).getByRole('button', { name: '동의하고 쓰기' }).click();

  const chooser = page.waitForEvent('filechooser');
  await modal(page).getByRole('button', { name: '앨범에서 고르기' }).click();
  await (await chooser).setFiles('tests/e2e/fixtures/receipt.jpg');

  await expect(modal(page)).toContainText('인식 결과 확인');
  await expect(page.locator('#receipt_name_0')).toHaveValue('우유');
  await expect(page.locator('#receipt_name_1')).toHaveValue('대파');
  await modal(page).getByRole('button', { name: '저장하기' }).click();

  await expect(modal(page)).toContainText('가계부에 적었어요');
  await expect(modal(page)).toContainText('2개 재료를 넣었어요');
  await expect(modal(page)).toContainText('미션 1개를 완성했어요');
  await modal(page).getByRole('button', { name: '가계부 보기' }).click();
  await expect(page.locator('[id^=page-].active')).toContainText('4,000');

  await tab(page, '냉장고');
  await expect(foodRow(page, '우유')).toContainText('1월 2일');
  await expect(foodRow(page, '대파')).toHaveCount(1);
});

test('영수증을 읽지 못하면 알려 주고 아무것도 넣지 않아요', async ({ page }) => {
  await page.route('**/functions/v1/receipt-ocr', r => r.fulfill({ json: { items: [] } }));
  allowConsoleError(page, /영수증 AI 인식 오류/);
  await signUp(page);
  await tab(page, '냉장고');
  await page.getByText('사진으로 넣기').first().click();
  await modal(page).getByRole('button', { name: '동의하고 쓰기' }).click();
  const chooser = page.waitForEvent('filechooser');
  await modal(page).getByRole('button', { name: '앨범에서 고르기' }).click();
  await (await chooser).setFiles('tests/e2e/fixtures/receipt.jpg');
  await expect(page.getByText(/재료를 찾지 못했어요/)).toBeVisible();
  await expect(page.locator('.food-row:visible')).toHaveCount(0);
});
