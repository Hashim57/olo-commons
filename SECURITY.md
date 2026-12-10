# Security

## What is enforced

- Knowledge is write-only by the server. `olo_atoms`, `olo_links`, `olo_sources`, the queue and the logs have no insert, update or delete policy for any client role; only the service role (the ingester) writes. Clients cannot even see the queue or the query log.
- The ingester fetches only sources that are `enabled` in `olo_sources`, with a fixed User-Agent, from each source's documented public API. Content is reduced to plain text and capped in size. HTML is stripped before storage.
- Every atom carries a SHA-256 content hash and a retrieval time. Duplicate content is refused at the database (unique index).
- The read API is read-only, bounded (k up to 20, query up to 400 characters), rate limited per hashed address with a daily salt, and never stores query text. The answer API shares that limit and the same rule. When a question comes back uncovered, at most six of its content words (lower case, sorted, stop words removed, words of fewer than three characters dropped) are kept as a public topic in `olo_gaps` so the ingester can read sources on it; the question itself is never stored, and a topic needs at least two words to be recorded at all. What the verifier said about an answer is kept only as counts per day (`olo_answer_daily`, sql/022: how many sentences were supported, contradicted or not covered and who checked them), written by the service role and read only through `olo_answer_stats`; no question, answer or address goes with them.
- The answer API sends the retrieved passages and the question to the configured model provider to draft and check an answer; the provider is chosen by the project secrets (`OLO_LLM_BASE_URL`), defaults to a host serving open-weight models, and never receives the caller's address or key. The response names which verifier ran.
- The Olo brain (`olo-brain-ask`, sql/003) stores only a question a person chose to share, after the server scrubs emails, phone numbers, URL paths, long digit runs, postcodes, handles, account and national insurance numbers and names. Anything still personal, crisis wording, abuse and very short text is held and never shown; held rows are deleted after 30 days. No user id, address, conversation or answer is stored; the daily-salted address hash used for the rate limit is deleted after two days. Only the service role writes; clients read published rows through `olo_brain_recent` and `olo_brain_stats` alone.
- Google Calendar (`olo-connect`, on Olo's own Supabase project, not the Commons one; `functions/olo-connect/setup.sql`, docs/GOOGLE_CALENDAR.md) asks Google only for read-only calendar access and the account email. Every call but Google's callback must carry a helius-olo.io session, checked against helius-olo.io `auth.me`; only a signed-in account may connect. The consent round trip carries an HMAC-signed state that expires in ten minutes and can only return to `olo://connected` or helius-olo.io. The refresh token is stored encrypted (AES-256-GCM, key in a function secret, never in the database), under a hash of the account id; no access token and no event is stored. `olo_google_connections` and `olo_connect_calls` have RLS on and no policy: only service_role touches them. 120 calls an hour per account. Events are reduced to times and titles; a request covers at most eight days. Disconnect revokes at Google and deletes the row.
- Projects submitted by members start as `pending` and cannot approve themselves (trigger). URLs must be http(s).
- Embeddings are computed inside Supabase (`gte-small`); no data is sent to a third-party AI provider.
- The website renders everything as text nodes, runs under a Content-Security-Policy, and ships no secret: the Supabase anon key is public by design and Row Level Security is the control.

## What is not claimed

No system is impenetrable. What this design does is make the write path small and server-only, keep the read path harmless, and make tampering detectable. Report anything that contradicts this.

## Reporting

Email security@heliusnetwork.com with details. Please do not open a public issue for an unpatched vulnerability. We acknowledge within two working days.
