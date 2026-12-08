import assert from 'node:assert/strict';

const host = process.env.FIRESTORE_EMULATOR_HOST;
assert.match(host ?? '', /^(?:localhost|127\.0\.0\.1|\[::1\]):\d+$/);
const project = 'demo-emotrack-care';
const database = `projects/${project}/databases/(default)`;
const endpoint = `http://${host}/v1/${database}/documents`;
const [patient, clinician, stranger] = ['patient-fixture', 'clinician-fixture', 'other-fixture'];

// The emulator accepts unsigned Authentication emulator tokens. These fixtures
// carry only synthetic identities and are kept inside the demo project.
function token(uid) {
  if (uid === 'owner') return 'owner';
  const encode = (object) => Buffer.from(JSON.stringify(object)).toString('base64url');
  const now = Math.floor(Date.now() / 1000);
  return `${encode({ alg: 'none', typ: 'JWT' })}.${encode({
    sub: uid,
    user_id: uid,
    aud: project,
    iss: `https://securetoken.google.com/${project}`,
    iat: now - 1,
    exp: now + 300,
    auth_time: now - 1,
    email: `${uid}@example.test`,
    email_verified: true,
    firebase: { sign_in_provider: 'password' },
  })}.`;
}

function value(input) {
  return typeof input === 'boolean' ? { booleanValue: input } : { stringValue: input };
}

function update(path, data, timestamps = [], patch = false) {
  const fields = Object.fromEntries(Object.entries(data).map(([key, item]) => [key, value(item)]));
  return {
    update: { name: `${database}/documents/${path}`, fields },
    ...(patch ? { updateMask: { fieldPaths: Object.keys(fields) } } : {}),
    ...(timestamps.length ? {
      updateTransforms: timestamps.map((fieldPath) => ({ fieldPath, setToServerValue: 'REQUEST_TIME' })),
    } : {}),
  };
}

async function check(label, uid, path, expected, method = 'GET', body) {
  const result = await fetch(`${endpoint}${path}`, {
    method,
    headers: { Authorization: `Bearer ${token(uid)}`, 'Content-Type': 'application/json' },
    body: body == null ? undefined : JSON.stringify(body),
  });
  const response = await result.text();
  assert.equal(result.status, expected, `${label}: ${response}`);
  console.log(`PASS ${label}`);
  return JSON.parse(response);
}

const commit = (label, uid, expected, ...writes) =>
  check(label, uid, ':commit', expected, 'POST', { writes });
const assignment = { clinicianUid: clinician, assignmentId: 'fixture-assignment-1' };
const consentPath = `careConsents/${patient}`;
const requestPath = `careRequests/${patient}`;
const requestWrite = (extra = {}) => update(requestPath, {
  ...assignment, status: 'pending', ...extra,
}, ['requestedAt']);

await commit('seed approved clinicians and assignment', 'owner', 200,
  update(`users/${patient}`, { name: 'Fixture' }),
  update(`users/${clinician}`, { name: 'Clinician fixture' }),
  update(`users/${stranger}`, { name: 'Other clinician fixture' }),
  update(`careClinicians/${clinician}`, { active: true }),
  update(`careClinicians/${stranger}`, { active: true }),
  update(`careAssignments/${patient}`, { ...assignment, clinicianLabel: 'Test clinician', active: true }));
await check('patient reads their assignment', patient, `/careAssignments/${patient}`, 200);
await check('other clinician cannot read assignment', stranger, `/careAssignments/${patient}`, 403);
await commit('patient cannot self-assign a different recipient', patient, 403,
  update(`careAssignments/${patient}`, { ...assignment, clinicianUid: stranger, active: true }));
await commit('no request before consent', patient, 403, requestWrite());
await commit('patient grants assignment-specific consent', patient, 200,
  update(consentPath, assignment, ['enabledAt']));
await commit('reject an extra transcript field', patient, 403, requestWrite({ transcript: 'synthetic text' }));
await commit('reject a changed or unassigned recipient', patient, 403, requestWrite({ clinicianUid: stranger }));
await commit('patient creates minimal request', patient, 200, requestWrite());
await commit('resubmitting a pending request cannot replace it', patient, 403, requestWrite());
const get = await check('assigned clinician can read incoming request', clinician, `/${requestPath}`, 200);
assert.deepEqual(Object.keys(get.fields).sort(), ['assignmentId', 'clinicianUid', 'requestedAt', 'status']);
await check('other clinician cannot read incoming request', stranger, `/${requestPath}`, 403);
await check('clinician inbox queries the assigned recipient only', clinician, ':runQuery', 200, 'POST', {
  structuredQuery: {
    from: [{ collectionId: 'careRequests' }],
    where: { fieldFilter: { field: { fieldPath: 'clinicianUid' }, op: 'EQUAL', value: value(clinician) } },
    orderBy: [
      { field: { fieldPath: 'status' }, direction: 'DESCENDING' },
      { field: { fieldPath: 'requestedAt' }, direction: 'DESCENDING' },
    ],
    limit: 40,
  },
});
await check('clinician cannot list all care requests', clinician, ':runQuery', 403, 'POST', {
  structuredQuery: { from: [{ collectionId: 'careRequests' }], limit: 40 },
});
const acknowledge = update(requestPath, { status: 'acknowledged' }, ['acknowledgedAt'], true);
await commit('patient cannot acknowledge their own request', patient, 403, acknowledge);
await commit('only assigned clinician acknowledges the request', clinician, 200, acknowledge);
await commit('acknowledged request has a cooldown', patient, 403, requestWrite());
await commit('admin revokes clinician access', 'owner', 200,
  update(`careClinicians/${clinician}`, { active: false }));
await check('revoked clinician loses access', clinician, `/${requestPath}`, 403);
await commit('patient revokes consent and withdraws request', patient, 200,
  { delete: `${database}/documents/${consentPath}` },
  { delete: `${database}/documents/${requestPath}` });
await commit('reapprove clinician to test the independent consent gate', 'owner', 200,
  update(`careClinicians/${clinician}`, { active: true }));
await commit('revoked consent blocks future writes', patient, 403, requestWrite());
await commit('patient re-enables consent and creates a fresh request', patient, 200,
  update(consentPath, assignment, ['enabledAt']));
await commit('patient sends a new request after withdrawal', patient, 200, requestWrite());
await commit('clinician removes their app profile', clinician, 200,
  { delete: `${database}/documents/users/${clinician}` });
await check('a deleted clinician profile denies access despite a valid token', clinician, `/${requestPath}`, 403);
