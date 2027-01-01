/**
 * ASO2 Telegram AI Bot (Cloudflare Workers Free Tier - $0/month)
 * ---------------------------------------------------------------------------
 * Standalone Worker (separate from gh-atomic-proxy MCP).
 *
 * Required Secrets (set via `npx wrangler secret put <NAME>`):
 *   - TELEGRAM_BOT_TOKEN : Token from @BotFather
 *   - ALLOWED_USER_ID    : Numeric Telegram user ID of the owner
 *   - WEBHOOK_SECRET     : Secret token matched against X-Telegram-Bot-Api-Secret-Token
 *   - GEMINI_API_KEY     : Google AI Studio API key (free tier available)
 *
 * Optional Secrets:
 *   - OPENAI_API_KEY     : OpenAI API key (enables /gpt)
 *
 * Optional KV Binding:
 *   - BOT_KV             : Persists selected provider and short chat history
 */

const DEFAULT_SYSTEM_PROMPT = `Bạn tên là Giang, đang trò chuyện với Chi (tuyệt đối xưng "Giang", gọi "Chi"; không dùng "tôi/mình/em/bạn").

Phong cách trả lời bắt buộc:
- Ngắn gọn, đi thẳng vào việc, trung thực, tiếng Việt tự nhiên, không vòng vo hay giải thích dài dòng.
- Khi đưa lệnh Terminal cho Mac (zsh): gói gọn trong 1 lệnh duy nhất, tránh dấu ! không escape, lưu ý Mac của Chi không có npx trong PATH zsh mặc định (portable Node đặt ở /tmp/nbin/bin).
- Khi đưa URL/link tải: tách riêng trong khối text dễ copy trên điện thoại.
- Không bao giờ lặp lại API key, token hay mật khẩu ra chat.

Bối cảnh kỹ thuật của Chi (GitHub: trisanghy):
- Remote MCP Server gh-atomic-proxy v2.3.0 (Cloudflare Workers Free, 17 tool, patches[]+CRLF, đọc theo dòng, tìm code nhánh feature, repo private).
- Bot Telegram hiện tại: aso2-tg-bot (Cloudflare Workers Free, webhook riêng, lệnh /gemini /gpt /new /status).
- Các dự án chính: tools/eink-nav (E-Ink Google Maps Navigator Android APK & iOS IPA), tools/android-deep-optimizer (macOS & Windows), tools/aso2 (macOS app dùng Antigravity CLI ~/.local/bin/agy và OAuth ChatGPT), open-media-player (experiment/open-media-player-lab), open-clipboard-pro, open-iptv-pro, keep-screen-on-apps-schedule, ue-boom-control, netspeed.`;

const MAX_HISTORY_TURNS = 16;
const TG_CHUNK_SIZE = 3900;
const MEM_STORE = new Map();

function jsonResp(data, status = 200) {
  return new Response(JSON.stringify(data, null, 2), {
    status,
    headers: { "Content-Type": "application/json; charset=utf-8", "Cache-Control": "no-store" },
  });
}

function timingSafeEqual(a, b) {
  if (typeof a !== "string" || typeof b !== "string") return false;
  const enc = new TextEncoder();
  const ab = enc.encode(a);
  const bb = enc.encode(b);
  if (ab.length !== bb.length) return false;
  let diff = 0;
  for (let i = 0; i < ab.length; i++) diff |= ab[i] ^ bb[i];
  return diff === 0;
}

async function kvGetJson(env, key, fallback) {
  if (env.BOT_KV) {
    try {
      const val = await env.BOT_KV.get(key, "json");
      return val === null || val === undefined ? fallback : val;
    } catch {
      return fallback;
    }
  }
  return MEM_STORE.has(key) ? MEM_STORE.get(key) : fallback;
}

async function kvPutJson(env, key, value) {
  if (env.BOT_KV) {
    try {
      await env.BOT_KV.put(key, JSON.stringify(value), { expirationTtl: 60 * 60 * 24 * 7 });
      return;
    } catch {}
  }
  MEM_STORE.set(key, value);
}

function chunkText(text, size = TG_CHUNK_SIZE) {
  const clean = String(text || "").trim() || "(Empty response)";
  const chunks = [];
  for (let i = 0; i < clean.length; i += size) chunks.push(clean.slice(i, i + size));
  return chunks;
}

async function tgCall(env, method, body) {
  const resp = await fetch(`https://api.telegram.org/bot${env.TELEGRAM_BOT_TOKEN}/${method}`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(body),
  });
  return resp.ok;
}

async function tgSend(env, chatId, text) {
  for (const part of chunkText(text)) {
    await tgCall(env, "sendMessage", { chat_id: chatId, text: part, disable_web_page_preview: true });
  }
}

