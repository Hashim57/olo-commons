-- Olo: Google Calendar connections for the iPhone and Mac apps (functions/olo-connect).
--
-- Run in the Supabase SQL editor of Olo's own project (qykgvrbpwylqnpncqvto, "Olo"), the project that holds
-- Olo's accounts, NOT the Commons project: people's Google tokens stay out of the open knowledge base. Kept
-- beside the function rather than in sql/, which is the Commons schema. Safe to run again: "create table if not
-- exists", "create index if not exists", and revokes and grants that repeat harmlessly.
--
-- Nothing here weakens SECURITY.md: both tables have RLS on and no policy at all, so anon and
-- authenticated can neither read nor write them; only service_role (the olo-connect function) touches
-- them. There is no RPC.
--
-- What is stored per connection: a hash of the helius-olo.io account id (never the id or the Olo email),
-- the Google account's email so the app can show which account is connected, the scopes Google granted,
-- the refresh token encrypted with AES-256-GCM (the key is the function secret CONNECT_TOKEN_KEY and never
-- reaches the database), why it stopped working if it did, and when it was made and last used. No access
-- token and no calendar event is ever stored. Disconnecting deletes the row and revokes the token at Google.

create table if not exists public.olo_google_connections (
  user_key      text primary key check (user_key ~ '^[0-9a-f]{64}$'),
  account       text not null check (length(account) <= 320),
  scopes        text[] not null default '{}',
  refresh_token text not null check (refresh_token like 'v1.%' and length(refresh_token) <= 4000),
  broken_reason text check (broken_reason is null or length(broken_reason) <= 200),
  created_at    timestamptz not null default now(),
  last_used_at  timestamptz
);
alter table public.olo_google_connections enable row level security;
revoke all on public.olo_google_connections from public, anon, authenticated;
grant select, insert, update, delete on public.olo_google_connections to service_role;

-- One row per call, for the per-account rate limit (120 an hour); the function deletes rows older than two days.
create table if not exists public.olo_connect_calls (
  user_key text not null check (user_key ~ '^[0-9a-f]{64}$'),
  at       timestamptz not null default now()
);
create index if not exists olo_connect_calls_user_at on public.olo_connect_calls (user_key, at desc);
alter table public.olo_connect_calls enable row level security;
revoke all on public.olo_connect_calls from public, anon, authenticated;
grant select, insert, delete on public.olo_connect_calls to service_role;
