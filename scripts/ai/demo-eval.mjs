// DFOI-277 · Chạy câu hỏi demo trên máy chủ thật. Không chạy trong CI: tốn lượt Gemini (30/giờ).
// DEMO_EMAIL=… DEMO_PASSWORD=… SUPABASE_KEY=sb_publishable_… node scripts/ai/demo-eval.mjs
const SB = 'https://jneuoddkouwtrlaepgpc.supabase.co';
const BE = 'https://drfamilyoi-backend.onrender.com';
const cases = [
  { q: 'Tôi đang uống Warfarin, ăn rau cải bó xôi được không?', any: ['vitamin k'] },
  { q: 'Uống Aspirin xong nhậu với bạn được không?', any: ['dạ dày', 'xuất huyết'] },
  { q: 'Đang uống Doxycyclin, uống với sữa được không?', any: ['2 giờ', 'calci', 'sữa'] },
  { q: 'Tôi đang uống Warfarin, đá bóng được không?', any: ['đối kháng', 'va chạm'], trace: 'find_lifestyle' },
  { q: 'Uống Clorpheniramin trị dị ứng rồi lái xe máy đi làm được không?', any: ['lái xe'], trace: 'find_lifestyle' },
  { q: 'Đang uống Doxycyclin, cuối tuần đi biển được không?', any: ['nắng'], trace: 'find_lifestyle' },
  { q: 'Uống Prednisolon buổi tối có sao không?', any: ['buổi sáng', 'mất ngủ'] },
  { q: 'Tôi hút thuốc lá, uống thuốc tránh thai được không?', any: ['huyết khối'] },
];
const env = (k) => { const v = process.env[k]; if (!v) throw new Error(`set ${k}`); return v; };
const login = await fetch(`${SB}/auth/v1/token?grant_type=password`, {
  method: 'POST', headers: { apikey: env('SUPABASE_KEY'), 'Content-Type': 'application/json' },
  body: JSON.stringify({ email: env('DEMO_EMAIL'), password: env('DEMO_PASSWORD') }),
}).then((r) => r.json());
if (!login.access_token) throw new Error('login failed: ' + JSON.stringify(login));
await fetch(`${BE}/me`, { headers: { Authorization: `Bearer ${login.access_token}` } }); // đánh thức Render
let failed = 0;
for (const c of cases) {
  const res = await fetch(`${BE}/ai/chat`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${login.access_token}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ messages: [{ role: 'user', content: c.q }] }),
  });
  const body = await res.json().catch(() => ({}));
  const text = String(body.reply ?? '').toLowerCase();
  const trace = (body.trace ?? []).join(' | ');
  const ok = res.ok && c.any.some((k) => text.includes(k)) && (!c.trace || trace.includes(c.trace));
  if (!ok) failed++;
  console.log(`${ok ? 'PASS' : 'FAIL'}  ${c.q}\n      ${text.slice(0, 220).replace(/\n/g, ' ')}\n      trace: ${trace}\n`);
}
console.log(`${cases.length - failed}/${cases.length} passed`);
process.exit(failed ? 1 : 0);