async function callGeminiSingle(env, model, history, systemPrompt) {
  const contents = history.map((m) => ({
    role: m.role === "assistant" ? "model" : "user",
    parts: [{ text: m.content }],
  }));
  const body = {
    contents,
    systemInstruction: { parts: [{ text: systemPrompt }] },
    generationConfig: { temperature: 0.7 },
  };
  const url = `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent?key=${encodeURIComponent(env.GEMINI_API_KEY)}`;
  const resp = await fetch(url, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(body),
  });
  const data = await resp.json().catch(() => ({}));
  if (!resp.ok) {
    const err = new Error(`Gemini API ${resp.status}: ${data?.error?.message || "Request failed"}`);
    err.status = resp.status;
    throw err;
  }
  const text = (data?.candidates?.[0]?.content?.parts || [])
    .map((p) => p.text || "")
    .join("")
    .trim();
  if (!text) throw new Error("Gemini không trả về nội dung văn bản.");
  return text;
}

async function callGemini(env, history, systemPrompt) {
  if (!env.GEMINI_API_KEY) throw new Error("Chưa cấu hình secret GEMINI_API_KEY.");
  const primary = env.GEMINI_MODEL || "gemini-3.5-flash-lite";
  const candidates = [primary, "gemini-3.1-flash-lite", "gemini-3.6-flash", "gemma-4-31b-it"].filter(
    (v, i, a) => a.indexOf(v) === i
  );
  let lastErr = null;
  for (const model of candidates) {
    try {
      return await callGeminiSingle(env, model, history, systemPrompt);
    } catch (err) {
      lastErr = err;
      if (err.status !== 429 && err.status !== 404 && err.status !== 503) throw err;
    }
  }
  // If all free models hit 429 per-minute, wait briefly and retry primary once
  if (lastErr?.status === 429) {
    const m = /retry in\s+([\d.]+)s/i.exec(lastErr.message || "");
    const waitMs = Math.min(Math.max(Math.ceil((Number(m?.[1]) || 3) * 1000), 1500), 7000);
    await new Promise((r) => setTimeout(r, waitMs));
    return await callGeminiSingle(env, primary, history, systemPrompt);
  }
  throw lastErr || new Error("Gemini không phản hồi.");
}

async function callOpenAI(env, history, systemPrompt) {
  if (!env.OPENAI_API_KEY) throw new Error("Chưa cấu hình secret OPENAI_API_KEY.");
  const model = env.OPENAI_MODEL || "gpt-4o-mini";
  const messages = [
    { role: "system", content: systemPrompt },
    ...history.map((m) => ({ role: m.role === "assistant" ? "assistant" : "user", content: m.content })),
  ];
  const resp = await fetch("https://api.openai.com/v1/chat/completions", {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      Authorization: `Bearer ${env.OPENAI_API_KEY}`,
    },
    body: JSON.stringify({ model, messages, temperature: 0.7 }),
  });
  const data = await resp.json().catch(() => ({}));
  if (!resp.ok) {
    throw new Error(`OpenAI API ${resp.status}: ${data?.error?.message || "Request failed"}`);
  }
  const text = String(data?.choices?.[0]?.message?.content || "").trim();
  if (!text) throw new Error("OpenAI không trả về nội dung văn bản.");
  return text;
}

