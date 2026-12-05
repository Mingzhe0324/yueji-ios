import { test } from 'node:test';
import assert from 'node:assert/strict';
import { handleReceipt, validDraft, validTransaction } from '../../supabase/functions/receipt-gemini/handler.mjs';

const payment = { merchant: 'Mall Parking', amount: '3.00', date: '2026-09-02', currency: 'MYR', kind: 'payment', description: 'Parking fee', completed: true };
test('transaction screenshots use dedicated schema and preserve review fields', async () => {
  const deps = harness({ result: { ...payment, accountNumber: 'private' } });
  const response = await handleReceipt(request({ image: '/9j/AAAA', mode: 'transaction' }), deps);
  assert.equal(response.status, 200);
  assert.deepEqual(await response.json(), payment);
  const payload = JSON.parse(deps.calls[2].options.body);
  assert.ok(payload.generationConfig.responseSchema.required.includes('completed'));
  assert.match(payload.contents[0].parts[0].text, /never wallet balance/);
});
test('transaction validation rejects impossible dates, zero amounts and malformed completion', async () => {
  for (const value of [{ ...payment, date: '2026-02-30' }, { ...payment, amount: '0.00' }, { ...payment, completed: 'true' }, { ...payment, kind: 'unknown' }, { ...payment, amount: '' }]) {
    assert.equal(validTransaction(value), false);
    assert.equal((await handleReceipt(request({ image: '/9j/AAAA', mode: 'transaction' }), harness({ result: value }))).status, 422);
  }
  assert.equal(validTransaction({ ...payment, kind: 'transfer' }), true);
  assert.equal(validTransaction({ ...payment, kind: 'unknown', completed: false, amount: '', currency: '' }), true);
});
test('screenshot mode honors quota and rejects unsupported modes before quota', async () => {
  const deps = harness({ quota: false });
  assert.equal((await handleReceipt(request({ image: '/9j/AAAA', mode: 'transaction' }), deps)).status, 429);
  assert.equal(deps.calls.length, 2);
  const invalid = harness();
  assert.equal((await handleReceipt(request({ image: '/9j/AAAA', mode: 'other' }), invalid)).status, 400);
  assert.equal(invalid.calls.length, 1);
});

