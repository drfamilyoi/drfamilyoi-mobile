#!/usr/bin/env bash
# Brevo SMTP + the three {{ .Token }} templates, in one Management API call.
#
# Run once per project. Everything it sets is also reachable by clicking around
# Supabase → Authentication → Emails, but the Source box for the templates stays
# greyed out until custom SMTP is saved — so the order matters and one PATCH
# sidesteps it entirely.
#
#   SUPABASE_PAT=sbp_...        supabase.com/dashboard/account/tokens
#   BREVO_LOGIN=9xxxxx001@smtp-brevo.com   Brevo → SMTP & API → SMTP → Login
#   BREVO_SMTP_KEY=xsmtpsib-... same page, "Generate a new SMTP key"
#   SENDER_EMAIL=no-reply@...   must be a *verified* sender in Brevo
#
# ponytail: env vars, not flags — secrets stay out of shell history and out of
# the repo. Add a .env loader when someone actually runs this more than twice.
set -euo pipefail

PROJECT_REF=${PROJECT_REF:-jneuoddkouwtrlaepgpc}
: "${SUPABASE_PAT:?}" "${BREVO_LOGIN:?}" "${BREVO_SMTP_KEY:?}" "${SENDER_EMAIL:?}"

cd "$(dirname "$0")/.."

python - "$SENDER_EMAIL" "$BREVO_LOGIN" "$BREVO_SMTP_KEY" > /tmp/auth-config.json <<'PY'
import json, sys
sender, login, key = sys.argv[1:4]
def body(path):
    # Both files open with a <!-- ... --> note aimed at whoever pastes them.
    # Harmless in a mail client but it ships internal instructions inside every
    # email's source, so drop it.
    html = open(path, encoding='utf-8').read().lstrip()
    return html.split('-->', 1)[1].lstrip() if html.startswith('<!--') else html

otp = body('docs/email-otp-signup.html')
recovery = body('docs/email-recovery.html')
for name, body in (('signup', otp), ('recovery', recovery)):
    assert '{{ .Token }}' in body, f'{name} template has no {{{{ .Token }}}} — it would mail a link'
json.dump({
    'smtp_host': 'smtp-relay.brevo.com',
    'smtp_port': '587',
    'smtp_user': login,
    'smtp_pass': key,
    'smtp_admin_email': sender,
    'smtp_sender_name': 'DrFamilyOi',
    # Two templates for one flow: signInWithOtp() sends "confirmation" for an
    # address GoTrue has never seen and "magic_link" for one it has. Miss either
    # and half the users get a link while S03 waits for a code.
    'mailer_templates_confirmation_content': otp,
    'mailer_templates_magic_link_content': otp,
    'mailer_templates_recovery_content': recovery,
    'mailer_subjects_confirmation': 'Mã xác thực DrFamilyOi',
    'mailer_subjects_magic_link': 'Mã xác thực DrFamilyOi',
    'mailer_subjects_recovery': 'Mã đặt lại mật khẩu DrFamilyOi',
    'mailer_otp_length': 6,
    'mailer_otp_exp': 3600,
}, sys.stdout)
PY

curl -sS --fail-with-body -X PATCH \
  "https://api.supabase.com/v1/projects/$PROJECT_REF/config/auth" \
  -H "Authorization: Bearer $SUPABASE_PAT" \
  -H 'Content-Type: application/json' \
  --data @/tmp/auth-config.json > /dev/null
rm -f /tmp/auth-config.json

# Read back the three fields that actually decide whether S03 works.
curl -sS "https://api.supabase.com/v1/projects/$PROJECT_REF/config/auth" \
  -H "Authorization: Bearer $SUPABASE_PAT" \
| python -c '
import json,sys
c = json.load(sys.stdin)
tok = lambda k: "{{ .Token }}" in (c.get(k) or "")
print("smtp_host        ", c.get("smtp_host"))
print("sender           ", c.get("smtp_admin_email"))
print("mailer_autoconfirm", c.get("mailer_autoconfirm"), "(must be False — confirm email stays on)")
for k in ("confirmation", "magic_link", "recovery"):
    print(f"{k:17}", "has {{ .Token }}" if tok(f"mailer_templates_{k}_content") else "*** STILL A MAGIC LINK ***")
'
