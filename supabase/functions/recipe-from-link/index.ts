import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { withSupabase } from "jsr:@supabase/server@^1";

// 레시피 링크(유튜브·인스타그램·블로그)나 붙여 넣은 글에서
// 요리 이름, 재료, 만드는 순서를 뽑아 '내 레시피북'에 넣을 모양으로 돌려줍니다.
// receipt-ocr과 같은 GEMINI_API_KEY를 씁니다.

interface ReqPayload {
  url?: string;
  text?: string;
  household_id?: string;
  request_id?: string;
  async?: boolean;
}

const PRIMARY_MODEL = Deno.env.get("GEMINI_MODEL") || "gemini-3.8-flash";
const FALLBACK_MODEL = Deno.env.get("GEMINI_FALLBACK_MODEL") || "gemini-3.5-flash-lite";
const LAST_MODEL = Deno.env.get("GEMINI_LAST_MODEL") ?? "gemini-2.5-flash";
const TOTAL_BUDGET_MS = 110_000;
const PAGE_TIMEOUT_MS = 10_000;
const MAX_PAGE_BYTES = 2_500_000;
const MAX_TEXT_CHARS = 14_000;

const BROWSER_UA =
  "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1";

class HttpError extends Error {
  status: number;
  code: string;
  detail: string;
  constructor(message: string, status: number, code = "error", detail = "") {
    super(message);
    this.status = status;
    this.code = code;
    this.detail = detail;
  }
}

function thinkingLevelFor(model: string): string | null {
  if (model.includes("flash-lite")) return "minimal";
  if (model.startsWith("gemini-3.6")) return "medium";
  if (model.startsWith("gemini-2.")) return null;
  return "low";
}

