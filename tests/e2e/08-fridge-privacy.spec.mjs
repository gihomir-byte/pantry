// 냉장고마다 데이터가 완전히 따로여야 해요(프로젝트 규칙).
// 화면을 거치지 않고 서버에 직접 물어봐도 남의 냉장고는 보이거나 바뀌면 안 돼요.
import { test, expect, signUp, addIngredient, waitSaved } from './helpers.mjs';

test('가족이 아닌 사람은 남의 냉장고를 서버에서 직접 읽거나 고칠 수 없어요', async ({ browser }) => {
  const ctxA = await browser.newContext();
  const ctxB = await browser.newContext();
  const a = await ctxA.newPage();
  const b = await ctxB.newPage();

  await signUp(a);
  await addIngredient(a, '비밀 두부');
  await waitSaved(a);
  const hidA = await a.evaluate(() => currentHouseholdId);
  expect(hidA).toBeTruthy();

  await signUp(b);
  const result = await b.evaluate(async hid => {
    const out = {};
    const h = await sb.from('households').select('id, name, state').eq('id', hid);
    out.households = h.data ? h.data.length : 0;
    const m = await sb.from('household_members').select('user_id').eq('household_id', hid);
    out.members = m.data ? m.data.length : 0;
    const save = await sb.rpc('save_household_patch', {
      p_household_id: hid, p_base_version: 0, p_name: '뺏은 냉장고',
      p_patch: { inventory: [] },
    });
    out.saveError = !!save.error;
    const pts = await sb.rpc('get_points', { p_household_id: hid });
    out.pointsError = !!pts.error;
    const mission = await sb.rpc('record_mission_step', { p_household_id: hid, p_step: 'new', p_day: null });
    out.missionError = !!mission.error;
    const fix = await sb.rpc('report_receipt_fix', { p_household_id: hid, p_fixes: [] });
    out.fixError = !!fix.error;
    return out;
  }, hidA);

  expect(result).toEqual({ households: 0, members: 0, saveError: true, pointsError: true, missionError: true, fixError: true });

  // A의 냉장고는 그대로예요
  await a.reload();
  await expect(a.locator('header')).toContainText('우리 집 냉장고');
  await ctxA.close();
  await ctxB.close();
});

test('로그인하지 않으면 서버에서 아무 냉장고도 읽을 수 없어요', async ({ page }) => {
  await page.goto('/');
  const n = await page.evaluate(async () => {
    const h = await sb.from('households').select('id');
    const s = await sb.from('household_app_state').select('household_id');
    return (h.data || []).length + (s.data || []).length;
  });
  expect(n).toBe(0);
});
