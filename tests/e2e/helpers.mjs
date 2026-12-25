// 시험마다 같이 쓰는 도우미예요.
import { test as base, expect } from '@playwright/test';

export const PASSWORD = 'test1234abc';

let seq = 0;
export function newEmail(tag = 'u') {
  return `${tag}-${Date.now()}-${process.pid}-${seq++}@test.dev`;
}

// 화면에서 자바스크립트 오류가 나면 그 시험은 실패로 쳐요.
// (사용자는 오류를 못 보지만 버튼이 조용히 안 먹는 원인이 돼요)
const allowed = new WeakMap();
// 일부러 실패를 만든 시험에서, 그때 나오는 콘솔 오류는 괜찮다고 알려 줘요.
export function allowConsoleError(page, pattern) {
  allowed.set(page, [...(allowed.get(page) || []), pattern]);
}

export const test = base.extend({
  page: async ({ page }, use, testInfo) => {
    const errors = [];
    page.on('pageerror', e => errors.push(`화면 오류: ${e.message}`));
    page.on('console', m => {
      if (m.type() !== 'error') return;
      const t = m.text();
      // 시험 서버에 없는 것(글꼴·그림 404, 웹 알림 키 없음)은 넘어가요
      if (/Failed to load resource|404|VAPID|push/i.test(t)) return;
      if ((allowed.get(page) || []).some(re => re.test(t))) return;
      errors.push(`콘솔 오류: ${t}`);
    });
    await use(page);
    if (testInfo.status === testInfo.expectedStatus) {
      expect(errors, '화면에서 오류가 났어요').toEqual([]);
    }
  },
});
export { expect };

// 이메일로 새로 가입해요. 냉장고가 자동으로 생기고 홈이 보일 때까지 기다려요.
export async function signUp(page, { email = newEmail(), keepCoach = false } = {}) {
  await page.goto('/');
  await page.locator('#obEmailStart').click();
  await fillLogin(page, email);
  await page.locator('#obAgree').check();
  await page.locator('#obEmailSubmit').click();
  await expect(page.locator('#onboard')).not.toHaveClass(/show/, { timeout: 20_000 });
  if (!keepCoach) {
    await closeCoach(page);
    await skipGuides(page);
  }
  return email;
}

// 이메일 화면은 열리고 조금 뒤(50ms) 이메일 칸으로 커서를 옮겨요.
// 그 전에 비밀번호를 쓰면 글자가 이메일 칸으로 갈 수 있어서, 커서가 옮겨진 뒤에 써요.
async function fillLogin(page, email) {
  await expect(page.locator('#authEmail')).toBeFocused();
  await page.locator('#authEmail').fill(email);
  await page.locator('#authPassword').fill(PASSWORD);
  await expect(page.locator('#authEmail')).toHaveValue(email);
  await expect(page.locator('#authPassword')).toHaveValue(PASSWORD);
}

export async function signIn(page, email) {
  await page.goto('/');
  await page.locator('#obEmailStart').click();
  await page.locator('#obEmailSwitch').click();
  await fillLogin(page, email);
  await page.locator('#obEmailSubmit').click();
  await expect(page.locator('#onboard')).not.toHaveClass(/show/, { timeout: 20_000 });
}

// 탭마다 처음 한 번 나오는 안내를 이 시험에서는 건너뛰어요.
// (안내 자체는 01-start 시험에서 따로 봐요)
// 본 기록은 계정에 저장돼서 다시 들어와도 안 나와요.
export async function skipGuides(page) {
  await page.evaluate(async () => {
    const names = ['tut', 'now_tip', 'first_item', ...Object.values(PAGE_COACH).map(c => pageTipKey(c[0]))];
    names.forEach(n => markGuideSeen(n));
    const { error } = await sb.auth.updateUser({ data: { nk_seen: currentUser.user_metadata.nk_seen } });
    if (error) throw error;
  });
}

// 처음 쓰는 사람에게 나오는 화면 안내(어둡게 덮는 창)를 닫아요.
export async function closeCoach(page) {
  const close = page.locator('.coach.on').getByRole('button', { name: /닫기/ });
  try {
    await close.waitFor({ state: 'visible', timeout: 4000 });
    await close.click();
  } catch { /* 안내가 없으면 그냥 지나가요 */ }
  await expect(page.locator('.coach.on')).toHaveCount(0);
}

export async function tab(page, name) {
  await page.locator('nav').getByRole('button', { name, exact: true }).click();
}

// 직접 넣기 창으로 재료 하나를 넣어요.
export async function addIngredient(page, name, qty = 1) {
  await tab(page, '냉장고');
  await page.getByRole('button', { name: /직접 넣기/ }).first().click();
  await page.locator('#ingName').fill(name);
  if (qty !== 1) await page.locator('#ingQty').fill(String(qty));
  await page.getByRole('button', { name: '냉장고에 넣기' }).click();
  await expect(page.locator('#ingName')).toBeHidden();
  await closeFirstTimePopup(page);
}

// 처음 한 번만 나오는 알림 창(예: "재료를 넣었어요!")이 있으면 닫아요.
export async function closeFirstTimePopup(page) {
  const ok = page.locator('.modal').getByRole('button', { name: /좋아요|알겠어요/ });
  try {
    await ok.first().waitFor({ state: 'visible', timeout: 1500 });
    await ok.first().click();
  } catch { /* 없으면 그냥 지나가요 */ }
}

// 냉장고 탭 목록에서 재료 줄 하나
export function foodRow(page, name) {
  return page.locator('.food-row:visible').filter({ has: page.locator('b', { hasText: name }) });
}

// 저장이 서버까지 끝날 때까지 기다려요(화면 위 저장 표시가 사라질 때까지).
export async function waitSaved(page) {
  await page.evaluate(async () => { await window.flushCloudSave(); });
}

// 한국 날짜(YYYY-MM-DD). 시험에 날짜를 박아 두면 며칠 뒤 저절로 실패해서, 오늘 기준으로 만들어요.
export function kstDate(offsetDays = 0) {
  const d = new Date(Date.now() + 9 * 3600e3 + offsetDays * 864e5);
  return d.toISOString().slice(0, 10);
}