// ===== 링크 확인 =====
// 공유 문구("이 영상 보세요 https://...")에서도 주소만 꺼내요.
function pickUrl(raw: string): string {
  const m = String(raw || "").match(/https?:\/\/[^\s<>"'）)]+/i);
  return m ? m[0].replace(/[.,!?]+$/, "") : "";
}

// 내부망 주소로 요청을 보내지 않도록 막아요.
function isBlockedHost(host: string): boolean {
  const h = host.toLowerCase().replace(/^\[|\]$/g, "");
  if (h === "localhost" || h.endsWith(".localhost") || h.endsWith(".internal") || h.endsWith(".local")) return true;
  if (/^\d+\.\d+\.\d+\.\d+$/.test(h)) {
    const [a, b] = h.split(".").map(Number);
    if (a === 10 || a === 127 || a === 0) return true;
    if (a === 169 && b === 254) return true;
    if (a === 172 && b >= 16 && b <= 31) return true;
    if (a === 192 && b === 168) return true;
    if (a === 100 && b >= 64 && b <= 127) return true;
  }
  if (h.includes(":")) return true; // IPv6 주소는 받지 않아요
  return false;
}

function checkUrl(raw: string): URL {
  let u: URL;
  try {
    u = new URL(raw);
  } catch {
    throw new HttpError("링크 모양이 올바르지 않아요.", 400, "bad_url");
  }
  if (!["http:", "https:"].includes(u.protocol) || isBlockedHost(u.hostname)) {
    throw new HttpError("이 링크는 열 수 없어요.", 400, "bad_url");
  }
  return u;
}

function youtubeId(u: URL): string {
  const host = u.hostname.replace(/^www\.|^m\./, "");
  if (host === "youtu.be") return u.pathname.slice(1, 12);
  if (host.endsWith("youtube.com")) {
    if (u.searchParams.get("v")) return u.searchParams.get("v")!.slice(0, 11);
    const m = u.pathname.match(/^\/(shorts|embed|live|v)\/([\w-]{11})/);
    if (m) return m[2];
  }
  return "";
}

function sourceTypeOf(u: URL): string {
  const h = u.hostname;
  if (youtubeId(u)) return "youtube";
  if (/instagram\.com$/.test(h)) return "instagram";
  if (/tiktok\.com$/.test(h)) return "tiktok";
  if (/blog\.naver\.com$/.test(h)) return "naver";
  if (/tistory\.com$/.test(h)) return "tistory";
  if (/10000recipe\.com$/.test(h)) return "10000recipe";
  return "web";
}

// 네이버 블로그는 글이 iframe 안에 있어서 모바일 주소로 바꿔 읽어요.
function readableUrl(u: URL): URL {
  if (/^(m\.)?blog\.naver\.com$/.test(u.hostname)) {
    const blogId = u.searchParams.get("blogId");
    const logNo = u.searchParams.get("logNo");
    if (blogId && logNo) return new URL(`https://m.blog.naver.com/${blogId}/${logNo}`);
    const m = u.pathname.match(/^\/([\w-]+)\/(\d+)/);
    if (m) return new URL(`https://m.blog.naver.com/${m[1]}/${m[2]}`);
  }
  return u;
}

async function fetchText(url: string, timeoutMs = PAGE_TIMEOUT_MS): Promise<{ html: string; finalUrl: string }> {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    let current = url;
    // 다른 주소로 넘어갈 때마다 내부망 주소인지 다시 확인해요.
    for (let hop = 0; hop < 5; hop++) {
      checkUrl(current);
      const res = await fetch(current, {
        redirect: "manual",
        signal: controller.signal,
        headers: { "User-Agent": BROWSER_UA, "Accept-Language": "ko-KR,ko;q=0.9", Accept: "text/html,application/xhtml+xml,*/*" },
      });
      if (res.status >= 300 && res.status < 400 && res.headers.get("location")) {
        current = new URL(res.headers.get("location")!, current).toString();
        await res.body?.cancel();
        continue;
      }
      if (!res.ok) throw new HttpError(`페이지를 열지 못했어요 (${res.status})`, 502, "fetch_failed");
      const reader = res.body?.getReader();
      if (!reader) return { html: "", finalUrl: current };
      const chunks: Uint8Array[] = [];
      let size = 0;
      while (true) {
        const { done, value } = await reader.read();
        if (done) break;
        size += value.length;
        chunks.push(value);
        if (size > MAX_PAGE_BYTES) { await reader.cancel(); break; }
      }
      const buf = new Uint8Array(size);
      let off = 0;
      for (const c of chunks) { buf.set(c.subarray(0, Math.min(c.length, size - off)), off); off += c.length; if (off >= size) break; }
      return { html: new TextDecoder("utf-8").decode(buf), finalUrl: current };
    }
    throw new HttpError("페이지를 열지 못했어요.", 502, "fetch_failed");
  } catch (e) {
    if (e instanceof HttpError) throw e;
    throw new HttpError("페이지를 열지 못했어요.", 502, "fetch_failed");
  } finally {
    clearTimeout(timer);
  }
}

function decodeEntities(s: string): string {
  return s
    .replace(/&#(\d+);/g, (_, n) => String.fromCodePoint(Number(n)))
    .replace(/&#x([0-9a-f]+);/gi, (_, n) => String.fromCodePoint(parseInt(n, 16)))
    .replace(/&quot;/g, '"').replace(/&#39;|&apos;/g, "'")
    .replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&nbsp;/g, " ").replace(/&amp;/g, "&");
}

function metaContent(html: string, key: string): string {
  const re1 = new RegExp(`<meta[^>]+(?:property|name)=["']${key}["'][^>]*content=["']([^"']*)["']`, "i");
  const re2 = new RegExp(`<meta[^>]+content=["']([^"']*)["'][^>]*(?:property|name)=["']${key}["']`, "i");
  const m = html.match(re1) || html.match(re2);
  return m ? decodeEntities(m[1]).trim() : "";
}

// 블로그에 schema.org Recipe 정보가 있으면 그대로 써요 (가장 정확해요).
function findJsonLdRecipe(html: string): any | null {
  const blocks = [...html.matchAll(/<script[^>]+type=["']application\/ld\+json["'][^>]*>([\s\S]*?)<\/script>/gi)];
  for (const b of blocks) {
    try {
      const data = JSON.parse(b[1].trim());
      const queue: any[] = Array.isArray(data) ? [...data] : [data];
      while (queue.length) {
        const x = queue.shift();
        if (!x || typeof x !== "object") continue;
        const t = x["@type"];
        if (t === "Recipe" || (Array.isArray(t) && t.includes("Recipe"))) return x;
        if (Array.isArray(x["@graph"])) queue.push(...x["@graph"]);
      }
    } catch { /* 다음 블록 */ }
  }
  return null;
}

function htmlToText(html: string): string {
  return decodeEntities(
    html
      .replace(/<(script|style|noscript|svg|header|footer|nav|form)[\s\S]*?<\/\1>/gi, " ")
      .replace(/<br\s*\/?>|<\/(p|div|li|h\d|tr|section|article)>/gi, "\n")
      .replace(/<[^>]+>/g, " "),
  )
    .replace(/[ \t\f\v]+/g, " ")
    .replace(/\n\s*\n+/g, "\n")
    .trim();
}

function ldImage(img: any): string {
  if (!img) return "";
  if (typeof img === "string") return img;
  if (Array.isArray(img)) return ldImage(img[0]);
  return typeof img.url === "string" ? img.url : "";
}

function ldSteps(ins: any): string[] {
  if (!ins) return [];
  if (typeof ins === "string") return ins.split(/\n+/).map((s) => s.trim()).filter(Boolean);
  if (Array.isArray(ins)) {
    return ins.flatMap((x) => {
      if (typeof x === "string") return [x];
      if (x?.itemListElement) return ldSteps(x.itemListElement);
      return [String(x?.text || x?.name || "")];
    }).map((s) => decodeEntities(s).trim()).filter(Boolean);
  }
  return [];
}

interface PageInfo {
  sourceType: string;
  sourceName: string;
  title: string;
  image: string;
  text: string;
  videoUrl: string; // 유튜브 영상 (설명에 레시피가 없을 때 AI가 영상을 직접 봐요)
}

async function readYoutube(id: string): Promise<PageInfo> {
  const watch = `https://www.youtube.com/watch?v=${id}`;
  const info: PageInfo = {
    sourceType: "youtube",
    sourceName: "유튜브",
    title: "",
    image: `https://i.ytimg.com/vi/${id}/hqdefault.jpg`,
    text: "",
    videoUrl: watch,
  };
  try {
    const { html } = await fetchText(`https://www.youtube.com/oembed?format=json&url=${encodeURIComponent(watch)}`);
    const o = JSON.parse(html);
    info.title = String(o.title || "");
    if (o.author_name) info.sourceName = String(o.author_name);
  } catch { /* 제목 없이도 계속 */ }
  try {
    const { html } = await fetchText(watch);
    const m = html.match(/"shortDescription":"((?:[^"\\]|\\.)*)"/);
    if (m) info.text = JSON.parse(`"${m[1]}"`);
    if (!info.title) info.title = metaContent(html, "og:title");
  } catch { /* 설명이 없으면 영상을 봐요 */ }
  return info;
}

async function readPage(u: URL): Promise<PageInfo> {
  const id = youtubeId(u);
  if (id) return await readYoutube(id);
  const { html } = await fetchText(readableUrl(u).toString());
  const type = sourceTypeOf(u);
  const siteName = metaContent(html, "og:site_name");
  const info: PageInfo = {
    sourceType: type,
    sourceName: type === "instagram" ? "인스타그램" : type === "naver" ? "네이버 블로그" : type === "tistory" ? "티스토리" : siteName || u.hostname.replace(/^www\./, ""),
    title: metaContent(html, "og:title") || (html.match(/<title[^>]*>([^<]*)<\/title>/i)?.[1] || "").trim(),
    image: metaContent(html, "og:image"),
    text: "",
    videoUrl: "",
  };
  const ld = findJsonLdRecipe(html);
  if (ld) {
    const ing = (Array.isArray(ld.recipeIngredient) ? ld.recipeIngredient : []).map((s: any) => decodeEntities(String(s)));
    info.text = [
      `요리 이름: ${ld.name || ""}`,
      ld.recipeYield ? `분량: ${[].concat(ld.recipeYield).join(" ")}` : "",
      ld.totalTime ? `시간: ${ld.totalTime}` : "",
      "재료:", ...ing,
      "만드는 법:", ...ldSteps(ld.recipeInstructions),
    ].filter(Boolean).join("\n");
    if (!info.image) info.image = ldImage(ld.image);
  } else {
    const desc = metaContent(html, "og:description") || metaContent(html, "description");
    const body = type === "instagram" ? "" : htmlToText(html);
    info.text = [desc, body].filter(Boolean).join("\n");
  }
  info.title = decodeEntities(info.title);
  return info;
}

// ===== AI =====
const PROMPT = `
당신은 요리 앱 '냉큼'의 레시피 정리 도우미입니다.
아래 자료(영상, 영상 설명, 블로그 글, 사용자가 붙여 넣은 글)에서 요리 하나의 레시피를 정리하세요.

[규칙]
- 자료에 나온 내용만 씁니다. 재료나 양을 지어내지 마세요. 양을 모르면 amount는 빈 문자열.
- name: 요리 이름을 짧고 흔한 말로 (예: "김치찌개", "참치마요 덮밥"). 채널 이름, 이모지, 광고 문구, "황금레시피" 같은 꾸밈말은 빼요. 12자 안쪽.
- ingredients: 주재료(채소·고기·해산물·두부·계란·면·밥·떡·김치 등). seasonings: 양념·소스·기름·가루·물·육수.
  재료 이름은 마트에서 부르는 일반 이름으로 (예: "돼지고기 앞다리살"→"돼지고기", "청양고추"는 그대로). 브랜드는 빼요.
  amount 예: "1/2개", "1/3모", "1대", "2큰술", "1작은술", "2컵", "한 줌", "200g", "약간".
- 양은 집에서 바로 알아보는 생활 계량으로 써요. 저울이 없어도 따라 할 수 있게요.
  · 양념·장·가루·기름·액젓 → 큰술·작은술 (밥숟가락, 숟가락, 스푼, T, Tbsp → 큰술 / 티스푼, 찻숟가락, t, tsp → 작은술)
    자료가 g이나 ml로 적었으면 큰술로 바꿔요 (된장 30g → 1큰술 반, 간마늘 5g → 1작은술, 간장 15ml → 1큰술).
  · 물·육수·우유처럼 많이 붓는 것 → 컵 (1컵 = 종이컵 1컵 = 180ml). 물 380ml → 2컵. 15~45ml면 큰술로.
  · 채소·두부·계란·버섯 → 개수로 (애호박 65g → 1/4개, 두부 90g → 1/3모, 대파 30g → 1/3대, 양파 40g → 1/4개, 청양고추 5g → 1/2개, 느타리버섯 40g → 1줌, 멸치 10g → 한 줌).
    참고 무게: 애호박 1개 300g, 양파 1개 200g, 대파 1대 100g, 두부 1모 300g, 고추 1개 10g, 감자·당근 1개 200g, 계란 1개 50g, 버섯·나물 한 줌 50g.
  · 고기·생선·해산물은 g 그대로 (예: "돼지고기 200g"). 근은 600g.
  · 숫자는 1/2, 1/3, 1/4, 2/3, 1, 1.5, 2 처럼 보기 좋게 맞춰요. "약간", "적당량"은 그대로.
- servings: 자료에 나온 인분. 안 나오면 재료 양을 보고 짐작해서 1~6 사이 숫자로 꼭 넣어요 (모르겠으면 2).
- steps: 만드는 순서를 초등학생도 따라 할 수 있게 짧은 문장으로, 자기 말로 다시 써요. 문장 끝은 꼭 "~해요"체로 ("넣어요", "끓여요"). "~한다", "~하세요"는 쓰지 않아요. 단계 안의 양도 위와 같은 생활 계량으로 써요 (물 750ml → 물 4컵). 한 단계에 한 가지 일. 많아도 12단계.
- time: 만드는 데 걸리는 대략 분(숫자). 모르면 0.
- emoji: 요리에 어울리는 이모지 하나.
- category: 아래 중 딱 하나. 밥·면(볶음밥, 덮밥, 김밥, 국수, 파스타, 라면) / 국·찌개(국, 찌개, 탕, 전골, 수프) / 고기·생선(고기나 생선이 주인공인 한 끼 요리: 제육볶음, 불고기, 스테이크, 생선구이) / 반찬(나물, 무침, 조림, 볶음, 전, 계란말이, 김치처럼 곁들여 먹는 것) / 간식·음료(떡볶이, 토스트, 디저트, 빵, 음료) / 기타.
- 레시피가 아니거나 재료·순서를 거의 알 수 없으면 isRecipe를 false로 하고 나머지는 비워요.
- 자료가 여러 요리를 다루면 제목에 나온 대표 요리 하나만.

[반환 형식] 마크다운 없이 JSON만:
{"isRecipe":true,"name":"","emoji":"","category":"","time":0,"servings":0,"ingredients":[{"name":"","amount":""}],"seasonings":[{"name":"","amount":""}],"steps":[""]}
`;

// ── AI에 쓴 돈 어림하기 (SQL: 20270101_ai_budget.sql) ──
// AI가 답할 때마다 쓴 토큰을 서버에 적어요. 충전금의 80%를 쓰거나 AI가 돈 때문에 멈추면 운영자에게 알려요.
// 답을 기다리는 사람이 늦어지지 않게 뒤에서 하고, 실패해도(SQL을 아직 안 했어도) 읽기는 그대로 돼요.
// 같은 코드가 receipt-ocr과 recipe-from-link에 있어요. 하나를 고치면 둘 다 고쳐요.
function noteSpend(fn: "ai_spend_add" | "ai_spend_stopped", args: Record<string, unknown>) {
  const base = Deno.env.get("SUPABASE_URL"), key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!base || !key) return;
  EdgeRuntime.waitUntil((async () => {
    try {
      const res = await fetch(`${base}/rest/v1/rpc/${fn}`, {
        method: "POST",
        headers: { "Content-Type": "application/json", apikey: key, Authorization: `Bearer ${key}` },
        body: JSON.stringify(args),
      });
      if (!res.ok) { console.warn(`${fn} 오류:`, res.status, (await res.text()).slice(0, 200)); return; }
      const secret = Deno.env.get("PUSH_CRON_SECRET");
      if ((await res.json()) !== true || !secret) return;
      // 새 알림이 생겼어요. 바로 보내요 (못 보내도 저녁 6시·밤 9시에 다시 보내요)
      const push = await fetch(`${base}/functions/v1/push-send`, {
        method: "POST",
        headers: { "Content-Type": "application/json", "x-cron-secret": secret },
        body: JSON.stringify({ kind: "operator" }),
      });
      if (!push.ok) console.warn("push-send 오류:", push.status);
    } catch (e) {
      console.warn(`${fn} 실패:`, e instanceof Error ? e.message : e);
    }
  })());
}
function noteUsage(kind: string, model: string, usage: any) {
  if (!usage) return;
  noteSpend("ai_spend_add", {
    p_kind: kind,
    p_model: model,
    p_in: Number(usage.promptTokenCount) || 0,
    p_out: (Number(usage.candidatesTokenCount) || 0) + (Number(usage.thoughtsTokenCount) || 0),
  });
}
// 돈 때문에 멈춘 것인지: 충전금 0은 402, 한 달 최대 금액은 429에 "spending cap"이라고 와요.
// 그냥 붐비는 429("check your plan and billing details")와 헷갈리지 않게 봐요.
function isOutOfMoney(status: number, message: string): boolean {
  return status === 402 || (status === 429 && /prepay\w* credits|spend(ing)? cap/i.test(message));
}

function buildBody(model: string, material: string, videoUrl: string): string {
  const generationConfig: Record<string, unknown> = { responseMimeType: "application/json", maxOutputTokens: 8192 };
  const level = thinkingLevelFor(model);
  if (level) generationConfig.thinkingConfig = { thinkingLevel: level };
  if (videoUrl) generationConfig.mediaResolution = "MEDIA_RESOLUTION_LOW";
  const parts: any[] = [];
  if (videoUrl) parts.push({ file_data: { file_uri: videoUrl } });
  parts.push({ text: PROMPT + "\n[자료]\n" + material });
  return JSON.stringify({ contents: [{ role: "user", parts }], generationConfig });
}

async function callGemini(model: string, apiKey: string, material: string, videoUrl: string, timeoutMs: number): Promise<any> {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    const res = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`, {
      method: "POST",
      headers: { "Content-Type": "application/json", "x-goog-api-key": apiKey },
      body: buildBody(model, material, videoUrl),
      signal: controller.signal,
    });
    const data = await res.json().catch(() => ({}));
    if (!res.ok) {
      // 실패 이유를 나눠 적어요. 앱 화면 아래 "확인용"에 보여서 원인을 바로 알 수 있어요.
      const msg = String(data?.error?.message || "").slice(0, 200);
      console.error(`[${model}] Gemini ${res.status}:`, msg);
      // 돈이 떨어지면 모든 모델이 같이 멈춰요
      if (isOutOfMoney(res.status, msg)) {
        noteSpend("ai_spend_stopped", {});
        throw new HttpError("지금은 레시피를 읽을 수 없어요. 직접 적어 주세요.", 503, "ai_stopped");
      }
      if (res.status === 429) throw new HttpError("AI 사용 한도를 넘었어요. 잠시 후 다시 해 주세요.", 429, "ai_quota", msg);
      if (res.status === 404) throw new HttpError("AI 모델을 찾지 못했어요.", 503, "ai_model", msg);
      if (res.status === 400 || res.status === 403) throw new HttpError("AI가 이 자료를 읽지 못했어요.", 502, "ai_rejected", `${res.status} ${msg}`);
      throw new HttpError("AI가 지금 바빠요. 잠시 후 다시 해 주세요.", 503, "ai_busy", `${res.status} ${msg}`);
    }
    noteUsage("recipe", model, data.usageMetadata);
    const cand = data.candidates?.[0];
    const out = (cand?.content?.parts || [])
      .filter((p: any) => typeof p.text === "string" && !p.thought)
      .map((p: any) => p.text).join("").trim()
      .replace(/^```json\s*/i, "").replace(/\s*```$/, "");
    if (!out) {
      const why = cand?.finishReason || data.promptFeedback?.blockReason || "empty";
      throw new HttpError("AI가 답을 주지 않았어요.", 502, "ai_empty", String(why));
    }
    try { return JSON.parse(out); } catch {
      throw new HttpError("AI 답을 읽지 못했어요.", 502, "ai_bad_json", `${cand?.finishReason || ""} ${out.slice(0, 80)}`);
    }
  } catch (e) {
    if (e instanceof HttpError) throw e;
    if (e instanceof DOMException && e.name === "AbortError" || controller.signal.aborted) {
      throw new HttpError("AI가 너무 오래 걸렸어요.", 504, "ai_timeout", `${Math.round(timeoutMs / 1000)}초`);
    }
    throw new HttpError("AI가 레시피를 정리하지 못했어요. 다시 해 주세요.", 502, "ai_failed", e instanceof Error ? e.message.slice(0, 120) : "");
  } finally {
    clearTimeout(timer);
  }
}

const str = (v: unknown, n: number) => (typeof v === "string" ? v.replace(/\s+/g, " ").trim().slice(0, n) : "");
function cleanList(arr: unknown): { name: string; amount: string }[] {
  if (!Array.isArray(arr)) return [];
  return arr
    .map((x: any) => (typeof x === "string" ? { name: x, amount: "" } : { name: str(x?.name, 30), amount: str(x?.amount, 20) }))
    .filter((x) => x.name)
    .slice(0, 30);
}

// "넣는다" → "넣어요", "끓인다" → "끓여요", "완성한다" → "완성해요" (예전에 저장한 레시피 말투를 해요체로)
const HY_SPECIAL: Record<string, string> = {'써':'썰어요','만드':'만들어요','마':'말아요','더':'덜어요','터':'털어요','푸':'풀어요','굽':'구워요','붓':'부어요','젓':'저어요','듣':'들어요','가':'갈아요'};
function hySyl(c: string): any { const n = c.charCodeAt(0) - 0xAC00; return n<0||n>11171 ? null : {cho: Math.floor(n/588), jung: Math.floor(n%588/28), jong: n%28}; }
function hyMake(cho: number, jung: number, jong?: number): string { return String.fromCharCode(0xAC00 + cho*588 + jung*28 + (jong||0)); }
function hyConj(stem: string): string | null {
  if(HY_SPECIAL[stem.slice(-2)] && stem.length>=2) return stem.slice(0,-2) + HY_SPECIAL[stem.slice(-2)];
  if(HY_SPECIAL[stem.slice(-1)]) return stem.slice(0,-1) + HY_SPECIAL[stem.slice(-1)];
  const last = stem.slice(-1), head = stem.slice(0,-1), s = hySyl(last);
  if(!s) return null;
  if(last==='하') return head + '해요';
  if(last==='되') return head + '돼요';
  if(s.jong){ // 받침 있는 말: 볶아요, 넣어요
    const yang = s.jung===0 || s.jung===8; // ㅏ, ㅗ
    return stem + (yang ? '아요' : '어요');
  }
  const J = s.jung;
  if(J===20) return head + hyMake(s.cho, 6) + '요';           // ㅣ → ㅕ: 끓이 → 끓여
  if(J===8) return head + hyMake(s.cho, 9) + '요';            // ㅗ → ㅘ: 보 → 봐
  if(J===13) return head + hyMake(s.cho, 14) + '요';          // ㅜ → ㅝ: 주 → 줘
  if(J===18){                                                  // ㅡ
    if(last==='르' && head){ const p = hySyl(head.slice(-1)); if(p && !p.jong){ const yang = p.jung===0||p.jung===8; return head.slice(0,-1) + hyMake(p.cho, p.jung, 8) + (yang?'라요':'러요'); } }
    const p = head ? hySyl(head.slice(-1)) : null; const yang = p && (p.jung===0||p.jung===8);
    return head + hyMake(s.cho, yang ? 0 : 4) + '요';
  }
  return stem + '요';                                          // ㅏ ㅓ ㅐ ㅔ ㅕ: 내요, 켜요, 서요
}
function toHaeyo(text: unknown): string {
  return String(text||'').replace(/([가-힣]+)다(?=[.!~]*(?:\s|$|[,)]))/g, (m: string, w: string)=>{
    let stem: string | null = null;
    if(w.endsWith('는') && w.length>1) stem = w.slice(0,-1);
    else { const s = hySyl(w.slice(-1)); if(s && s.jong===4) stem = w.slice(0,-1) + hyMake(s.cho, s.jung, 0); }
    if(!stem || /^(있|없|같|많|좋|싫|작|크|적)$/.test(stem)) return m;
    const out = hyConj(stem);
    return out || m;
  }).replace(/(해요|어요|아요|워요|봐요|줘요|여요|돼요|[가-힣]요)\.\s*$/,'$1.');
}
const CATS = ["밥·면", "국·찌개", "고기·생선", "반찬", "간식·음료", "기타"];
function normalize(p: any) {
  const n = (v: unknown, max: number) => { const x = Math.round(Number(v)); return Number.isFinite(x) && x > 0 && x <= max ? x : 0; };
  return {
    isRecipe: p?.isRecipe !== false,
    name: str(p?.name, 30),
    emoji: str(p?.emoji, 8) || "🍽️",
    category: CATS.includes(str(p?.category, 10)) ? str(p?.category, 10) : "",
    time: n(p?.time, 600),
    servings: n(p?.servings, 20),
    ingredients: cleanList(p?.ingredients),
    seasonings: cleanList(p?.seasonings),
    steps: (Array.isArray(p?.steps) ? p.steps : []).map((s: unknown) => toHaeyo(str(s, 300))).filter(Boolean).slice(0, 20),
  };
}

// 레시피 글처럼 보이는지 (숫자와 재료 단위가 꽤 있는지)
function looksLikeRecipe(text: string): boolean {
  const hits = (text.match(/\d+\s*(g|kg|ml|L|개|큰술|작은술|스푼|숟가락|컵|T|t|모|대|줌|쪽|장|인분)|약간|적당량/g) || []).length;
  return hits >= 3;
}

console.info("recipe-from-link function started");

// ── AI 횟수 제한 ─────────────────────────────
// 냉장고마다 한 달에 쓸 수 있는 횟수가 정해져 있어요 (SQL: ai_limits 표).
// 횟수는 "성공했을 때만" 빠져요 (SQL: 20261208_charge_on_success.sql).
//  1) 시작할 때 ai_credit_start: 남았는지 보고 "일하는 중"만 적어요. 아직 안 빼요.
//  2) 결과를 보내기 바로 전에 ai_credit_finish: 이때 1번을 빼요.
//     앱에서 [그만하기]를 눌렀으면(ai_credit_stop) 빼지 않고 결과도 보내지 않아요.
//  3) 실패하면 ai_credit_stop: 뺀 게 없으니 그냥 멈춤으로 적어요.
// 새 SQL을 아직 실행하지 않았으면 옛 방식(먼저 빼고, 실패하면 돌려주기)으로 해요.
type Credit = { ok: boolean; used?: number; limit?: number; left?: number; skipped?: boolean; legacy?: boolean; stopped?: boolean };
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
function missingFn(error: any): boolean {
  return error?.code === "PGRST202" || /does not exist|Could not find the function/i.test(error?.message || "");
}
function pickRequestId(v: unknown): string {
  return typeof v === "string" && UUID_RE.test(v) ? v : crypto.randomUUID();
}
async function useCreditLegacy(ctx: any, householdId: string, kind: string): Promise<Credit> {
  const { data, error } = await ctx.supabase.rpc("use_ai_credit", { p_household_id: householdId, p_kind: kind });
  if (error) {
    if (missingFn(error)) {
      // 횟수 세는 함수가 없으면 멈춰요. 예전에는 제한 없이 AI를 썼어요 (점검 54번, 2026-12-16).
      console.error("use_ai_credit·ai_credit_start 함수가 서버에 없어요. SQL을 먼저 실행해 주세요.");
      throw new HttpError("잠시 후 다시 해 주세요.", 503, "credit_missing");
    }
    if (/NOT_A_MEMBER/.test(error.message || "")) throw new HttpError("이 냉장고 가족이 아니에요.", 403, "not_member");
    console.error("use_ai_credit 오류:", error);
    throw new HttpError("잠시 후 다시 해 주세요.", 503, "credit_error");
  }
  return { ...(data as Credit), legacy: true };
}
async function startCredit(ctx: any, householdId: unknown, kind: string, requestId: string): Promise<Credit> {
  if (typeof householdId !== "string" || !/^[0-9a-f-]{36}$/i.test(householdId)) {
    throw new HttpError("냉장고를 먼저 골라 주세요.", 400, "no_household");
  }
  const { data, error } = await ctx.supabase.rpc("ai_credit_start", { p_household_id: householdId, p_kind: kind, p_request_id: requestId });
  if (error) {
    if (missingFn(error)) return useCreditLegacy(ctx, householdId, kind);
    if (/NOT_A_MEMBER/.test(error.message || "")) throw new HttpError("이 냉장고 가족이 아니에요.", 403, "not_member");
    console.error("ai_credit_start 오류:", error);
    throw new HttpError("잠시 후 다시 해 주세요.", 503, "credit_error");
  }
  return data as Credit;
}
// 성공했을 때 1번 빼기. [그만하기]를 이미 눌렀으면 false 를 돌려줘요.
// 결과도 같이 적어 둬요. 앱을 잠깐 나갔다 와서 연결이 끊겨도 앱이 다시 가져갈 수 있어요.
async function finishCredit(ctx: any, requestId: string, credit: Credit | null, result: unknown = null): Promise<boolean> {
  if (!credit || !credit.ok || credit.skipped || credit.legacy) return true;
  const { data, error } = await ctx.supabase.rpc("ai_credit_finish", { p_request_id: requestId, p_result: result });
  if (error) {
    // 빼기에 실패해도 사용자에게는 결과를 줘요 (안 빠진 채로 끝나요).
    console.error("ai_credit_finish 오류:", error.message);
    return true;
  }
  if (data && data.stopped) return false;
  if (data && typeof data.left === "number") { credit.left = data.left; credit.limit = data.limit; }
  return true;
}
// 실패했을 때. 새 방식은 뺀 게 없으니 멈춤으로만 적고, 옛 방식은 돌려줘요.
async function stopCredit(ctx: any, householdId: string, kind: string, requestId: string, credit: Credit | null) {
  if (!credit || !credit.ok || credit.skipped) return;
  if (credit.legacy) {
    const { error } = await ctx.supabase.rpc("refund_ai_credit", { p_household_id: householdId, p_kind: kind });
    if (error) console.warn("refund_ai_credit 오류:", error.message);
    return;
  }
  const { error } = await ctx.supabase.rpc("ai_credit_stop", { p_request_id: requestId });
  if (error) console.warn("ai_credit_stop 오류:", error.message);
}

// 서버에서 따로 정리하다 실패했을 때: 횟수는 안 빼고, 앱이 보여 줄 실패 이유를 적어 둬요.
async function failCredit(ctx: any, requestId: string, credit: Credit, result: Record<string, unknown>) {
  const { error } = await ctx.supabase.rpc("ai_credit_fail", { p_request_id: requestId, p_result: result });
  if (!error) return;
  if (missingFn(error)) {
    // 새 SQL을 아직 안 했으면 멈춤으로만 적어요 (앱은 "가져오지 못했어요"로 보여 줘요)
    const r = await ctx.supabase.rpc("ai_credit_stop", { p_request_id: requestId });
    if (r.error) console.warn("ai_credit_stop 오류:", r.error.message);
    return;
  }
  console.warn("ai_credit_fail 오류:", error.message);
}

type JobResult = { status: number; body: Record<string, unknown> };
function errorResult(error: unknown): JobResult {
  const status = error instanceof HttpError ? error.status : 500;
  const code = error instanceof HttpError ? error.code : "error";
  const message = error instanceof Error ? error.message : "레시피를 가져오지 못했어요.";
  console.error(`recipe-from-link error (${status}):`, message);
  return { status, body: { error: message, code } };
}

// 페이지를 읽고 AI로 정리하는 일. 성공하면 여기서 무료 횟수를 1번 빼요(finishCredit).
async function runRecipeJob(ctx: any, apiKey: string, url: string, pastedText: string, credit: Credit, requestId: string): Promise<JobResult> {
  let page: PageInfo = { sourceType: "text", sourceName: "", title: "", image: "", text: "", videoUrl: "" };
  let fetchFailed = false;
  if (url) {
    const u = checkUrl(url);
    page.sourceType = sourceTypeOf(u);
    try {
      page = await readPage(u);
    } catch (e) {
      console.warn("페이지 읽기 실패:", e instanceof Error ? e.message : e);
      fetchFailed = true;
    }
  }

  const ownText = pastedText.replace(url, "").trim();
  const pageText = page.text.slice(0, MAX_TEXT_CHARS);
  const material = [
    page.title ? `제목: ${page.title}` : "",
    page.sourceName ? `출처: ${page.sourceName}` : "",
    ownText ? `사용자가 붙여 넣은 글:\n${ownText}` : "",
    pageText ? `페이지 글:\n${pageText}` : "",
  ].filter(Boolean).join("\n\n");
  // AI를 부를 때마다 어떻게 됐는지 적어 둬요 (실패하면 앱에 "확인용"으로 보여 줘요)
  const tries: { model: string; code: string; detail: string }[] = [];
  let useVideoFlag = false;
  const needText = (error: string, extra: Record<string, unknown> = {}): JobResult => ({
    status: 422,
    body: { error, code: "need_text", title: page.title, image: page.image, sourceType: page.sourceType, sourceName: page.sourceName, tries, video: useVideoFlag, fetchFailed, ...extra },
  });

  // 유튜브인데 설명에 레시피가 없으면 AI가 영상을 직접 봐요.
  const useVideo = !!page.videoUrl && !looksLikeRecipe(ownText + "\n" + pageText);
  useVideoFlag = useVideo;
  if (!useVideo && !looksLikeRecipe(material) && material.length < 60) {
    // 글을 거의 못 읽었어요 (인스타그램 로그인 화면 등). 앱에서 글을 붙여 달라고 물어봐요.
    tries.push({ model: "-", code: fetchFailed ? "page_fetch_failed" : "page_no_text", detail: `${page.sourceType} ${material.length}자` });
    return needText("이 링크에서는 레시피 글을 읽지 못했어요.");
  }

  const models = [...new Set([PRIMARY_MODEL, FALLBACK_MODEL, LAST_MODEL].filter(Boolean))];
  const started = Date.now();
  let lastErr: HttpError | null = null;
  for (const model of models) {
    const remaining = TOTAL_BUDGET_MS - (Date.now() - started);
    if (remaining < 10_000) break;
    try {
      const r = normalize(await callGemini(model, apiKey, material, useVideo ? page.videoUrl : "", Math.min(useVideo ? 80_000 : 40_000, remaining - 3_000)));
      if (!r.isRecipe || (!r.ingredients.length && !r.steps.length)) {
        tries.push({ model, code: "not_recipe", detail: "" });
        return needText("레시피를 찾지 못했어요.");
      }
      const out: Record<string, unknown> = {
        ...r,
        name: r.name || str(page.title, 30) || "이름 없는 요리",
        image: /^https:\/\//.test(page.image) ? page.image : page.image.replace(/^http:/, "https:"),
        url,
        sourceType: page.sourceType,
        sourceName: page.sourceName,
        fromVideo: useVideo,
        model,
      };
      // 앱에서 [그만하기]를 눌렀으면 빼지 않고 결과도 보내지 않아요.
      if (!(await finishCredit(ctx, requestId, credit, out))) {
        return { status: 409, body: { error: "그만했어요.", code: "stopped" } };
      }
      console.info(`[${model}] 정리 완료: ${r.name} 재료 ${r.ingredients.length} 단계 ${r.steps.length}${useVideo ? " (영상)" : ""}`);
      return { status: 200, body: { ...out, credit: credit.skipped ? null : { left: credit.left, limit: credit.limit } } };
    } catch (e) {
      lastErr = e instanceof HttpError ? e : new HttpError("AI가 레시피를 정리하지 못했어요.", 502, "ai_failed");
      tries.push({ model, code: lastErr.code, detail: lastErr.detail || "" });
      // 돈이 떨어졌으면 다른 모델도 안 돼요. 글을 붙여 달라고도 하지 않아요.
      if (lastErr.code === "ai_stopped") return errorResult(lastErr);
      console.warn(`[${model}] 실패(${lastErr.code}) ${lastErr.detail || ""}, 다음 모델로`);
    }
  }
  if (!tries.length) tries.push({ model: "-", code: "no_time", detail: "" });
  // 모든 모델이 한도·바쁨·모델 없음이면, 영상 탓이 아니라 AI 쪽 문제예요. 글을 붙여 달라고 하지 않아요.
  const aiSide = tries.length > 0 && tries.every((t) => ["ai_quota", "ai_busy", "ai_model"].includes(t.code));
  if (aiSide) {
    const quota = tries.some((t) => t.code === "ai_quota");
    return { status: quota ? 429 : 503, body: { error: lastErr?.message || "AI가 지금 바빠요.", code: quota ? "ai_quota" : "ai_busy", tries, video: useVideo } };
  }
  // 영상에서 레시피를 못 읽었으면, 설명·고정 댓글 글을 붙여 달라고 앱에서 물어봐요.
  if (useVideo || ["instagram", "tiktok"].includes(page.sourceType)) {
    return needText(lastErr?.message || "영상에서 레시피를 읽지 못했어요.");
  }
  const r = errorResult(lastErr || new HttpError("AI가 레시피를 정리하지 못했어요.", 502, "ai_failed"));
  r.body.tries = tries;
  return r;
}

export default {
  fetch: withSupabase({ auth: "user" }, async (req, ctx) => {
    let credit: Credit | null = null;
    let householdId = "";
    let requestId = "";
    let done = false; // true 면 finally 에서 멈춤으로 적지 않아요
    try {
      if (req.method !== "POST") throw new HttpError("POST 요청만 받아요.", 405);
      const apiKey = Deno.env.get("GEMINI_API_KEY");
      if (!apiKey) throw new HttpError("AI 키가 설정되지 않았어요.", 500, "no_key");

      const body: ReqPayload = await req.json().catch(() => ({}));
      const pastedText = str(body.text, MAX_TEXT_CHARS * 2) ? String(body.text).slice(0, MAX_TEXT_CHARS) : "";
      const url = pickUrl(body.url || "") || pickUrl(pastedText);
      if (!url && !pastedText) throw new HttpError("링크나 레시피 글을 넣어 주세요.", 400, "empty");
      if (url) checkUrl(url);

      // 남은 횟수만 보고 "일하는 중"으로 적어요. 레시피를 다 만들었을 때만 1번을 빼요.
      householdId = String(body.household_id || "");
      requestId = pickRequestId(body.request_id);
      credit = await startCredit(ctx, body.household_id, "recipe", requestId);
      if (credit.stopped) {
        credit = null;
        return Response.json({ error: "그만했어요.", code: "stopped" }, { status: 409 });
      }
      if (!credit.ok) {
        return Response.json({
          error: `이번 달 레시피 가져오기 ${credit.limit}번을 다 썼어요.`,
          code: "limit", used: credit.used, limit: credit.limit, left: 0,
        }, { status: 402 });
      }

      // 앱이 async 로 부르면: 바로 "받았어요"라고 답하고, 정리는 서버에서 따로 끝까지 해요.
      // 앱을 나가거나 화면을 꺼서 연결이 끊겨도 정리는 멈추지 않아요. 앱은 ai_request_result 로 결과를 가져가요.
      if (body.async === true && !credit.legacy && !credit.skipped) {
        const c = credit, id = requestId;
        EdgeRuntime.waitUntil((async () => {
          let r: JobResult;
          try { r = await runRecipeJob(ctx, apiKey, url, pastedText, c, id); } catch (e) { r = errorResult(e); }
          if (r.status !== 200 && r.status !== 409) await failCredit(ctx, id, c, { ...r.body, status: r.status });
        })());
        done = true;
        return Response.json({ pending: true, request_id: id }, { status: 202 });
      }

      const r = await runRecipeJob(ctx, apiKey, url, pastedText, credit, requestId);
      if (r.status === 200 || r.status === 409) done = true;
      return Response.json(r.body, { status: r.status });
    } catch (error) {
      const r = errorResult(error);
      return Response.json(r.body, { status: r.status });
    } finally {
      if (!done) await stopCredit(ctx, householdId, "recipe", requestId, credit);
    }
  }),
};
