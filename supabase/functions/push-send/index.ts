// 웹 알림 보내기 (2026-12-03)
// 매일 pg_cron이 부릅니다: {"kind":"daily"} 한국 밤 9시, {"kind":"expiry"} 한국 저녁 6시.
// {"kind":"operator"}는 운영자에게만 보내요 (AI 충전금 80%·AI 멈춤, SQL: 20270101_ai_budget.sql).
// AI 함수가 부르고, 그때 못 보낸 알림은 매일 예약 때 다시 보내요.
// 앱에서는 부르지 않아요. 헤더 x-cron-secret이 비밀값 PUSH_CRON_SECRET과 같을 때만 움직여요.
//
// Supabase Secrets에 넣을 값
//   VAPID_PUBLIC_KEY  : config.js의 VAPID_PUBLIC_KEY와 같은 값
//   VAPID_PRIVATE_KEY : 짝이 되는 비밀 키 (저장소에 넣지 않아요)
//   PUSH_CRON_SECRET  : 예약 SQL에 넣은 값과 같은 값
// 이 함수는 "Verify JWT"를 꺼서 배포해요 (예약 작업은 로그인 토큰이 없어요).
import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import webpush from "npm:web-push@3.6.7";
import { createClient } from "npm:@supabase/supabase-js@2";

type Target = { endpoint: string; p256dh: string; auth: string; names: string[] | null; empty: boolean };

const CONTACT = "mailto:fridzip.help@gmail.com";
const DAILY = { title: "오늘의 냉장고 질문 3개", body: "3개 다 답하면 얼음을 받아요" };
// 냉장고가 비어 있으면 (앱의 NOTI_TEXT.shop과 같은 문구)
const SHOP = { title: "오늘 장 보셨나요?", body: "영수증 사진 한 장이면 냉장고가 채워져요" };

function message(kind: string, t: Target) {
  if (kind === "daily") return { ...(t.empty ? SHOP : DAILY), tag: "nk-daily", url: "/" };
  const names = t.names || [];
  const list = names.slice(0, 3).join(", ") + (names.length > 3 ? ` 외 ${names.length - 3}개` : "");
  return {
    title: `곧 먹어야 할 재료가 ${names.length}개 있어요`,
    body: `${list}. 오늘 저녁에 냉큼 써 볼까요?`,
    tag: "nk-expiry",
    url: "/",
  };
}

// 아직 안 보낸 운영자 알림(이틀 안)을 운영자의 휴대폰으로 보내요. 한 대라도 받으면 보낸 것으로 적어요.
// deno-lint-ignore no-explicit-any
async function sendOperatorAlerts(sb: any) {
  const { data: alerts, error } = await sb.from("operator_alerts").select("id,kind,title,body")
    .is("pushed_at", null).gt("created_at", new Date(Date.now() - 48 * 3600e3).toISOString()).order("id");
  if (error) return { reason: error.message };
  if (!alerts.length) return { alerts: 0 };
  const { data: targets, error: e2 } = await sb.rpc("operator_push_targets");
  if (e2) return { reason: e2.message };
  let sent = 0;
  for (const a of alerts) {
    const ok = await Promise.all((targets as Target[]).map((t) =>
      webpush.sendNotification(
        { endpoint: t.endpoint, keys: { p256dh: t.p256dh, auth: t.auth } },
        JSON.stringify({ title: a.title, body: a.body, tag: `nk-op-${a.kind}`, url: "/" }),
        { TTL: 24 * 3600, urgency: "high" },
      ).then(() => true, (e: { statusCode?: number }) => { console.warn("운영자 push 실패", e.statusCode); return false; })
    ));
    if (!ok.some(Boolean)) continue;
    sent++;
    await sb.from("operator_alerts").update({ pushed_at: new Date().toISOString() }).eq("id", a.id);
  }
  return { alerts: alerts.length, targets: targets.length, sent };
}

Deno.serve(async (req) => {
  const secret = Deno.env.get("PUSH_CRON_SECRET");
  if (!secret || req.headers.get("x-cron-secret") !== secret) {
    return new Response("unauthorized", { status: 401 });
  }
  const pub = Deno.env.get("VAPID_PUBLIC_KEY"), priv = Deno.env.get("VAPID_PRIVATE_KEY");
  if (!pub || !priv) return Response.json({ ok: false, reason: "VAPID_KEYS_MISSING" }, { status: 500 });
  webpush.setVapidDetails(CONTACT, pub, priv);

  const { kind } = await req.json().catch(() => ({ kind: "" }));
  if (!["daily", "expiry", "operator"].includes(kind)) return Response.json({ ok: false, reason: "UNKNOWN_KIND" }, { status: 400 });

  const sb = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
    auth: { persistSession: false },
  });
  const operator = await sendOperatorAlerts(sb).catch((e) => ({ reason: String(e?.message || e) }));
  if (kind === "operator") return Response.json({ ok: true, kind, operator });

  const { data, error } = await sb.rpc("push_targets", { p_kind: kind });
  if (error) return Response.json({ ok: false, reason: error.message }, { status: 500 });
  const targets = (data || []) as Target[];

  let sent = 0, failed = 0;
  const gone: string[] = [];
  // 실패 이유를 숫자별로 세어 둬요 (예약 실행 결과에서 바로 보이게: 403 = 키가 안 맞음)
  const codes: Record<string, number> = {};
  // 한꺼번에 10개씩 보내요
  for (let i = 0; i < targets.length; i += 10) {
    await Promise.all(targets.slice(i, i + 10).map(async (t) => {
      try {
        await webpush.sendNotification(
          { endpoint: t.endpoint, keys: { p256dh: t.p256dh, auth: t.auth } },
          JSON.stringify(message(kind, t)),
          { TTL: 4 * 3600, urgency: "normal" },
        );
        sent++;
      } catch (e) {
        failed++;
        const code = (e as { statusCode?: number }).statusCode;
        codes[String(code ?? "error")] = (codes[String(code ?? "error")] || 0) + 1;
        // 알림을 끄거나 브라우저 데이터를 지우면 404/410이 와요 → 주소를 지워요
        if (code === 404 || code === 410) gone.push(t.endpoint);
        else console.warn("push 실패", code, (e as Error).message);
      }
    }));
  }
  if (gone.length) await sb.from("push_subscriptions").delete().in("endpoint", gone);

  return Response.json({ ok: true, kind, targets: targets.length, sent, failed, removed: gone.length, codes, operator });
});
