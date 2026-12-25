import { test, expect, signUp } from './helpers.mjs';

// AI 서버(영수증 읽기)는 진짜로 부르지 않아요. release()를 부를 때까지 답을 붙잡아 둬요.
async function holdReceipt(page) {
  let release;
  const gate = new Promise(r => { release = r; });
  await page.route('**/functions/v1/receipt-ocr', async r => { await gate; await r.fulfill({ json: { items: [{ name: '두부', qty: 1, unit: '모' }] } }).catch(() => {}); });
  return release;
}
async function startPhoto(page) {
  await page.evaluate(() => {
    hasAiConsent = () => true;
    compressReceiptImage = () => Promise.resolve('data:image/jpeg;base64,x');
    handleReceiptFiles([new File(['x'], 'a.jpg', { type: 'image/jpeg' })]);
  });
}

// 사진 읽기·레시피 정리를 기다리는 창은 내려도(바깥 누르기·끌어내리기·[다른 일 하기]) 계속되고,
// 끝나면 아래 띠에서 결과로 돌아와요 (사용자 요청 2026-12-25).
test('사진 읽는 창을 내려도 읽기는 계속되고, 끝나면 결과 화면이 떠요', async ({ page }) => {
  const release = await holdReceipt(page);
  await signUp(page);
  await startPhoto(page);
  const modal = page.locator('#modalContent');
  await expect(modal).toContainText('사진 속 재료를 찾고 있어요');
  // 바깥을 누르면 닫히지 않고 아래 띠로 내려가요
  await page.mouse.click(200, 40);
  await expect(page.locator('#modalBackdrop')).not.toHaveClass(/show/);
  await expect(page.locator('#importBar')).toContainText('사진을 읽고 있어요');
  // 띠를 누르면 다시 창으로
  await page.getByRole('button', { name: '사진 읽는 창 다시 보기' }).click();
  await expect(modal).toContainText('사진 속 재료를 찾고 있어요');
  await modal.getByRole('button', { name: '다른 일 하기' }).click();
  await expect(page.locator('#importBar')).toContainText('사진을 읽고 있어요');
  // 결과가 오면 (다른 창이 없으니) 바로 결과 화면
  release();
  await expect(modal).toContainText('인식 결과 확인');
  await expect(page.locator('#importBar')).toBeHidden();
});

test('사진 읽기를 그만하면 띠도 사라지고 결과가 와도 안 떠요', async ({ page }) => {
  const release = await holdReceipt(page);
  await signUp(page);
  await startPhoto(page);
  await page.locator('#modalContent').getByRole('button', { name: '다른 일 하기' }).click();
  await page.locator('#importBar').getByRole('button', { name: '그만하기' }).click();
  await expect(page.locator('#importBar')).toBeHidden();
  release();
  await page.waitForTimeout(600);
  await expect(page.locator('#modalBackdrop')).not.toHaveClass(/show/);
});

test('레시피 정리 창도 바깥을 누르면 아래 띠로 내려가요', async ({ page }) => {
  await signUp(page);
  const r = await page.evaluate(() => {
    importJob = { token: ++importToken, reqId: newReqId(), hid: currentHouseholdId, payload: {}, bg: false, state: 'working', startedAt: Date.now() };
    openWaitModal(importLoadingHtml());
    return modalWaiting();
  });
  expect(r).toBe('recipe');
  await page.mouse.click(200, 40);
  await expect(page.locator('#modalBackdrop')).not.toHaveClass(/show/);
  await expect(page.locator('#importBar')).toContainText('레시피를 정리하고 있어요');
});