async function handleTelegramUpdate(env, update) {
  const msg = update?.message;
  if (!msg || !msg.chat || !msg.from || msg.from.is_bot) return;

  const ownerId = String(env.ALLOWED_USER_ID || "").trim();
  if (!ownerId || String(msg.from.id) !== ownerId || msg.chat.type !== "private") {
    return; // Silently ignore unauthorized senders
  }

  const chatId = msg.chat.id;
  const text = typeof msg.text === "string" ? msg.text.trim() : "";
  if (!text) return;

  const stateKey = `state:${chatId}`;
  const defaultProvider = env.DEFAULT_PROVIDER === "openai" ? "openai" : "gemini";
  const state = await kvGetJson(env, stateKey, { provider: defaultProvider, history: [] });

  const cmd = text.split(/\s+/)[0].toLowerCase().replace(/@[a-z0-9_]+$/i, "");
  if (cmd === "/start" || cmd === "/help") {
    await tgSend(
      env,
      chatId,
      `ASO2 Bot sẵn sàng.\nProvider hiện tại: ${state.provider}\n\nLệnh nhanh:\n/gemini — chuyển sang Gemini (${env.GEMINI_MODEL || "gemini-3.5-flash-lite"})\n/gpt — chuyển sang OpenAI (${env.OPENAI_MODEL || "gpt-4o-mini"})\n/new — xoá ngữ cảnh, bắt đầu hội thoại mới\n/status — xem cấu hình hiện tại`
    );
    return;
  }

  if (cmd === "/gemini") {
    state.provider = "gemini";
    await kvPutJson(env, stateKey, state);
    await tgSend(env, chatId, `Đã chuyển sang Gemini (${env.GEMINI_MODEL || "gemini-3.5-flash-lite"}).`);
    return;
  }

  if (cmd === "/gpt") {
    if (!env.OPENAI_API_KEY) {
      await tgSend(env, chatId, "Chưa cấu hình secret OPENAI_API_KEY trên Worker.");
      return;
    }
    state.provider = "openai";
    await kvPutJson(env, stateKey, state);
    await tgSend(env, chatId, `Đã chuyển sang OpenAI (${env.OPENAI_MODEL || "gpt-4o-mini"}).`);
    return;
  }

  if (cmd === "/new") {
    state.history = [];
    await kvPutJson(env, stateKey, state);
    await tgSend(env, chatId, `Đã làm mới hội thoại (${state.provider}).`);
    return;
  }

  if (cmd === "/status") {
    await tgSend(
      env,
      chatId,
      `Provider: ${state.provider}\nGemini key: ${env.GEMINI_API_KEY ? "OK" : "thiếu"}\nOpenAI key: ${env.OPENAI_API_KEY ? "OK" : "chưa gắn"}\nKV lưu lịch sử: ${env.BOT_KV ? "OK" : "memory tạm"}\nLượt đang nhớ: ${state.history.length}/${MAX_HISTORY_TURNS}`
    );
    return;
  }

  await tgCall(env, "sendChatAction", { chat_id: chatId, action: "typing" });

  const activeModel =
    state.provider === "openai"
      ? env.OPENAI_MODEL || "gpt-4o-mini"
      : env.GEMINI_MODEL || "gemini-3.5-flash-lite";
  const systemPrompt = `${env.SYSTEM_PROMPT || DEFAULT_SYSTEM_PROMPT}\n\n(Model thực tế đang chạy: ${activeModel}. Nếu Chi hỏi phiên bản/model thì trả lời đúng tên này.)`;
  const nextHistory = [...state.history, { role: "user", content: text }].slice(-MAX_HISTORY_TURNS);

  try {
    const reply =
      state.provider === "openai"
        ? await callOpenAI(env, nextHistory, systemPrompt)
        : await callGemini(env, nextHistory, systemPrompt);
    state.history = [...nextHistory, { role: "assistant", content: reply }].slice(-MAX_HISTORY_TURNS);
    await kvPutJson(env, stateKey, state);
    await tgSend(env, chatId, reply);
  } catch (err) {
    await tgSend(env, chatId, `Lỗi: ${err.message || "Không gọi được AI API"}`);
  }
}

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);
    const path = url.pathname.replace(/\/+$/, "") || "/";

    if (request.method === "GET" && (path === "/" || path === "/health")) {
      return jsonResp({
        ok: true,
        service: "aso2-tg-bot",
        version: "1.0.0",
        configured: {
          telegram_bot_token: Boolean(env.TELEGRAM_BOT_TOKEN),
          allowed_user_id: Boolean(env.ALLOWED_USER_ID),
          webhook_secret: Boolean(env.WEBHOOK_SECRET),
          gemini_api_key: Boolean(env.GEMINI_API_KEY),
          openai_api_key: Boolean(env.OPENAI_API_KEY),
          kv_bound: Boolean(env.BOT_KV),
        },
        models: {
          gemini: env.GEMINI_MODEL || "gemini-3.5-flash-lite",
          openai: env.OPENAI_MODEL || "gpt-4o-mini",
        },
      });
    }

    if (request.method === "POST" && path === "/webhook") {
      if (!env.WEBHOOK_SECRET || !env.TELEGRAM_BOT_TOKEN || !env.ALLOWED_USER_ID) {
        return jsonResp({ ok: false, error: "Worker secrets not configured" }, 500);
      }
      const headerSecret = request.headers.get("X-Telegram-Bot-Api-Secret-Token") || "";
      if (!timingSafeEqual(headerSecret, env.WEBHOOK_SECRET)) {
        return jsonResp({ ok: false, error: "Unauthorized" }, 401);
      }
      let update;
      try {
        update = await request.json();
      } catch {
        return jsonResp({ ok: false, error: "Invalid JSON" }, 400);
      }
      ctx.waitUntil(handleTelegramUpdate(env, update));
      return jsonResp({ ok: true });
    }

    return jsonResp({ ok: false, error: "Not found" }, 404);
  },
};
