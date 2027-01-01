// AI 충전금: 80%쯤 쓰면 운영자에게 메일을 한 번 보내고, AI가 멈추면 쉬운 안내와 [직접 넣기]를 보여 줘요 (사용자 결정 2026-12-31)
import { execFileSync } from 'node:child_process';
import { test, expect, signUp, tab, allowConsoleError } from './helpers.mjs';

const DB_URL = process.env.TEST_DB_URL || 'postgresql://postgres:postgres@127.0.0.1:54322/postgres';
// 진짜 표를 건드리지 않게 한 묶음으로 해 보고 되돌려요. 메일은 보내는 대신 mails에 적어요.
const inTx = q => execFileSync('psql', [DB_URL, '-X', '-q', '-t', '-A', '-v', 'ON_ERROR_STOP=1'], { encoding: 'utf8', input: `begin; create temp table mails(title text, body text);
    create or replace function public.nk_mail_operator(p_subject text, p_text text) returns bigint language sql security definer as $$ insert into pg_temp.mails values (p_subject, p_text) returning 1::bigint $$;
    ${q}; rollback;` })
  .split('\n').map(x => x.trim()).filter(Boolean);
const modal = page => page.locator('#modalContent');
const stopped = r => r.fulfill({ status: 503, json: { error: 'x', code: 'ai_stopped' } });

async function sendPhoto(page) {
  await page.evaluate(() => {
    hasAiConsent = () => true;
    compressReceiptImage = () => Promise.resolve('data:image/jpeg;base64,x');
    handleReceiptFiles([new File(['x'], 'a.jpg', { type: 'image/jpeg' })]);
  });
}

test('충전금의 80%를 쓰면 한 번만 알리고, 다시 충전하면 처음부터 세요', async () => {
  // 3.5 Flash-Lite 받기 100만 토큰 = 2.5달러
  const add = out => `select public.ai_spend_add('receipt', 'gemini-3.5-flash-lite', 0, ${out})`;
  const out = inTx(`select public.ai_balance_set(5) is not null; ${add(1500000)}; ${add(100000)}; ${add(100000)};
    select round(spent_usd, 2) from public.ai_budget;
    select count(*) || ' ' || min(split_part(body, E'\\n', 1)) from mails;
    select public.ai_balance_set(7500, '원') is not null; select spent_usd || ' ' || round(amount_usd, 2) from public.ai_budget; ${add(1600000)}`);
  expect(out).toEqual(['t', 'f', 't', 'f', '4.25', '1 약 1.0달러 남았어요. 구글 결제 화면에서 충전해 주세요.', 't', '0 5.00', 't']);
});

test('한 달 한도로 바꾸면 달이 바뀔 때 0부터 세고, 멈춤은 6시간에 한 번만(충전하면 다시) 알려요', async () => {
  const out = inTx(`select public.ai_month_limit_set(3000, '원') is not null;
    update public.ai_budget set month = '2000-01', spent_usd = 1.9, warned_at = now();
    select public.ai_spend_add('recipe', 'gemini-3.5-flash-lite', 1000000, 0);
    select round(spent_usd, 2) || ' ' || (warned_at is null) from public.ai_budget;
    select public.ai_spend_stopped(); select public.ai_spend_stopped(); select count(*) || ' ' || min(title) from mails; select stopped_at is not null from public.ai_budget;
    select public.ai_spend_add('recipe', 'gemini-3.5-flash-lite', 0, 0); select stopped_at is null from public.ai_budget;
    select public.ai_balance_set(1) is not null; select public.ai_spend_stopped()`);
  expect(out).toEqual(['t', 'f', '0.30 true', 't', 'f', '1 지금 AI가 멈췄어요', 't', 'f', 't', 't', 't']);
});

