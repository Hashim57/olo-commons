// The pure parts of olo-connect: the Google consent address, the signed state that carries who asked
// through Google and back, the encryption of the stored refresh token, and the reduction of Google
// Calendar events to times and titles. No network and no storage here, so every rule can be tested
// with `deno test tests/` (tests/connect_test.ts).

/** Read only, and only the calendar: no Gmail, no contacts, no write access. */
export const SCOPES = ['openid', 'email', 'https://www.googleapis.com/auth/calendar.readonly'];

/** Where the browser may be sent back to after Google: the apps' own link, or helius-olo.io. */
export function safeReturnTo(raw: unknown): string {
  const s = typeof raw === 'string' ? raw.trim() : '';
  if (s === 'olo://connected') return s;
  if (/^https:\/\/(www\.)?helius-olo\.io\/[\w\-./?=&%]*$/.test(s) && !s.includes('//', 8)) return s;
  return 'olo://connected';
}

/** Where Google sends the browser back: CONNECT_REDIRECT_URI when it is an https address on helius-olo.io (a
 *  proxy to this function on a domain we own, which Google's verification requires), else the function's own
 *  callback on Supabase. Anything else in the secret is ignored rather than trusted. */
export function redirectFor(supabaseUrl: string, configured: string | undefined): string {
  const own = `${supabaseUrl.replace(/\/+$/, '')}/functions/v1/olo-connect/callback`;
  const c = (configured || '').trim();
  return /^https:\/\/(www\.)?helius-olo\.io\/[\w\-./]+$/.test(c) ? c : own;
}

/** The return address with the outcome added, so the app can say what happened. */
export function withOutcome(returnTo: string, outcome: 'ok' | string): string {
  const sep = returnTo.includes('?') ? '&' : '?';
  return outcome === 'ok' ? `${returnTo}${sep}google=connected` : `${returnTo}${sep}google=failed&reason=${encodeURIComponent(outcome.slice(0, 60))}`;
}

export function authUrl(clientId: string, redirectUri: string, state: string): string {
  const p = new URLSearchParams({
    client_id: clientId, redirect_uri: redirectUri, response_type: 'code', scope: SCOPES.join(' '),
    access_type: 'offline', prompt: 'consent', include_granted_scopes: 'true', state,
  });
  return `https://accounts.google.com/o/oauth2/v2/auth?${p.toString()}`;
}

// ---------------------------------------------------------------------------------------------------
// Bytes and base64url
// ---------------------------------------------------------------------------------------------------

export function b64url(bytes: Uint8Array): string {
  let s = '';
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

export function fromB64url(s: string): Uint8Array {
  const pad = s.replace(/-/g, '+').replace(/_/g, '/') + '==='.slice((s.length + 3) % 4);
  const bin = atob(pad);
  return Uint8Array.from(bin, (c) => c.charCodeAt(0));
}

/** A 32-byte key from a secret written as base64 (standard or url-safe). Anything else is refused. */
export function keyBytes(secret: string | undefined): Uint8Array | null {
  if (!secret) return null;
  try {
    const k = fromB64url(secret.trim().replace(/=+$/, ''));
    return k.length === 32 ? k : null;
  } catch { return null; }
}

export async function sha256Hex(s: string): Promise<string> {
  const b = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(s));
  return Array.from(new Uint8Array(b)).map((x) => x.toString(16).padStart(2, '0')).join('');
}

/** The key a connection is stored under: a hash of the helius-olo.io account id, never the id or email. */
export function userKey(accountId: string): Promise<string> {
  return sha256Hex('helius-olo-account|' + accountId);
}

// ---------------------------------------------------------------------------------------------------
// The state: who asked, where to go back, and until when, signed so nobody can forge or swap it
// ---------------------------------------------------------------------------------------------------

export type State = { u: string; r: string; e: number; n: string };

