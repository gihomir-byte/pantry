// 구독 결제 알림 받기 (2026-12-17)
// RevenueCat이 애플(나중에 구글) 결제가 바뀔 때마다 이 주소로 알려 줘요.
// 앱에서는 부르지 않아요. 구독은 냉장고에 붙어서, RevenueCat의 사용자 번호(App User ID) = 냉장고 번호(household_id)예요.
//
// Supabase Secrets에 넣을 값
//   REVENUECAT_WEBHOOK_AUTH : RevenueCat 웹훅 설정의 "Authorization header value"와 같은 값 (아무 긴 글자)
//   REVENUECAT_SECRET_KEY   : RevenueCat > API keys 의 Secret API key (sk_로 시작). 알림 내용 대신 RevenueCat에 직접 다시 물어봐서 더 정확해요.
//   REVENUECAT_ENTITLEMENT  : (선택) 구독 권한 이름. 안 넣으면 "fridge"
// 이 함수는 "Verify JWT"를 꺼서 배포해요 (RevenueCat은 로그인 토큰이 없어요).
import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const ENTITLEMENT = Deno.env.get("REVENUECAT_ENTITLEMENT") || "fridge";

type Sub = {
  product_id: string | null; store: string | null; environment: string | null; period_type: string | null;
  expires_at: string | null; will_renew: boolean; billing_issue: boolean; buyer_user_id: string | null;
};

// RevenueCat에 이 냉장고의 지금 구독 상태를 물어봐요 (알림 순서가 뒤바뀌어도 늘 최신 상태로 맞춰져요)
async function fetchSub(hid: string, key: string): Promise<Sub> {
  const res = await fetch(`https://api.revenuecat.com/v1/subscribers/${encodeURIComponent(hid)}`, {
    headers: { Authorization: `Bearer ${key}`, "Content-Type": "application/json" },
  });
  if (!res.ok) throw new Error(`REVENUECAT_${res.status}`);
  const body = await res.json();
  const s = body?.subscriber || {};
  const ent = s.entitlements?.[ENTITLEMENT];
  const product = ent?.product_identifier || null;
  const info = product ? s.subscriptions?.[product] : null;
  const buyer = s.subscriber_attributes?.nk_user_id?.value || null;
  return {
    product_id: product,
    store: info?.store ? String(info.store).toUpperCase() : null,
    environment: info ? (info.is_sandbox ? "SANDBOX" : "PRODUCTION") : null,
    period_type: info?.period_type ? String(info.period_type).toUpperCase() : null,
    expires_at: ent?.expires_date || null,
    will_renew: !!info && !info.unsubscribe_detected_at && !info.refunded_at,
    billing_issue: !!info?.billing_issues_detected_at,
    buyer_user_id: buyer && UUID.test(buyer) ? buyer : null,
  };
}

// 비밀 키가 아직 없을 때: 알림 내용만으로 맞춰요
function subFromEvent(ev: any, hid: string): Sub {
  // 옮기기(TRANSFER) 알림에는 app_user_id 가 없고, 옮겨 간 쪽(transferred_to)이 새 주인이에요
  const to: string[] = (ev.transferred_to || []).map((x: string) => String(x).toLowerCase());
  const from: string[] = (ev.transferred_from || []).map((x: string) => String(x).toLowerCase());
  const mine = ev.type === "TRANSFER" ? to.includes(hid) : (String(ev.app_user_id || "").toLowerCase() === hid && !from.includes(hid));
  const ents: string[] = ev.entitlement_ids || [];
  const hasEnt = !ents.length || ents.includes(ENTITLEMENT);
  const buyer = ev.subscriber_attributes?.nk_user_id?.value || null;
  const exp = mine && hasEnt && ev.expiration_at_ms ? new Date(ev.expiration_at_ms).toISOString() : null;
  return {
    product_id: ev.product_id || null,
    store: ev.store || null,
    environment: ev.environment || null,
    period_type: ev.period_type || null,
    // 옮기기 알림에는 끝나는 날이 없어서, 비밀 키 없이는 받은 쪽을 30일로 잡아 두고 다음 알림에서 바로잡아요
    expires_at: ev.type === "EXPIRATION" ? new Date().toISOString()
      : ev.type === "TRANSFER" && mine ? new Date(Date.now() + 30 * 864e5).toISOString() : exp,
    will_renew: mine && !["CANCELLATION", "EXPIRATION", "BILLING_ISSUE"].includes(ev.type),
    billing_issue: ev.type === "BILLING_ISSUE",
    buyer_user_id: buyer && UUID.test(buyer) ? buyer : null,
  };
}

Deno.serve(async (req) => {
  const secret = Deno.env.get("REVENUECAT_WEBHOOK_AUTH");
  const got = (req.headers.get("authorization") || "").replace(/^Bearer\s+/i, "");
  if (!secret || got !== secret.replace(/^Bearer\s+/i, "")) return new Response("unauthorized", { status: 401 });

  const body = await req.json().catch(() => null);
  const ev = body?.event;
  if (!ev || !ev.type) return Response.json({ ok: false, reason: "BAD_BODY" }, { status: 400 });
  if (ev.type === "TEST") return Response.json({ ok: true, test: true });

  // 이 알림과 관련된 냉장고들 (옮기기 TRANSFER면 옮겨 간 쪽·옮겨 온 쪽 모두)
  const ids = new Set<string>();
  for (const v of [ev.app_user_id, ev.original_app_user_id, ...(ev.aliases || []),
                   ...(ev.transferred_from || []), ...(ev.transferred_to || [])]) {
    if (typeof v === "string" && UUID.test(v)) ids.add(v.toLowerCase());
  }
  if (!ids.size) return Response.json({ ok: true, skipped: "NO_FRIDGE_ID" });

  const sb = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
    auth: { persistSession: false },
  });
  const key = Deno.env.get("REVENUECAT_SECRET_KEY");

  try {
    for (const hid of ids) {
      const s = key ? await fetchSub(hid, key) : subFromEvent(ev, hid);
      const { error } = await sb.rpc("store_set_subscription", {
        p_household_id: hid, p_product_id: s.product_id, p_store: s.store, p_environment: s.environment,
        p_period_type: s.period_type, p_expires_at: s.expires_at, p_will_renew: s.will_renew,
        p_billing_issue: s.billing_issue, p_buyer_user_id: s.buyer_user_id,
      });
      if (error) throw error;
    }

    // 포인트 쿠폰 정리 (같은 알림이 또 와도 서버가 한 번만 해요. 실패하면 500 → RevenueCat이 다시 보내요)
    const main = typeof ev.app_user_id === "string" && UUID.test(ev.app_user_id) ? ev.app_user_id.toLowerCase() : null;
    if (main && ev.id) {
      const { error: e2 } = await sb.rpc("store_settle_coupons", {
        p_event_id: String(ev.id), p_household_id: main, p_type: ev.type, p_period_type: ev.period_type || null,
        p_offer_code: ev.offer_code || null, p_transaction_id: ev.transaction_id || null,
        p_purchased_at: ev.purchased_at_ms ? new Date(ev.purchased_at_ms).toISOString() : null,
      });
      if (e2) throw e2;
    }
    return Response.json({ ok: true, fridges: ids.size });
  } catch (e) {
    console.error("구독 알림 처리 실패", ev.type, ev.id, e);
    // 500을 돌려주면 RevenueCat이 조금 뒤에 다시 보내요
    return Response.json({ ok: false, reason: String((e as Error)?.message || e) }, { status: 500 });
  }
});
