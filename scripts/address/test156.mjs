// Kiểm 156 + 157 trên PGlite (dùng nền scripts/payments/harness.mjs), mỗi file chạy HAI lần.
//   cd scripts/payments && npm install --no-save @electric-sql/pglite@0.5.8 && node ../address/test156.mjs
import { db, mig, asUser, pg, fails, check, seedUser, done } from '../payments/harness.mjs';
import assert from 'node:assert/strict';

for (const f of ['156_address_book.sql', '157_admin_units_data.sql']) {
  for (const run of [1, 2]) {
    try { await db.exec(mig(f)); }
    catch (e) { console.log(`${f} lần chạy ${run} lỗi: ${e.message}`); process.exit(1); }
  }
}
console.log('156 + 157 chạy hai lần: ok');

const A = await seedUser('An'), B = await seedUser('Bình');
const add = (uid, label, extra = {}) => asUser(uid, `insert into user_addresses
    (label, recipient_name, recipient_phone, province_code, ward_code, street, is_default)
    values ($1, 'An', '0912345678', $2, $3, '12 Lê Lợi', $4) returning id, user_id, is_default`,
  [label, extra.province ?? '01', extra.ward ?? '00004', extra.isDefault ?? false]).then(r => r[0]);
const mine = uid => asUser(uid, `select label, is_default from user_addresses order by created_at, label`);

await check('157: 34 tỉnh, 3321 xã; ai đăng nhập cũng đọc được, không ghi được', async () => {
  assert.equal((await asUser(A, `select count(*)::int n from admin_provinces`))[0].n, 34);
  assert.equal((await asUser(A, `select count(*)::int n from admin_wards`))[0].n, 3321);
  await fails(asUser(A, `insert into admin_provinces values ('99', 'Tỉnh X', 'X', 'Tỉnh')`), /permission denied/);
});

await check('địa chỉ đầu là mặc định, user_id lấy từ phiên', async () => {
  const r = await add(A, 'Nhà');
  assert.equal(r.user_id, A);
  assert.equal(r.is_default, true);
});

await check('thêm địa chỉ mặc định mới thì bỏ cái cũ', async () => {
  await add(A, 'Cơ quan', { isDefault: true });
  assert.deepEqual(await mine(A), [{ label: 'Nhà', is_default: false }, { label: 'Cơ quan', is_default: true }]);
});

await check('đặt mặc định bằng update; bỏ mặc định của cái đang mặc định thì giữ nguyên', async () => {
  await asUser(A, `update user_addresses set is_default = true where label = 'Nhà'`);
  assert.deepEqual((await mine(A)).map(r => r.is_default), [true, false]);
  await asUser(A, `update user_addresses set is_default = false where label = 'Nhà'`);
  assert.deepEqual((await mine(A)).map(r => r.is_default), [true, false]);
});

await check('xoá địa chỉ mặc định: địa chỉ mới nhất lên thay', async () => {
  await asUser(A, `delete from user_addresses where label = 'Nhà'`);
  assert.deepEqual(await mine(A), [{ label: 'Cơ quan', is_default: true }]);
});

await check('xã phải thuộc đúng tỉnh; SĐT 10 số', async () => {
  await fails(add(A, 'Sai', { province: '79' }), /foreign key/);
  await fails(asUser(A, `insert into user_addresses (label, recipient_name, recipient_phone, province_code, ward_code, street)
    values ('X', 'An', '12345', '01', '00004', 'a')`), /check/);
});

await check('RLS: B không thấy, không sửa, không xoá địa chỉ của A; không ghi hộ A', async () => {
  assert.equal((await mine(B)).length, 0);
  assert.equal((await asUser(B, `update user_addresses set street = 'x' returning id`)).length, 0);
  assert.equal((await asUser(B, `delete from user_addresses returning id`)).length, 0);
  await fails(asUser(B, `insert into user_addresses (user_id, label, recipient_name, recipient_phone, province_code, ward_code, street)
    values ($1, 'X', 'An', '0912345678', '01', '00004', 'a')`, [A]), /permission denied/);
  assert.equal((await mine(A)).length, 1);
});

await check('tối đa 10 địa chỉ', async () => {
  for (let i = 0; i < 9; i++) await add(B, `B${i}`);
  await add(B, 'B9');
  await fails(add(B, 'B10'), /address book full/);
  assert.equal((await pg(`select count(*)::int n from user_addresses where user_id = $1`, [B]))[0].n, 10);
});

done();