// 서버 API는 where 없는 update를 막아요. psql에서는 안 막혀서, AI 함수처럼 서버 열쇠로 직접 불러 봐요.
test('AI 함수가 서버 API로 쓴 돈을 적을 수 있어요', async ({ request }) => {
  const env = execFileSync('npx', ['supabase', 'status', '--workdir', 'tests', '-o', 'env'], { encoding: 'utf8' });
  const key = env.match(/^SERVICE_ROLE_KEY="?([^"\n]+)/m)[1];
  const call = (fn, data) => request.post(`http://127.0.0.1:54321/rest/v1/rpc/${fn}`, { headers: { apikey: key, Authorization: `Bearer ${key}` }, data });
  const add = await call('ai_spend_add', { p_kind: 'receipt', p_model: 'gemini-3.5-flash-lite', p_in: 0, p_out: 0 });
  expect([add.status(), await add.json()]).toEqual([200, false]);
  expect((await call('ai_spend_stopped', {})).status()).toBe(200);
});

test('앱에서는 쓴 돈을 적거나 볼 수 없어요', async ({ page }) => {
  await signUp(page);
  const r = await page.evaluate(async () => Promise.all([
    sb.rpc('ai_spend_add', { p_kind: 'receipt', p_model: 'x', p_in: 1, p_out: 1 }), sb.rpc('ai_spend_stopped'),
    sb.rpc('ai_balance_set', { p_amount: 1, p_unit: '원' }), sb.from('ai_budget').select('*'), sb.from('ai_spend_days').select('*'),
  ]).then(list => list.map(x => !!x.error)));
  expect(r).toEqual([true, true, true, true, true]);
});

test('AI가 멈추면 사진은 한 번만 보내고 [직접 넣기]로 이어져요', async ({ page }) => {
  let sent = 0;
  await page.route('**/functions/v1/receipt-ocr', r => { sent++; return stopped(r); });
  allowConsoleError(page, /영수증 AI 인식 오류/);
  await signUp(page);
  await sendPhoto(page);
  await expect(modal(page)).toContainText('지금은 사진을 읽을 수 없어요');
  await expect(modal(page)).toContainText('얼음은 빠지지 않았어요');
  await expect(modal(page).getByRole('button', { name: '다시 찍기' })).toHaveCount(0);
  expect(sent).toBe(1);
  await modal(page).getByRole('button', { name: '직접 넣기' }).click();
  await expect(page.locator('#ingName')).toBeVisible();
  await expect(page.locator('#page-storage')).toHaveClass(/active/);
});

test('AI가 붐비면 다시 찍기와 직접 넣기를 같이 보여 줘요', async ({ page }) => {
  await page.route('**/functions/v1/receipt-ocr', r => r.fulfill({ status: 429, json: { error: 'x', code: 'ai_busy' } }));
  allowConsoleError(page, /영수증 AI 인식 오류/);
  await signUp(page);
  await sendPhoto(page);
  await expect(modal(page)).toContainText('잠시 뒤에 다시 하거나 직접 넣어 주세요', { timeout: 10_000 });
  await expect(modal(page).getByRole('button', { name: '직접 넣기' })).toBeVisible();
  await expect(modal(page).getByRole('button', { name: '다시 찍기' })).toBeVisible();
});

test('AI가 멈추면 레시피는 직접 쓰기로 이어져요', async ({ page }) => {
  await page.route('**/functions/v1/recipe-from-link', stopped);
  await signUp(page);
  await tab(page, '레시피');
  await page.evaluate(() => { hasAiConsent = () => true; importRecipe({ url: 'https://example.com/r' }); });
  await expect(modal(page)).toContainText('지금은 레시피를 읽을 수 없어요');
  await expect(modal(page)).not.toContainText('확인용');
  await expect(modal(page).getByRole('button', { name: '다시 해 보기' })).toHaveCount(0);
  await modal(page).getByRole('button', { name: '직접 쓰기' }).click();
  await expect(modal(page).locator('.rb-err-ico')).toHaveCount(0);
});
