// deno test tests/
import { assert, assertEquals } from './_assert.ts';
import { accountFrom, authUrl, profileEmail, redirectFor, b64url, emailFromIdToken, eventsFrom, fromB64url, keyBytes, open, readState, safeReturnTo, seal, signState, userKey, window, withOutcome } from '../functions/olo-connect/google.ts';

const KEY = new Uint8Array(32).map((_, i) => i + 1);

Deno.test('the consent page asks for the calendar read only, offline, and nothing else', () => {
  const u = new URL(authUrl('cid.apps.googleusercontent.com', 'https://x.supabase.co/functions/v1/olo-connect/callback', 'S'));
  assertEquals(u.origin + u.pathname, 'https://accounts.google.com/o/oauth2/v2/auth');
  assertEquals(u.searchParams.get('scope'), 'openid email https://www.googleapis.com/auth/calendar.readonly');
  assertEquals(u.searchParams.get('access_type'), 'offline');
  assertEquals(u.searchParams.get('state'), 'S');
  assert(!u.toString().includes('gmail'));
});

Deno.test('the browser goes back only to the app or helius-olo.io', () => {
  assertEquals(safeReturnTo('olo://connected'), 'olo://connected');
  assertEquals(safeReturnTo('https://helius-olo.io/settings/connectors'), 'https://helius-olo.io/settings/connectors');
  assertEquals(safeReturnTo('https://evil.example/steal'), 'olo://connected');
  assertEquals(safeReturnTo('https://helius-olo.io.evil.example/'), 'olo://connected');
  assertEquals(safeReturnTo('https://helius-olo.io//evil.example'), 'olo://connected');
  assertEquals(safeReturnTo('javascript:alert(1)'), 'olo://connected');
  assertEquals(safeReturnTo(undefined), 'olo://connected');
  assertEquals(withOutcome('olo://connected', 'ok'), 'olo://connected?google=connected');
  assertEquals(withOutcome('olo://connected', 'declined at Google'), 'olo://connected?google=failed&reason=declined%20at%20Google');
});

Deno.test('a signed state comes back as it went, and a forged, swapped or expired one does not', async () => {
  const s = { u: 'a'.repeat(64), r: 'olo://connected', e: Date.now() + 60e3, n: 'n1' };
  const raw = await signState(KEY, s);
  assertEquals(await readState(KEY, raw), s);
  const [body, sig] = raw.split('.');
  const other = b64url(new TextEncoder().encode(JSON.stringify({ ...s, u: 'b'.repeat(64) })));
  assertEquals(await readState(KEY, `${other}.${sig}`), null);
  assertEquals(await readState(KEY, `${body}.${sig.slice(0, -2)}xx`), null);
  assertEquals(await readState(new Uint8Array(32), raw), null);
  assertEquals(await readState(KEY, await signState(KEY, { ...s, e: Date.now() - 1 })), null);
  assertEquals(await readState(KEY, null), null);
  // A return address inside a valid state is still checked.
  assertEquals((await readState(KEY, await signState(KEY, { ...s, r: 'https://evil.example/' })))?.r, 'olo://connected');
});

Deno.test('the refresh token is sealed with a fresh nonce and opens only with the same key', async () => {
  const a = await seal(KEY, '1//refresh-token'), b = await seal(KEY, '1//refresh-token');
  assert(a.startsWith('v1.') && a !== b, 'a fresh nonce each time');
  assert(!a.includes('refresh-token'));
  assertEquals(await open(KEY, a), '1//refresh-token');
  assertEquals(await open(new Uint8Array(32), a), null);
  assertEquals(await open(KEY, a.slice(0, -4) + 'AAAA'), null);
  assertEquals(await open(KEY, 'plain'), null);
});

Deno.test('keys are 32 bytes of base64 or nothing', () => {
  assertEquals(keyBytes(btoa(String.fromCharCode(...KEY)))?.length, 32);
  assertEquals(keyBytes(b64url(KEY))?.length, 32);
  assertEquals(keyBytes('short'), null);
  assertEquals(keyBytes(undefined), null);
  assertEquals(fromB64url(b64url(KEY)).join(','), KEY.join(','));
});