const draft = { merchant: 'Cafe', date: '2026-10-30', currency: 'MYR', subtotal: '10.00', tax: '', service: '', discount: '', rounding: '', total: '10.00', items: [{ name: 'Rice', amount: '10.00' }] };
test('branch contact fields are bounded and old receipt payloads remain compatible', () => {
  assert.equal(validDraft(draft), true);
  assert.equal(validDraft({ ...draft, merchantAddress: '16 Jalan A', merchantPhone: '03-12345678' }), true);
  assert.equal(validDraft({ ...draft, merchantAddress: 'x'.repeat(1001) }), false);
  assert.equal(validDraft({ ...draft, merchantPhone: 'x'.repeat(81) }), false);
  assert.equal(validDraft({ ...draft, merchantPhone: 123 }), false);
});
test('returns branch contact fields for receipt review', async () => {
  const result = { ...draft, merchantAddress: '16 Jalan A', merchantPhone: '03-12345678' };
  const response = await handleReceipt(request(), harness({ result }));
  assert.equal(response.status, 200);
  assert.deepEqual(await response.json(), result);
});
const json = (body, status = 200) => new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } });
function request(body = { image: '/9j/AAAA' }, auth = 'Bearer test-user') {
  return new Request('https://example.test/functions/v1/receipt-gemini', { method: 'POST', headers: { 'Content-Type': 'application/json', Authorization: auth }, body: JSON.stringify(body) });
}
function harness({ userStatus = 200, quota = true, quotaStatus = 200, result = draft, finish = 'STOP', modelStatus = 200, env = {} } = {}) {
  const calls = [];
  return { calls, env: name => ({ SUPABASE_URL: 'https://example.test', SUPABASE_ANON_KEY: 'public', GEMINI_API_KEY: 'server-only', GEMINI_RECEIPT_MODEL: 'gemini-test', ...env })[name],
    fetch: async (url, options) => {
      calls.push({ url, options });
      if (url.endsWith('/auth/v1/user')) return json({ id: 'user-1' }, userStatus);
      if (url.endsWith('/claim_receipt_scan')) return json(quota, quotaStatus);
      return json({ candidates: [{ finishReason: finish, content: { parts: [{ text: JSON.stringify(result) }] } }] }, modelStatus);
    } };
}
test('requires authentication before any image processing or Gemini request', async () => {
  const deps = harness(); assert.equal((await handleReceipt(request({}, ''), deps)).status, 401); assert.equal(deps.calls.length, 0);
  const invalid = harness({ userStatus: 401 }); assert.equal((await handleReceipt(request(), invalid)).status, 401); assert.equal(invalid.calls.length, 1);
});
test('quota denial never calls Google', async () => {
  const deps = harness({ quota: false }); assert.equal((await handleReceipt(request(), deps)).status, 429); assert.equal(deps.calls.length, 2);
});
test('valid draft is returned without extra model properties', async () => {
  const deps = harness({ result: { ...draft, unwanted: 'private' } });
  const result = await handleReceipt(request(), deps);
  assert.equal(result.status, 200); assert.deepEqual(await result.json(), draft);
  assert.equal(deps.calls[2].options.headers['x-goog-api-key'], 'server-only');
  assert.equal(result.headers.get('Cache-Control'), 'no-store');
});
test('rejects malformed image before spending quota', async () => {
  for (const image of ['garbage', 'https://example.com/image.jpg', '/9j/' + 'A'.repeat(5_333_337)]) {
    const deps = harness(); assert.equal((await handleReceipt(request({ image }), deps)).status, 400); assert.equal(deps.calls.length, 1);
  }
});
test('a receipt with bare amounts and no RM printed is read as ringgit', async () => {
  assert.equal(validDraft({ ...draft, currency: '' }), true);
  const response = await handleReceipt(request(), harness({ result: { ...draft, currency: '' } }));
  assert.equal(response.status, 200);
  assert.deepEqual(await response.json(), draft);
});
test('a foreign receipt keeps its currency for the app to convert', async () => {
  const response = await handleReceipt(request(), harness({ result: { ...draft, currency: 'SGD' } }));
  assert.equal(response.status, 200);
  assert.equal((await response.json()).currency, 'SGD');
});
test('rejects unsupported currencies, invalid amounts and oversized item lists', async () => {
  for (const result of [{ ...draft, currency: 'XYZ' }, { ...draft, total: '-10.00' }, { ...draft, total: '10.001' }, { ...draft, items: Array(201).fill(draft.items[0]) }]) {
    assert.equal(validDraft(result), false);
    assert.equal((await handleReceipt(request(), harness({ result }))).status, 422);
  }
});
test('does not accept truncated output or leak upstream errors', async () => {
  assert.equal((await handleReceipt(request(), harness({ finish: 'MAX_TOKENS' }))).status, 422);
  assert.equal((await handleReceipt(request(), harness({ modelStatus: 500 }))).status, 502);
});

test('distinguishes missing configuration from unavailable quota storage without calling Google', async () => {
  for (const env of [{ GEMINI_API_KEY: '' }, { GEMINI_RECEIPT_MODEL: '' }, { GEMINI_RECEIPT_MODEL: 'models/gemini-test' }]) {
    const deps = harness({ env });
    const response = await handleReceipt(request(), deps);
    assert.equal(response.status, 503);
    assert.deepEqual(await response.json(), { error: 'not_configured' });
    assert.equal(deps.calls.length, 0);
  }
  const deps = harness({ quotaStatus: 404 });
  const response = await handleReceipt(request(), deps);
  assert.equal(response.status, 503);
  assert.deepEqual(await response.json(), { error: 'quota_unavailable' });
  assert.equal(deps.calls.length, 2);
});

test('reports safe actionable upstream errors without exposing response content', async () => {
  for (const [modelStatus, error] of [[400, 'model_request_rejected'], [401, 'model_access_denied'],
    [403, 'model_access_denied'], [404, 'model_unavailable'], [429, 'model_rate_limit'], [500, 'recognition_failed']]) {
    const response = await handleReceipt(request(), harness({ modelStatus, result: { secret: 'must not be returned' } }));
    assert.equal(response.status, modelStatus === 429 ? 429 : 502);
    assert.deepEqual(await response.json(), { error });
  }
});
