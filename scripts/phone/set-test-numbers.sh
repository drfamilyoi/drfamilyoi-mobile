#!/usr/bin/env bash
# DFOI-353 · Số thử OTP của Supabase Auth: 84900000101–84900000300, mã 123456.
# SMS thật đi qua Twilio Verify trial (40 lượt, chỉ số đã xác minh), nên QA dùng
# các số này để giữ lượt — trong app gõ 0900000101 … 0900000300, không gửi tin.
# Chỉ đổi danh sách số thử, không chạm cấu hình Twilio Verify.
#
#   SUPABASE_PAT=sbp_... bash scripts/phone/set-test-numbers.sh
#   (supabase.com/dashboard/account/tokens)
#
# Tuỳ chọn: FIRST=101 LAST=300 CODE=123456 VALID_UNTIL=2027-06-30T23:59:59Z
#
# Ghi đè cả danh sách số thử trong dashboard (Authentication → Phone).
#
# ponytail: một dải 200 số thay cho script tự thêm số khi có người đăng ký —
# 200 lượt đăng ký là thừa cho QA + buổi bảo vệ. Hết số thì nới LAST, hoặc
# giải phóng số của tài khoản test cũ (mất SĐT đã xác minh của chúng):
#
#   -- số nào đang có chủ
#   select a.email, a.phone from auth.users a where a.phone like '849000%' order by a.phone;
#   -- giải phóng tất cả
#   update auth.users set phone = null, phone_confirmed_at = null where phone like '849000%';
#   update public.users set phone = null where phone like '+849000%';
set -euo pipefail

PROJECT_REF=${PROJECT_REF:-jneuoddkouwtrlaepgpc}
FIRST=${FIRST:-101} LAST=${LAST:-300} CODE=${CODE:-123456}
VALID_UNTIL=${VALID_UNTIL:-2027-06-30T23:59:59Z}
: "${SUPABASE_PAT:?set SUPABASE_PAT}"

list=$(for i in $(seq "$FIRST" "$LAST"); do printf '849%08d=%s,' "$i" "$CODE"; done)
list=${list%,}

API=https://api.supabase.com/v1/projects/$PROJECT_REF/config/auth
curl -sf -X PATCH "$API" -H "Authorization: Bearer $SUPABASE_PAT" -H 'Content-Type: application/json' \
  -d "{\"sms_test_otp\":\"$list\",\"sms_test_otp_valid_until\":\"$VALID_UNTIL\"}" > /dev/null

# Đọc lại: đếm số thử đang có, hạn, và độ dài/hạn mã.
curl -sf "$API" -H "Authorization: Bearer $SUPABASE_PAT" | node -e '
let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{const c=JSON.parse(s);
const n=(c.sms_test_otp||"").split(",").filter(Boolean);
console.log(`test numbers: ${n.length} (${n[0]} … ${n.at(-1)})`);
console.log(`valid until: ${c.sms_test_otp_valid_until}`);
console.log(`otp length: ${c.sms_otp_length}, expiry: ${c.sms_otp_exp}s, phone enabled: ${c.external_phone_enabled}, sms hook: ${c.hook_send_sms_enabled}`);});'