Deno.test('the account comes from auth.me in either shape, and a connection is stored under a hash', async () => {
  assertEquals(accountFrom({ result: { data: { json: { id: 'u_1', email: 'h@example.com' } } } }), { id: 'u_1', email: 'h@example.com' });
  assertEquals(accountFrom({ result: { data: { json: { user: { id: 42, email: null } } } } }), { id: '42', email: null });
  assertEquals(accountFrom({ result: { data: { json: null } } }), null);
  assertEquals(accountFrom({ error: { message: 'UNAUTHORIZED' } }), null);
  const k = await userKey('u_1');
  assert(/^[0-9a-f]{64}$/.test(k) && !k.includes('u_1'));
  assertEquals(k, await userKey('u_1'));
});

Deno.test('the Google email is read from the id_token', () => {
  const tok = 'h.' + b64url(new TextEncoder().encode(JSON.stringify({ email: 'person@gmail.com' }))) + '.s';
  assertEquals(emailFromIdToken(tok), 'person@gmail.com');
  assertEquals(emailFromIdToken('nope'), null);
  assertEquals(emailFromIdToken(undefined), null);
});

Deno.test('the window is at most eight days, near now', () => {
  const now = Date.parse('2026-12-10T09:00:00Z');
  assertEquals(window('2026-12-10T00:00:00Z', '2026-12-18T00:00:00Z', now), { from: '2026-12-10T00:00:00.000Z', to: '2026-12-18T00:00:00.000Z' });
  assertEquals(window('2026-12-10T00:00:00Z', '2026-12-19T00:00:01Z', now), null);
  assertEquals(window('2026-12-11T00:00:00Z', '2026-12-10T00:00:00Z', now), null);
  assertEquals(window('2030-01-01T00:00:00Z', '2030-01-02T00:00:00Z', now), null);
  assertEquals(window('soon', 'later', now), null);
});

Deno.test('events become times and titles; cancelled and declined ones are left out', () => {
  const items = [
    { summary: 'Standup', status: 'confirmed', start: { dateTime: '2026-12-10T09:00:00Z' }, end: { dateTime: '2026-12-10T09:15:00Z' }, description: 'secret notes', location: 'Room 1' },
    { summary: 'Birthday', start: { date: '2026-12-10' }, end: { date: '2026-12-11' } },
    { summary: 'Moved', status: 'cancelled', start: { dateTime: '2026-12-10T10:00:00Z' }, end: { dateTime: '2026-12-10T11:00:00Z' } },
    { summary: 'Declined call', start: { dateTime: '2026-12-10T12:00:00Z' }, end: { dateTime: '2026-12-10T13:00:00Z' }, attendees: [{ self: true, responseStatus: 'declined' }] },
    { start: { dateTime: '2026-12-10T14:00:00Z' }, end: { dateTime: '2026-12-10T15:00:00Z' } },
    { summary: 'Broken' },
  ];
  assertEquals(eventsFrom(items), [
    { title: 'Standup', start: '2026-12-10T09:00:00Z', end: '2026-12-10T09:15:00Z', allDay: false },
    { title: 'Birthday', start: '2026-12-10', end: '2026-12-11', allDay: true },
    { title: 'Busy', start: '2026-12-10T14:00:00Z', end: '2026-12-10T15:00:00Z', allDay: false },
  ]);
});

Deno.test('the email comes from auth.profile when auth.me has none', () => {
  assertEquals(profileEmail({ result: { data: { json: { email: 'person@example.com' } } } }), 'person@example.com');
  assertEquals(profileEmail({ result: { data: { json: { email: null } } } }), null);
  assertEquals(profileEmail({ error: { message: 'UNAUTHORIZED' } }), null);
});

Deno.test('Google returns to helius-olo.io when configured, and to the function otherwise', () => {
  const sb = 'https://qykgvrbpwylqnpncqvto.supabase.co';
  assertEquals(redirectFor(sb, 'https://helius-olo.io/api/connect/google/callback'), 'https://helius-olo.io/api/connect/google/callback');
  assertEquals(redirectFor(sb + '/', undefined), sb + '/functions/v1/olo-connect/callback');
  assertEquals(redirectFor(sb, 'https://evil.example/callback'), sb + '/functions/v1/olo-connect/callback');
  assertEquals(redirectFor(sb, 'http://helius-olo.io/api/connect/google/callback'), sb + '/functions/v1/olo-connect/callback');
  assertEquals(redirectFor(sb, 'https://helius-olo.io/cb?x=1'), sb + '/functions/v1/olo-connect/callback');
});
