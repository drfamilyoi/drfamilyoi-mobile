// DEPRECATED 06/11/2026: ZNS cần OA doanh nghiệp đã xác thực + ví ZCA, capstone
// không có. OTP số điện thoại dùng số thử của Supabase (CLAUDE.md, mục "OTP số
// điện thoại"). Hàm vẫn deploy nhưng Send SMS hook để TẮT. Giữ lại làm tham khảo.
//
// Send SMS Hook của Supabase Auth → gửi OTP qua Zalo ZNS thay vì SMS.
//
// Supabase Auth sinh OTP (signInWithOtp(phone), updateUser(phone)…) rồi gọi
// hàm này thay cho nhà cung cấp SMS. Hàm chỉ việc đẩy mã sang một template ZNS
// đã được Zalo duyệt. Không có bảng OTP nào của mình: sinh mã, hết hạn, giới
// hạn gửi lại vẫn là việc của Supabase Auth.
//
// Vì sao Edge Function mà không phải BE trên Render: hook có thời gian chờ vài
// giây, Render free ngủ và dậy mất ~30s — lần gửi OTP đầu tiên sau lúc rảnh sẽ
// hỏng.
//
// Việc ngoài code (OA, template, secret, bật hook): docs/zns-setup.md.

import { Webhook } from "https://esm.sh/standardwebhooks@1.0.0";
import { createClient } from "npm:@supabase/supabase-js@2";

const env = (k: string) => {
  const v = Deno.env.get(k);
  if (!v) throw new Error(`missing env ${k}`);
  return v;
};

const db = createClient(env("SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY"));

/** "+84912345678" / "0912345678" → "84912345678", dạng ZNS nhận. */
function znsPhone(raw: string): string {
  const d = raw.replace(/\D/g, "");
  return d.startsWith("0") ? `84${d.slice(1)}` : d;
}

/**
 * Access token OA sống 25 giờ; refresh token dùng MỘT lần, sống 3 tháng, và
 * mỗi lần làm mới trả về cặp mới. Mất refresh token là phải cấp lại bằng tay.
 *
 * ponytail: hai lần gửi OTP cùng lúc đúng lúc token hết hạn sẽ cùng làm mới,
 * lần sau dùng refresh token đã tiêu và hỏng. Lượng OTP của app nhỏ nên chấp
 * nhận; nếu gặp thì làm mới theo lịch (pg_cron mỗi 23 giờ) thay vì lúc gửi.
 */
async function accessToken(): Promise<string> {
  const { data: row, error } = await db
    .from("zalo_oa_tokens").select("*").eq("id", 1).single();
  if (error || !row) throw new Error("chưa có token Zalo OA (xem docs/zns-setup.md)");
  if (new Date(row.expires_at).getTime() - Date.now() > 60_000) {
    return row.access_token;
  }

  const res = await fetch("https://oauth.zaloapp.com/v4/oa/access_token", {
    method: "POST",
    headers: {
      "Content-Type": "application/x-www-form-urlencoded",
      secret_key: env("ZALO_APP_SECRET"),
    },
    body: new URLSearchParams({
      app_id: env("ZALO_APP_ID"),
      grant_type: "refresh_token",
      refresh_token: row.refresh_token,
    }),
  });
  const t = await res.json();
  if (!t.access_token) throw new Error(`làm mới token Zalo hỏng: ${JSON.stringify(t)}`);

  await db.from("zalo_oa_tokens").update({
    access_token: t.access_token,
    refresh_token: t.refresh_token,
    expires_at: new Date(Date.now() + Number(t.expires_in) * 1000).toISOString(),
    updated_at: new Date().toISOString(),
  }).eq("id", 1);
  return t.access_token;
}

async function sendOtp(phone: string, otp: string) {
  const res = await fetch("https://business.openapi.zalo.me/message/template", {
    method: "POST",
    headers: { "Content-Type": "application/json", access_token: await accessToken() },
    body: JSON.stringify({
      phone: znsPhone(phone),
      template_id: env("ZNS_OTP_TEMPLATE_ID"),
      // Tên tham số do template quyết định lúc tạo trên ZCA.
      template_data: { [Deno.env.get("ZNS_OTP_PARAM") ?? "otp"]: otp },
      tracking_id: crypto.randomUUID(),
      // ZNS_MODE=development: chỉ gửi tới số của quản trị viên OA, không tốn phí.
      ...(Deno.env.get("ZNS_MODE") === "development" ? { mode: "development" } : {}),
    }),
  });
  const body = await res.json();
  if (body.error !== 0) throw new Error(`ZNS ${body.error}: ${body.message}`);
}

const json = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });

Deno.serve(async (req) => {
  const payload = await req.text();
  let user: { phone: string }, sms: { otp: string };
  try {
    const wh = new Webhook(env("SEND_SMS_HOOK_SECRET").replace("v1,whsec_", ""));
    ({ user, sms } = wh.verify(payload, Object.fromEntries(req.headers)) as {
      user: { phone: string };
      sms: { otp: string };
    });
  } catch {
    return json(401, { error: { http_code: 401, message: "bad signature" } });
  }

  try {
    await sendOtp(user.phone, sms.otp);
    return json(200, {});
  } catch (e) {
    console.error(e);
    return json(500, {
      error: { http_code: 500, message: `Không gửi được mã qua Zalo: ${e}` },
    });
  }
});