async function hmac(key: Uint8Array, data: string): Promise<Uint8Array> {
  const k = await crypto.subtle.importKey('raw', new Uint8Array(key), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  return new Uint8Array(await crypto.subtle.sign('HMAC', k, new TextEncoder().encode(data)));
}

export async function signState(key: Uint8Array, state: State): Promise<string> {
  const body = b64url(new TextEncoder().encode(JSON.stringify(state)));
  return `${body}.${b64url(await hmac(key, body))}`;
}

/** The state when the signature holds and it has not expired; null otherwise. */
export async function readState(key: Uint8Array, raw: string | null, nowMs = Date.now()): Promise<State | null> {
  if (!raw || raw.length > 2000) return null;
  const [body, sig] = raw.split('.');
  if (!body || !sig) return null;
  const want = b64url(await hmac(key, body));
  // Constant-time comparison of the two signatures.
  if (want.length !== sig.length) return null;
  let diff = 0;
  for (let i = 0; i < want.length; i++) diff |= want.charCodeAt(i) ^ sig.charCodeAt(i);
  if (diff !== 0) return null;
  try {
    const s = JSON.parse(new TextDecoder().decode(fromB64url(body)));
    if (typeof s?.u !== 'string' || typeof s?.r !== 'string' || typeof s?.e !== 'number' || s.e < nowMs) return null;
    return { u: s.u, r: safeReturnTo(s.r), e: s.e, n: String(s.n || '') };
  } catch { return null; }
}

// ---------------------------------------------------------------------------------------------------
// The refresh token at rest: AES-256-GCM, a fresh 12-byte nonce each time, stored as "v1.<nonce>.<data>"
// ---------------------------------------------------------------------------------------------------

async function aesKey(key: Uint8Array) {
  return await crypto.subtle.importKey('raw', new Uint8Array(key), { name: 'AES-GCM' }, false, ['encrypt', 'decrypt']);
}

export async function seal(key: Uint8Array, plain: string): Promise<string> {
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const data = new Uint8Array(await crypto.subtle.encrypt({ name: 'AES-GCM', iv }, await aesKey(key), new TextEncoder().encode(plain)));
  return `v1.${b64url(iv)}.${b64url(data)}`;
}

export async function open(key: Uint8Array, sealed: string): Promise<string | null> {
  const [v, iv, data] = String(sealed || '').split('.');
  if (v !== 'v1' || !iv || !data) return null;
  try {
    const plain = await crypto.subtle.decrypt({ name: 'AES-GCM', iv: new Uint8Array(fromB64url(iv)) }, await aesKey(key), new Uint8Array(fromB64url(data)));
    return new TextDecoder().decode(plain);
  } catch { return null; }
}

// ---------------------------------------------------------------------------------------------------
// Who is asking: helius-olo.io's auth.me, read from its tRPC envelope
// ---------------------------------------------------------------------------------------------------

/** The account id and email from auth.me's response ({result:{data:{json:{id,email}}}} or a nested user). */
export function accountFrom(body: unknown): { id: string; email: string | null } | null {
  // deno-lint-ignore no-explicit-any
  const b: any = body;
  const json = b?.result?.data?.json ?? b?.result?.data ?? null;
  const user = json?.user && typeof json.user === 'object' ? json.user : json;
  const id = user?.id;
  if ((typeof id !== 'string' && typeof id !== 'number') || String(id).length === 0) return null;
  const email = typeof user?.email === 'string' && user.email.includes('@') ? user.email : null;
  return { id: String(id), email };
}

/** The email from auth.profile's response ({result:{data:{json:{email}}}}). helius-olo.io's auth.me carries
 *  the session's user, whose email is null for an account signed in by code; the email lives on the profile
 *  (10 December 2026: a signed-in account was told to sign in with its email first). */
export function profileEmail(body: unknown): string | null {
  // deno-lint-ignore no-explicit-any
  const b: any = body;
  const json = b?.result?.data?.json ?? b?.result?.data ?? null;
  const email = json?.email;
  return typeof email === 'string' && email.includes('@') ? email : null;
}

/** The Google account's email from the id_token the token endpoint returned (read, not verified: it came
 *  straight from Google over TLS, which OpenID Connect allows for the code flow's own token response). */
export function emailFromIdToken(idToken: unknown): string | null {
  if (typeof idToken !== 'string') return null;
  const part = idToken.split('.')[1];
  if (!part) return null;
  try {
    const p = JSON.parse(new TextDecoder().decode(fromB64url(part)));
    return typeof p?.email === 'string' ? p.email : null;
  } catch { return null; }
}

// ---------------------------------------------------------------------------------------------------
// Events: times and titles only
// ---------------------------------------------------------------------------------------------------

export type DayEvent = { title: string; start: string; end: string; allDay: boolean };

/** The window asked for, kept to at most eight days so a request never pulls a whole calendar. */
export function window(fromRaw: unknown, toRaw: unknown, nowMs = Date.now()): { from: string; to: string } | null {
  const from = Date.parse(String(fromRaw || ''));
  const to = Date.parse(String(toRaw || ''));
  if (!Number.isFinite(from) || !Number.isFinite(to) || to <= from) return null;
  if (to - from > 8 * 86400e3) return null;
  if (Math.abs(from - nowMs) > 400 * 86400e3) return null;
  return { from: new Date(from).toISOString(), to: new Date(to).toISOString() };
}

/** Google Calendar items -> times and titles. Cancelled events and events you declined are left out;
 *  descriptions, places, attendees and links are never read (the request asks only for these fields). */
// deno-lint-ignore no-explicit-any
export function eventsFrom(items: any[], calendarName?: string): DayEvent[] {
  const out: DayEvent[] = [];
  for (const it of items || []) {
    if (!it || it.status === 'cancelled') continue;
    // deno-lint-ignore no-explicit-any
    if (Array.isArray(it.attendees) && it.attendees.some((a: any) => a?.self && a?.responseStatus === 'declined')) continue;
    const allDay = !!it.start?.date && !it.start?.dateTime;
    const start = allDay ? it.start.date : it.start?.dateTime;
    const end = allDay ? (it.end?.date || it.start.date) : it.end?.dateTime;
    if (typeof start !== 'string' || typeof end !== 'string') continue;
    const title = String(it.summary || '').replace(/\s+/g, ' ').trim().slice(0, 200) || 'Busy';
    out.push({ title: calendarName && title === 'Busy' ? `Busy (${calendarName.slice(0, 40)})` : title, start, end, allDay });
  }
  return out;
}
