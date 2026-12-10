# Google Calendar for Olo (functions/olo-connect)

Olo's iPhone and Mac apps read Google Calendar, read only, through `functions/olo-connect` on **Olo's own
Supabase project, qykgvrbpwylqnpncqvto** (the "Olo" project, which holds Olo's accounts), not the Commons
project bfldflbkebyapfagsxnr: people's Google tokens stay out of the open knowledge base. It replaces
helius-olo.io's `connectors.*`, which answered "This server has no database for connectors" on
10 December 2026. The Commons deploy workflow never deploys this function; it is deployed by hand.

## How it works

1. Settings, Connectors, Connect Google: the app calls `POST /olo-connect/start` with the person's
   helius-olo.io session. The function asks helius-olo.io `auth.me` who that is (only a signed-in account
   with an email may connect), signs a state (the account hash, where to return, ten minutes) with
   `CONNECT_STATE_KEY`, and returns Google's consent page for `openid email calendar.readonly`.
2. Google sends the browser to `/olo-connect/callback`. The function checks the state, exchanges the code,
   refuses a grant without `calendar.readonly`, encrypts the refresh token with AES-256-GCM under
   `CONNECT_TOKEN_KEY`, stores it in `olo_google_connections` (`functions/olo-connect/setup.sql`) and sends
   the browser to `olo://connected?google=connected`.
3. A question about the asker's own day (OloKit `DayQuestion`): the app calls `POST /olo-connect/events`
   for the next eight days (four seconds at most), merges the events with the device's calendar
   (`DayPlan.merge`, so a Google account already added to Calendar is not counted twice) and sends the
   day's times and titles with the question. The function asks Google only for `summary`, `start`, `end`,
   `status` and the person's own reply (to drop declined events), from the calendars shown in Google
   Calendar (at most ten). Nothing about events is stored.
4. Disconnect revokes the token at Google and deletes the row.

## Set up (Hashim, once)

### 1. Google Cloud: a **Web application** client

The exchange happens on the server, so the client must be of type **Web application**, which comes with a
client secret. An **iOS** client (the kind that downloads as a `.plist` with `REVERSED_CLIENT_ID`) has no
secret and cannot use a web redirect address, so it does not work here; you can leave it or delete it.

1. console.cloud.google.com, your project. APIs and Services, Library: **Google Calendar API** enabled.
2. Google Auth Platform, Branding: app name Olo; support email; home page https://helius-olo.io; privacy
   policy https://helius-olo.io/privacy (publish `docs/OLO_PRIVACY_POLICY.md` there first); terms
   https://helius-olo.io/terms; authorised domains `helius-olo.io` and `supabase.co`.
3. Data access: add the scopes `openid`, `.../auth/userinfo.email` and `.../auth/calendar.readonly`.
4. Audience: External; add your own Google account (and any testers) under Test users.
5. Clients, **Create client**, Application type **Web application**, name "Olo connect".
   Authorised redirect URIs, exactly:
   `https://qykgvrbpwylqnpncqvto.supabase.co/functions/v1/olo-connect/callback`
   Leave Authorised JavaScript origins empty. Create.
6. Copy the **Client ID** (ends in `.apps.googleusercontent.com`) and the **Client secret** (starts
   `GOCSPX-`). Keep the secret out of chats, email and the repo.

While the app is in Testing, only test users can connect (up to 100) and Google shows an "unverified app"
screen. `calendar.readonly` is a sensitive scope: to open it to everyone, Publish app and submit for
verification (a short video of the consent flow and the privacy policy link). No security assessment is
needed for calendar scopes.

### 2. Database (Olo project)

Supabase dashboard, project **Olo** (qykgvrbpwylqnpncqvto), SQL Editor: paste
`functions/olo-connect/setup.sql` and Run. Safe to run again.

### 3. Secrets and deploy (Terminal on your Mac)

From any folder that has the repo's `functions/olo-connect` (for example `~/olo-commons` after `git pull`):

```
cd ~/olo-commons
mkdir -p supabase/functions && cp -r functions/olo-connect supabase/functions/
supabase login        # once, if the CLI is not logged in

supabase secrets set --project-ref qykgvrbpwylqnpncqvto \
  GOOGLE_CLIENT_ID="<the Web client ID>" \
  GOOGLE_CLIENT_SECRET="<the GOCSPX- secret>" \
  CONNECT_TOKEN_KEY="$(openssl rand -base64 32)" \
  CONNECT_STATE_KEY="$(openssl rand -base64 32)"

supabase functions deploy olo-connect --no-verify-jwt --project-ref qykgvrbpwylqnpncqvto
```

`--no-verify-jwt` because the function checks the helius-olo.io session itself. Set
`CONNECT_TOKEN_KEY` once and leave it: changing it makes every stored connection unreadable (people would
have to reconnect). It never goes in the repo or the database. `supabase/` is ignored by git.

### 4. Check

`curl -s https://qykgvrbpwylqnpncqvto.supabase.co/functions/v1/olo-connect/status` should answer
`{"error":"sign_in_required",...}` (401). In the app, signed in: Settings, Connectors, Connect Google opens
Google's consent page; after you allow it, the screen shows your Google account, and "what's in my calendar
today?" names "Your calendar, today (N events)" on the question.

## Production and Google verification

Google's verification needs every domain the sign-in returns to to be one you own, and supabase.co is not.
So in production Google returns to `https://helius-olo.io/api/connect/google/callback`, which helius-olo.io's
`netlify.toml` (olo-web v87) proxies to this function with the query string; the function's redirect back
to the app passes through unchanged. The function uses that address when the secret `CONNECT_REDIRECT_URI`
is set to it (`redirectFor` accepts only an https helius-olo.io address; anything else falls back to the
Supabase callback).

Order, so nobody is ever sent to an address Google does not know:

1. Deploy olo-web v87 to helius-olo.io (Netlify), so the proxy exists.
2. Google client: add `https://helius-olo.io/api/connect/google/callback` as a second Authorised redirect
   URI (keep the Supabase one until step 4 is checked).
3. `supabase secrets set --project-ref qykgvrbpwylqnpncqvto CONNECT_REDIRECT_URI="https://helius-olo.io/api/connect/google/callback"`
   and redeploy olo-connect.
4. Connect Google once from the app. When it works, the Supabase redirect URI can be removed from the client.
5. Google Auth Platform: Audience, User type **External**, then **Publish app** (In production). Branding:
   authorised domain `helius-olo.io` only (remove `supabase.co`), verified in Google Search Console under
   the same Google account. Then submit for verification: the scope justification ("Olo reads the times and
   titles of the signed-in person's events, read only, only when they ask about their own day, to answer
   that question"), and a short video showing Connect Google, the consent screen with the calendar scope,
   and a question about the day being answered with "Your calendar, today" on it.

Until Google approves, production shows the "unverified app" screen and allows at most 100 people to
connect; there is no 7-day expiry in production.

## One rule for helius-olo.io

The privacy policy promises that calendar details are never used for training. A message that carries
them contains a block that starts with the fixed line
`--- From my own calendar, shared because I asked about my day:` (OloKit `MessageComposer`). The
helius-olo.io training export (the "Use my conversations to improve Olo and train Zeus" path) must leave
out every message containing that line, and the answer to it. That export is on helius-olo.io, not in this
repository.
