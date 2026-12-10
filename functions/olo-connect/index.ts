// supabase/functions/olo-connect/index.ts
//
// Google Calendar for Olo's apps, read only. A person signed in to Olo connects their Google account once;
// after that, when they ask about their day, the iPhone or Mac app asks this function for that day's
// events (times and titles only) and sends them with the question, the same way it sends the calendar
// on the device. Nothing is read until a question calls for it, and the question says it was used.
//
//   GET  /functions/v1/olo-connect/status      -> { available, googleConfigured, connections: [...] }
//   POST /functions/v1/olo-connect/start       { "returnTo": "olo://connected" } -> { "url": "<Google consent page>" }
//   GET  /functions/v1/olo-connect/callback    (Google sends the browser here) -> 302 to returnTo
//   POST /functions/v1/olo-connect/events      { "from": ISO, "to": ISO } (at most 8 days) -> { "events": [...] }
//   POST /functions/v1/olo-connect/disconnect  -> { "ok": true }   (revoked at Google, row deleted)
//
// Who is asking: every call but the callback carries the person's helius-olo.io session as
// "Authorization: Bearer <token>", and this function asks helius-olo.io's auth.me who that is. Only a
// signed-in account (one with an email) may connect. The connection is stored under a hash of the account
// id (google.ts userKey), never the id or the Olo email.
//
// Runs on Olo's own Supabase project (qykgvrbpwylqnpncqvto), not the Commons one; deployed by hand, not by
// the Commons deploy workflow.
//
// What is stored (setup.sql beside this file, table olo_google_connections, RLS on with no policy, service_role only): that
// hash, the Google account's email (to show which account is connected), the granted scopes, the refresh
// token encrypted with AES-256-GCM under CONNECT_TOKEN_KEY, and when it was made and last used. Never an
// access token, never an event. Calls are counted per account for the rate limit (olo_connect_calls,
// deleted after two days).
//
// Secrets (supabase secrets set ...): GOOGLE_CLIENT_ID, GOOGLE_CLIENT_SECRET, CONNECT_TOKEN_KEY and
// CONNECT_STATE_KEY (each 32 random bytes as base64: openssl rand -base64 32). Optional: OLO_ACCOUNT_URL
// (default https://helius-olo.io) and CONNECT_REDIRECT_URI (https://helius-olo.io/api/connect/google/callback,
// which helius-olo.io's netlify.toml proxies to this function, so Google returns to a domain we own). Without the Google secrets, status says googleConfigured: false.
// Deploy: supabase functions deploy olo-connect --no-verify-jwt --project-ref qykgvrbpwylqnpncqvto
// (--no-verify-jwt: the function checks the helius-olo.io session itself).

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { accountFrom, authUrl, profileEmail, redirectFor, emailFromIdToken, eventsFrom, keyBytes, open, readState, safeReturnTo, seal, signState, SCOPES, userKey, window, withOutcome, type DayEvent } from './google.ts';

const ALLOWED_ORIGINS = ['https://helius-olo.io', 'https://www.helius-olo.io', 'https://heliusnetwork.app'];
const PER_HOUR = 120;
const STATE_MINUTES = 10;

function headers(origin: string | null) {
  return {
    'Access-Control-Allow-Origin': origin && ALLOWED_ORIGINS.includes(origin) ? origin : ALLOWED_ORIGINS[0],
    'Access-Control-Allow-Headers': 'Content-Type, authorization', 'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
    'Vary': 'Origin', 'Content-Type': 'application/json', 'Cache-Control': 'no-store',
  };
}

