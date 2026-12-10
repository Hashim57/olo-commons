# Google Calendar for Olo (functions/olo-connect)

Olo's iPhone and Mac apps read Google Calendar, read only, through `functions/olo-connect` on the Commons
Supabase project. It replaces helius-olo.io's `connectors.*`, which answered "This server has no database
for connectors" on 10 December 2026.

## How it works

1. Settings, Connectors, Connect Google: the app calls `POST /olo-connect/start` with the person's
   helius-olo.io session. The function asks helius-olo.io `auth.me` who that is (only a signed-in account
   with an email may connect), signs a state (the account hash, where to return, ten minutes) with
   `CONNECT_STATE_KEY`, and returns Google's consent page for `openid email calendar.readonly`.
2. Google sends the browser to `/olo-connect/callback`. The function checks the state, exchanges the code,
   refuses a grant without `calendar.readonly`, encrypts the refresh token with AES-256-GCM under
   `CONNECT_TOKEN_KEY`, stores it in `olo_google_connections` (sql/030) and sends the browser to
   `olo://connected?google=connected`.
3. A question about the asker's own day (OloKit `DayQuestion`): the app calls `POST /olo-connect/events`
   for the next eight days (four seconds at most), merges the events with the device's calendar
   (`DayPlan.merge`, so a Google account already added to Calendar is not counted twice) and sends the
   day's times and titles with the question. The function asks Google only for `summary`, `start`, `end`,
   `status` and the person's own reply (to drop declined events), from the calendars shown in Google
   Calendar (at most ten). Nothing about events is stored.
4. Disconnect revokes the token at Google and deletes the row.

## Set up (Hashim, once)

### 1. Google Cloud

1. console.cloud.google.com, create a project "Olo" (or use the existing one).
2. APIs and Services, Library: enable **Google Calendar API**.
3. OAuth consent screen (Google Auth Platform): External; app name Olo; support email; app home page
   https://helius-olo.io; privacy policy https://helius-olo.io/privacy (publish the new text in
   `docs/OLO_PRIVACY_POLICY.md` first); terms https://helius-olo.io/terms; authorised domain
   `helius-olo.io` and `supabase.co`. Data access (scopes): `openid`, `.../auth/userinfo.email`,
   `.../auth/calendar.readonly`. Audience: add your own Google account as a test user.
4. Clients, Create client: Web application, name "Olo connect". Authorised redirect URI, exactly:
   `https://bfldflbkebyapfagsxnr.supabase.co/functions/v1/olo-connect/callback`
5. Copy the client ID and client secret.

While the app is in Testing, only test users can connect (up to 100), and Google shows an "unverified
app" screen. `calendar.readonly` is a sensitive scope: to open it to everyone, press Publish app and
submit for verification (a short video of the consent flow and the privacy policy link; usually a few
days to a few weeks). No security assessment is needed for calendar scopes.

### 2. Secrets on Supabase

From the folder with the Supabase CLI logged in:

```
supabase secrets set --project-ref bfldflbkebyapfagsxnr \
  GOOGLE_CLIENT_ID="<client id>" \
  GOOGLE_CLIENT_SECRET="<client secret>" \
  CONNECT_TOKEN_KEY="$(openssl rand -base64 32)" \
  CONNECT_STATE_KEY="$(openssl rand -base64 32)"
```

Keep `CONNECT_TOKEN_KEY` safe and never change it casually: changing it makes every stored connection
unreadable (people would have to reconnect). It never goes in the repo or the database.

### 3. Database

Run `sql/030_google_connections.sql` in the SQL editor of project bfldflbkebyapfagsxnr.

### 4. Deploy the function

Merging the pull request starts the approval-gated "Deploy Edge Functions" workflow; approve it. By hand
instead: copy `functions/olo-connect` to `site/supabase/functions/olo-connect` and run
`supabase functions deploy olo-connect --no-verify-jwt --project-ref bfldflbkebyapfagsxnr`
(`--no-verify-jwt` because the function checks the helius-olo.io session itself).

### 5. Check

`curl -s https://bfldflbkebyapfagsxnr.supabase.co/functions/v1/olo-connect/status` should answer
`{"error":"sign_in_required",...}` (401). In the app, Settings, Connectors should show Connect Google
enabled.

## One rule for helius-olo.io

The privacy policy promises that calendar details are never used for training. A message that carries
them contains a block that starts with the fixed line
`--- From my own calendar, shared because I asked about my day:` (OloKit `MessageComposer`). The
helius-olo.io training export (the "Use my conversations to improve Olo and train Zeus" path) must leave
out every message containing that line, and the answer to it. That export is on helius-olo.io, not in this
repository.