Deno.serve(async (req) => {
  const H = headers(req.headers.get('origin'));
  const reply = (body: unknown, status = 200, extra: Record<string, string> = {}) => new Response(JSON.stringify(body), { status, headers: { ...H, ...extra } });
  if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers: H });

  const url = new URL(req.url);
  const route = url.pathname.replace(/\/+$/, '').split('/').pop() || '';
  const supabaseUrl = Deno.env.get('SUPABASE_URL')!;
  const sb = createClient(supabaseUrl, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, { auth: { persistSession: false } });
  const clientId = Deno.env.get('GOOGLE_CLIENT_ID') || '', clientSecret = Deno.env.get('GOOGLE_CLIENT_SECRET') || '';
  const tokenKey = keyBytes(Deno.env.get('CONNECT_TOKEN_KEY')), stateKey = keyBytes(Deno.env.get('CONNECT_STATE_KEY'));
  const googleConfigured = !!(clientId && clientSecret && tokenKey && stateKey);
  // Optional CONNECT_REDIRECT_URI: https://helius-olo.io/api/connect/google/callback, proxied here by Netlify.
  const redirectUri = redirectFor(supabaseUrl, Deno.env.get('CONNECT_REDIRECT_URI'));

  // -------------------------------------------------------------------------------------------------
  // Google sends the browser back here. No Olo session: the signed state says who started it.
  // -------------------------------------------------------------------------------------------------
  if (route === 'callback' && req.method === 'GET') {
    const back = (to: string, outcome: string) => new Response(null, { status: 302, headers: { Location: withOutcome(to, outcome), 'Cache-Control': 'no-store' } });
    if (!googleConfigured) return back('olo://connected', 'not configured');
    const state = await readState(stateKey!, url.searchParams.get('state'));
    if (!state) return back('olo://connected', 'expired, try again');
    if (url.searchParams.get('error')) return back(state.r, 'declined at Google');
    const code = url.searchParams.get('code');
    if (!code || code.length > 2000) return back(state.r, 'no code');
    const tr = await fetch('https://oauth2.googleapis.com/token', {
      method: 'POST', headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams({ code, client_id: clientId, client_secret: clientSecret, redirect_uri: redirectUri, grant_type: 'authorization_code' }),
    }).catch(() => null);
    const tok = tr && tr.ok ? await tr.json().catch(() => null) : null;
    if (!tok?.refresh_token) return back(state.r, 'Google sent no lasting access');
    const granted = String(tok.scope || '').split(/\s+/).filter(Boolean);
    if (!granted.includes('https://www.googleapis.com/auth/calendar.readonly')) return back(state.r, 'calendar access was not ticked');
    const { error } = await sb.from('olo_google_connections').upsert({
      user_key: state.u, account: emailFromIdToken(tok.id_token) || 'Google account', scopes: granted,
      refresh_token: await seal(tokenKey!, tok.refresh_token), broken_reason: null, created_at: new Date().toISOString(), last_used_at: null,
    }, { onConflict: 'user_key' });
    if (error) return back(state.r, /relation|does not exist/i.test(error.message) ? 'run setup.sql' : 'could not save');
    return back(state.r, 'ok');
  }

  // -------------------------------------------------------------------------------------------------
  // Everything else: a signed-in Olo account.
  // -------------------------------------------------------------------------------------------------
  const token = (req.headers.get('authorization') || '').replace(/^Bearer\s+/i, '').trim();
  if (!token || token.length > 4000) return reply({ error: 'sign_in_required', message: 'Sign in to Olo first.' }, 401);
  const accountBase = (Deno.env.get('OLO_ACCOUNT_URL') || 'https://helius-olo.io').replace(/\/+$/, '');
  const me = await fetch(`${accountBase}/api/trpc/auth.me`, { headers: { Authorization: `Bearer ${token}`, Accept: 'application/json' } }).catch(() => null);
  const account = me && me.ok ? accountFrom(await me.json().catch(() => null)) : null;
  if (!account) return reply({ error: 'sign_in_required', message: 'Your Olo session could not be checked. Sign in again.' }, 401);
  // auth.me gives the session's user, whose email is null for an account signed in by code; the profile has it.
  if (!account.email) {
    const prof = await fetch(`${accountBase}/api/trpc/auth.profile`, { headers: { Authorization: `Bearer ${token}`, Accept: 'application/json' } }).catch(() => null);
    if (prof && prof.ok) account.email = profileEmail(await prof.json().catch(() => null));
  }
  const key = await userKey(account.id);

  // Rate limit per account, whatever the route.
  const since = new Date(Date.now() - 3600e3).toISOString();
  const counted = await sb.from('olo_connect_calls').select('user_key', { count: 'exact', head: true }).eq('user_key', key).gt('at', since);
  const tableReady = !counted.error;
  if (tableReady && (counted.count || 0) >= PER_HOUR) return reply({ error: 'rate_limited', retry_after_seconds: 600 }, 429, { 'Retry-After': '600' });
  if (tableReady) {
    await sb.from('olo_connect_calls').insert({ user_key: key });
    if (Math.random() < 0.02) await sb.from('olo_connect_calls').delete().lt('at', new Date(Date.now() - 2 * 864e5).toISOString());
  }

  const row = async () => (await sb.from('olo_google_connections').select('account, scopes, refresh_token, broken_reason, created_at, last_used_at').eq('user_key', key).maybeSingle()).data;

  if (route === 'status' && req.method === 'GET') {
    if (!tableReady) return reply({ available: false, googleConfigured, connections: [] });
    const r = await row();
    const connections = r ? [{ provider: 'google', account: r.account, scopes: r.scopes || [], brokenReason: r.broken_reason, lastUsedAt: r.last_used_at, createdAt: r.created_at }] : [];
    return reply({ available: true, googleConfigured, connections });
  }

  if (route === 'start' && req.method === 'POST') {
    if (!googleConfigured) return reply({ error: 'not_configured', message: 'Google is not set up on this server yet.' }, 503);
    if (!tableReady) return reply({ error: 'not_available', message: 'Connectors need setup.sql on this server.' }, 503);
    if (!account.email) return reply({ error: 'sign_in_required', message: 'Sign in with your email first, so the connection is tied to your account.' }, 403);
    const body = await req.json().catch(() => ({}));
    const state = await signState(stateKey!, { u: key, r: safeReturnTo(body?.returnTo), e: Date.now() + STATE_MINUTES * 60e3, n: crypto.randomUUID() });
    return reply({ url: authUrl(clientId, redirectUri, state), scopes: SCOPES });
  }

  if (route === 'events' && req.method === 'POST') {
    if (!googleConfigured || !tableReady) return reply({ events: [], connected: false });
    const body = await req.json().catch(() => ({}));
    const win = window(body?.from, body?.to);
    if (!win) return reply({ error: 'bad_window', message: 'Give from and to as ISO times, at most 8 days apart.' }, 400);
    const r = await row();
    if (!r) return reply({ events: [], connected: false });
    if (r.broken_reason) return reply({ events: [], connected: true, brokenReason: r.broken_reason });
    const refresh = await open(tokenKey!, r.refresh_token);
    if (!refresh) return reply({ events: [], connected: true, brokenReason: 'stored access could not be read; reconnect' });
    const tr = await fetch('https://oauth2.googleapis.com/token', {
      method: 'POST', headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams({ client_id: clientId, client_secret: clientSecret, refresh_token: refresh, grant_type: 'refresh_token' }),
    }).catch(() => null);
    const tok = tr ? await tr.json().catch(() => null) : null;
    if (!tr || !tr.ok || !tok?.access_token) {
      if (tok?.error === 'invalid_grant') {
        const why = 'Google access was removed or expired';
        await sb.from('olo_google_connections').update({ broken_reason: why }).eq('user_key', key);
        return reply({ events: [], connected: true, brokenReason: why });
      }
      return reply({ error: 'google_unavailable', message: 'Google did not answer. Try again in a moment.' }, 502);
    }
    const auth = { Authorization: `Bearer ${tok.access_token}` };
    // The calendars shown in Google Calendar (at most 10), then each one's events in the window.
    const list = await fetch('https://www.googleapis.com/calendar/v3/users/me/calendarList?minAccessRole=reader&fields=items(id,summary,selected,primary)', { headers: auth }).then((x) => x.ok ? x.json() : null).catch(() => null);
    // deno-lint-ignore no-explicit-any
    const cals: any[] = ((list?.items || []) as any[]).filter((c) => c.primary || c.selected).slice(0, 10);
    if (!cals.length) cals.push({ id: 'primary' });
    const fields = 'items(summary,status,start,end,attendees(self,responseStatus))';
    const lists = await Promise.all(cals.map(async (c) => {
      const p = new URLSearchParams({ timeMin: win.from, timeMax: win.to, singleEvents: 'true', orderBy: 'startTime', maxResults: '250', fields });
      const res = await fetch(`https://www.googleapis.com/calendar/v3/calendars/${encodeURIComponent(c.id)}/events?${p}`, { headers: auth }).catch(() => null);
      return res && res.ok ? eventsFrom((await res.json().catch(() => ({})))?.items || []) : [];
    }));
    const events: DayEvent[] = lists.flat().slice(0, 500);
    await sb.from('olo_google_connections').update({ last_used_at: new Date().toISOString() }).eq('user_key', key);
    return reply({ events, connected: true, account: r.account });
  }

  if (route === 'disconnect' && req.method === 'POST') {
    if (!tableReady) return reply({ ok: true });
    const r = await row();
    if (r && tokenKey) {
      const refresh = await open(tokenKey, r.refresh_token);
      if (refresh) await fetch('https://oauth2.googleapis.com/revoke', { method: 'POST', headers: { 'Content-Type': 'application/x-www-form-urlencoded' }, body: new URLSearchParams({ token: refresh }) }).catch(() => null);
    }
    await sb.from('olo_google_connections').delete().eq('user_key', key);
    return reply({ ok: true });
  }

  return reply({ error: 'not_found', message: 'Use status, start, events or disconnect.' }, 404);
});
