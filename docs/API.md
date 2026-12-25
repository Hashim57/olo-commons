# Olo Commons read API

Base: `https://bfldflbkebyapfagsxnr.supabase.co/functions/v1/olo-query`

## Query

`POST` with JSON `{ "q": "<question or topic>", "k": 8, "mode": "hybrid" }`, or `GET ?q=...&k=8`.

- `q`: 2 to 400 characters. Never stored.
- `k`: 1 to 20 results.
- `mode`: `hybrid` (default: meaning search merged with keyword search), `semantic`, or `keyword`. Anything else is treated as `hybrid`.
- `source` (optional, since 7 December 2026): search only these sources, as registry slugs separated by commas (`source=pubmed,doaj`), or as an array under `sources` in a POST body (`"sources": ["wikipedia", "wikipedia_es"]`). The slugs are the `slug` values of `olo_stats().by_source`: `wikipedia`, `wikipedia_es`, `wikidata`, `wikinews`, `arxiv`, `pubmed`, `openalex`, `doaj`, `gutenberg`, `archive_org`, `data_gov`. Lower case, at most eight; a value that is not a slug is ignored, and a slug no source has matches nothing. The ranking, the trust fields and the limits are the same; the response echoes the list as `sources`. With the filter a small source fills `k` on its own (DOAJ has a few hundred atoms against Wikidata's thousands, so its papers rarely reached the top of a whole-Commons search). Until `sql/029_search_by_source.sql` has been run on the project, the function searches the whole Commons with the largest pool and keeps only the sources asked for, so the parameter works either way and returns more once the SQL is in.

In `hybrid` mode the two result lists are merged by reciprocal rank fusion: each retriever contributes `1 / (60 + position)` and an atom found by both rises. The merged pool is then reranked for the question's words: atoms whose title and summary hold more of the distinct words asked (rarer words count more, a word in the title more than one in the summary, repeating a word earns nothing) and hold them close together move up, and near duplicates (same url, or same title with a largely identical summary) move to the end. The first six results then hold at most two atoms from one source: a third atom of a source moves to just after the sixth place (so it is still returned with the default `k` of 8), unless the question names that source ("according to Wikipedia", "on arXiv"), in which case nothing moves. Each result carries `match` (`both`, `semantic` or `keyword`) so you can see which retriever found it. `similarity` is the cosine score from the meaning search and is `null` for keyword-only hits.

Response:

```json
{
  "q": "...",
  "k": 8,
  "mode": "hybrid",
  "results": [
    {
      "id": "uuid", "title": "...", "summary": "...", "content": "up to 2000 chars or null",
      "url": "https://...", "source": "Wikipedia", "source_slug": "wikipedia", "licence": "CC BY-SA 4.0",
      "published_at": "2024-03-01", "retrieved_at": "2026-10-20T17:00:00Z", "similarity": 0.81, "match": "both",
      "citation": "Title (Wikipedia, CC BY-SA 4.0). https://...",
      "status": "verified", "credibility": 92, "corroboration": 2,
      "valid_from": "2024-03-01", "valid_to": null, "observed_at": "2026-11-08T09:15:00Z",
      "source_revision": "1250001", "source_kind": "encyclopedia"
    }
  ],
  "attribution": "..."
}
```

Each result carries its trust line (docs/TRUST.md), the same fields olo-answer gives with every passage: `status` (`candidate`, `verified` or `disputed`; retracted and superseded atoms are never returned), `credibility` (0 to 100), `corroboration` (how many other independent sources agree), `valid_from` and `valid_to` (when the fact holds), `observed_at` (when the source was last seen to say this), `source_revision` and `source_kind`. A field is `null` when the value is unknown. These were added after the fields above them, so a caller written against the earlier response keeps working.

## Check: any text, sentence by sentence

`POST .../functions/v1/olo-answer` with `{ "mode": "check", "text": "..." }` checks every sentence of any text against the Commons, or against your own passages with `"passages": [ { "text": "...", "url": "...", "title": "..." } ]`, and returns each sentence's verdict, quoted evidence and a verification receipt. Nothing sent is stored. docs/CHECK.md has the request, the response and the limits.

## Answer: a checked answer in one call

`POST https://bfldflbkebyapfagsxnr.supabase.co/functions/v1/olo-answer` with `{ "q": "<question>", "k": 8 }` (or `GET ?q=...`). Olo retrieves passages exactly as the query call does, drafts two to four sentences with a hosted open-weight model (every sentence cites the passages it rests on), then has every sentence checked by the verifier: supported, contradicted or not covered, with the quoted evidence. Nothing is asserted that the passages cannot show: a verdict whose quote is not found in its passage is downgraded to not covered.

```json
{ "q": "...", "covered": true,
  "answer": "Project Gutenberg was founded in 1971 by Michael S. Hart. It is the oldest digital library.",
  "sentences": [
    { "text": "Project Gutenberg was founded in 1971 by Michael S. Hart.", "citations": ["p1"], "verdict": "supported",
      "evidence": [{ "passage": "p1", "quote": "founded in 1971 by American writer Michael S. Hart" }], "rationale": "The passage states it directly.", "evidence_checked": true },
    { "text": "It is the oldest digital library.", "citations": ["p1"], "verdict": "supported", "evidence": [{ "passage": "p1", "quote": "the oldest digital library" }], "rationale": "...", "evidence_checked": true }
  ],
  "summary": { "supported": 2, "contradicted": 0, "not_covered": 0 },
  "passages": [ { "id": "p1", "atom": "uuid", "title": "Project Gutenberg", "url": "https://en.wikipedia.org/wiki/Project_Gutenberg", "source": "Wikipedia", "source_slug": "wikipedia", "licence": "CC BY-SA 4.0", "published_at": null, "retrieved_at": "...", "summary": "...", "similarity": 0.83, "match": "both", "citation": "Project Gutenberg (Wikipedia, CC BY-SA 4.0). https://en.wikipedia.org/wiki/Project_Gutenberg" } ],
  "verifier": "llm-fallback", "model": "openai/gpt-oss-120b",
  "attribution": "..." }
```

Since the trust update (sql/002 and the October 2026 functions) the response also carries:

- `answer_shown`, `shown`, `hidden`, `abstained`: what a client shows by default. Only sentences Zeus marked supported *and* whose figures appear in their sources are shown; the rest stay in `sentences` behind a "show unverified" control. When nothing is supported, `abstained` is true and `answer_shown` says Olo could not verify an answer, instead of showing a plausible unverified paragraph.
- Each sentence has `figures_checked` and `figures_missing`: every number, date or percentage in a sentence must appear in the passages it cites, whatever the verifier said; a missing one downgrades the sentence to not covered with the figure named in `rationale`.
- `sources`: `{ passages, independent_sources, newest_published, oldest_published, last_observed, median_credibility, verified_passages }`, the line under an answer. `freshness_note` is set when the question looks time-sensitive and the newest source is over a year old.
- `answered_by`: `{ writer, writer_provider, verifier, mode }` so an app can print which model wrote and which checked, including fallbacks.
- `receipt` (since 26 November 2026): the verification receipt, a record of the answer anyone can check later without trusting Helius Network: each sentence with its verdict, `checked_by`, whether it was shown and its quoted evidence keyed to atom ids; each atom with the SHA-256 fingerprint the Commons stores for its text (`content_hash`), its source, licence, URL and retrieval time; and `receipt_sha256` over the canonical JSON of the rest. `python3 scripts/verify_receipt.py` checks one against the public API (docs/RECEIPTS.md). `null` only if the receipt could not be built; the answer is never held back for it.
- Each sentence has `checked_by` (since 18 November 2026): `zeus:<model>`, `llm-fallback`, or `null` when no verifier answered. Zeus has only been trained on English, so a sentence in another language is checked by the fallback verifier and carries `language: "not_english"`; the top-level `verifier` still names the one that checked most sentences.
- Every passage is given to the writer and the verifier with its title first (unless its text already opens with it), and a passage from a news or paper source (Wikinews, arXiv, PubMed, OpenAlex, Europe PMC, DOAJ) with its publication date next ("Will it rain? Published 11 March 2006. ..."), so a fact that only the title or the date states can be written, checked and quoted. The `passages` array in the response is unchanged.
- Each passage has `status`, `credibility`, `corroboration`, `valid_from`, `valid_to`, `observed_at`, `source_revision`, `source_kind` (docs/TRUST.md) and `url_ok` (true, false, or null when the link check timed out; up to six distinct cited links are checked with a four-second HEAD while the model writes).

What the verifier said is tallied per day (since sql/022, November 2026): `olo_answer_stats(p_days)` below returns the counts, and nothing else is kept of an answer, no question, answer or address. The tally is how the share of sentences Zeus supported in real use is measured rather than asserted (issue #76, part 4).

`verifier` says what checked the sentences: `zeus:<model>` when a served Zeus adapter did (`OLO_ZEUS_URL` set), or `llm-fallback` when the drafting model ran the Zeus prompt instead. The page shows this, so nobody mistakes the fallback for Zeus. When the Commons has nothing on the question, `covered` is false, `answer` is "The Commons does not cover this yet." and the topic words of the question (never the question itself) are recorded as a gap for the ingester to fill (see Gaps below). Same limits as the query call; the two share one counter. A `503 answering_not_configured` means the project has no model key yet; a `502 model_unavailable` means the provider did not answer in time.

## Status

`GET ?status=1` (or `POST {"status": true}`) returns the health of the Commons without any key:

```json
{ "ok": true, "at": "2026-10-24T12:00:00Z",
  "stats": { "atoms": 1200, "links": 4100, "sources": 8, "atoms_24h": 90, "last_run": "...", "by_source": [ { "slug": "wikipedia", "atoms": 310, "last_run_at": "..." } ] },
  "runs": [ { "started_at": "...", "finished_at": "...", "fetched": 8, "added": 6, "skipped": 2, "failed": 0, "linked": 20, "note": "cron" } ],
  "runs_unfinished": 0, "runs_with_failures": 0 }
```

`stats` is exactly `olo_stats()` (below); `runs` is the last twelve rows of `olo_ingest_runs`, newest first. Both are readable with the anon key already, so this exposes nothing new; it just needs no key in the URL. Cacheable for a minute.

Limits: 120 requests per hour per address; 3,000 with a partner key sent as `x-olo-key`. Helius Citizens (heliusnetwork.app/citizen) get a key on their profile; partner keys are also issued by hand. A 429 carries `Retry-After`.

## The Olo brain: shared questions

`https://bfldflbkebyapfagsxnr.supabase.co/functions/v1/olo-brain-ask` (needs `sql/003_brain_questions.sql`; details and review in docs/BRAIN.md). Headers as for olo-answer: `apikey` and `Authorization: Bearer` with the anon key, or the service key from the olo-web server.

`POST` `{ "question": "1 to 500 characters", "client": "web" | "ios" | "macos", "atoms": ["<atom uuid>", ... up to 12], "answered": true }`

```json
{ "status": "published", "id": 412 }
{ "status": "held", "id": 413, "reason": "personal" }
{ "status": "skipped", "id": 412, "reason": "already counted today" }
```

- The server scrubs personal details before anything is stored: email addresses become `[email]`, phone numbers (UK and international) `[phone]`, URLs keep only their domain, runs of six or more digits `[number]`, UK postcodes `[postcode]`, national insurance numbers `[id]`, IBAN-like strings `[account]`, `@handles` `[handle]`, and a name after "my name is", "I am", "I'm" or "call me" `[name]`.
- `held` (never shown, reviewed by a person, deleted after 30 days): still personal after scrubbing (an address, a named relative, "my passport number", three or more kinds of detail in one question), crisis or self-harm wording, slurs or threats, or fewer than 8 characters. `reason` is one of `personal`, `crisis`, `abuse`, `too_short`, or `under review`.
- The same question (case, punctuation and spacing ignored) is stored once; each new ask adds one to `asks`. The same address asking it again the same day is `skipped`.
- `atoms`: only Commons atom ids (UUIDs) are kept; anything else is dropped. When `answered` is false and the question is published, its topic words are recorded in `olo_gaps` (see Gaps below) so the ingester reads sources on it.
- 30 questions an hour per address (429 with `Retry-After` and `{ "status": "skipped", "reason": "rate_limited" }`). The service key gets 3,000 an hour, because olo-web calls from one server address for all its users.
- 400 for a malformed body, 503 when `sql/003` has not been run.

`GET ?recent=200` (1 to 500, newest first, published only):

```json
{ "questions": [ { "id": 412, "text": "How old is the universe?", "client": "ios", "asks": 3, "created_at": "2026-10-25T12:00:00Z", "atoms": ["78e2be27-fed2-467a-bf47-debf10c93b49"] } ] }
```

`GET ?stats=1` returns `{ "published": 380, "held": 12, "today": 41 }` (`today`: asks since midnight UTC, held ones included). Both GETs are cacheable for 30 seconds. The same data is available as the SQL functions `olo_brain_recent(p_limit)` and `olo_brain_stats()` with the anon key; the table itself is not readable.

## Direct SQL functions (anon key)

Also callable through PostgREST with the project's anon key (public read key; the `ANON` constant in `examples/graph-export.mjs`): `olo_stats()`, `olo_growth(p_days)`, `olo_recent(p_k)`, `olo_search_text(p_q, p_k)` and, with sql/029, `olo_search_text(p_q, p_k, p_sources)` (the same search within the slugs given), `olo_graph_sample(p_n)`, `olo_atom(p_id)`, `olo_atom_sightings(p_id)` (other sources where the same atom was found), `olo_export(p_after, p_limit)`, `olo_links_export(p_after, p_limit)`, `olo_brain_recent(p_limit)`, `olo_brain_stats()`, `olo_answer_stats(p_days)`, `olo_feedback_stats()` (counts of the flags people sent and of the review candidates the verifier wrote: `total`, `new`, `accepted`, `rejected`, `taught`, `last_7d`, `disagreement_rate_30d`, `from_people`, `from_verifier`, `candidates_waiting`, `candidates_7d`; never a sentence). The tables `olo_sources`, `olo_atoms`, `olo_links`, `olo_atom_sightings`, `olo_daily`, `olo_ingest_runs` and the view `olo_projects_public` are readable. Everything is read-only and bounded; `olo_match` and `olo_neighbours` are server-only.

Call shape (PostgREST): `POST https://bfldflbkebyapfagsxnr.supabase.co/rest/v1/rpc/<function>` with headers `apikey: <anon key>`, `Authorization: Bearer <anon key>`, `Content-Type: application/json` and the arguments as a JSON object using the parameter names above.

```bash
curl -s -X POST "$SUPABASE_URL/rest/v1/rpc/olo_search_text" \
  -H "apikey: $ANON" -H "Authorization: Bearer $ANON" -H "Content-Type: application/json" \
  -d '{"p_q": "coral reef recovery", "p_k": 5}'
```

### Bulk export

`olo_export(p_after, p_limit)` returns pages of atoms in creation order, without embeddings:

```json
{ "atoms": [ { "id": "...", "title": "...", "summary": "...", "content": "...", "url": "...", "source": "wikipedia",
               "licence": "CC BY-SA 4.0", "authors": null, "published_at": null, "content_hash": "...", "quality": 83,
               "retrieved_at": "...", "created_at": "..." } ],
  "next_after": "2026-10-20T17:12:03.1Z",
  "licence_note": "Each atom carries its own licence; the compilation is CC BY-SA 4.0. Attribute Olo Commons by Helius Network." }
```

Page with `p_after` = the `next_after` you received (`p_limit` up to 500; start at `1970-01-01`). `next_after` is null when there is nothing after `p_after`. `olo_links_export(p_after, p_limit)` does the same for links (`from`, `to`, `relation`, `weight`, `created_at`; up to 2,000 per page). Rows written in one statement share a `created_at`; since sql/040 a page never ends inside such a group (it can run a few rows past `p_limit`), and `examples/graph-export.mjs` walks both to the end safely either way (before sql/040, asking for "newer than `next_after`" skipped the rest of a group cut by a page edge: 402 of 283,882 links on 25 December 2026).

### Gaps

`olo_gaps_recent(p_k)` returns what Olo is learning from being used: `open` (topics people asked about that the Commons could not cover, with how often they were asked), `filled` (topics the ingester has since read sources for, with how many atoms it added), and the counters `open_count`, `filled_24h`, `atoms_added_24h`. A topic is a bag of at most six lower-case content words from the question, such as `founded gutenberg project`; the question itself is never stored. The table `olo_gaps` is readable too.

### Answer verdicts

`olo_answer_stats(p_days)` (default 28, at most 365) returns what the verifier said about Olo's answers, counted per UTC day and nothing else: `daily` (newest first; each day has `answers`, `uncovered`, `abstained`, `extractive`, `sentences`, `supported`, `contradicted`, `not_covered`, `zeus_checked`, `zeus_supported`, `fallback_checked`, `unchecked`), `totals` over the window, and three shares that are null until there is something to divide: `share_supported` (supported sentences over all sentences), `share_zeus_checked` (sentences a served Zeus adapter checked, over all sentences) and `share_zeus_supported` (of the sentences Zeus checked, the share it supported, which is the number the weekly report will show). An answer is `uncovered` when the Commons had nothing on the question, `abstained` when nothing was shown, `extractive` when no writer could be reached and the passages' own sentences were returned; those quoted sentences count as `unchecked`. The table behind it, `olo_answer_daily`, is written only by the service role and read only through this function.

### Stats

`olo_stats()` returns `atoms`, `links`, `sources`, `atoms_24h`, `links_24h`, `queries_24h`, `queries_total`, `projects`, `last_run` and `by_source` (one entry per enabled source with `slug`, `name`, `kind`, `licence`, `homepage`, `atoms`, `trust`, `last_run_at`). It is what the live page shows. `last_run_at` is when the ingester last asked that source, whether or not it answered (a failed call is recorded in the run's note, the `?status=1` call above); the ingester asks the least recently asked source first, so a source that keeps failing does not keep the head of the queue. A source that failed four of the last six finished runs that asked it (four in a row, or four of six) rests: it is not asked (and `last_run_at` does not move) except in the run that starts in the first quarter of each hour, and the run note says so with "(resting after 4 failed runs: gutenberg)".

## Using it in an assistant

Call the API first, pass the `results` to the model as context, and ask it to cite with `citation`. Respect each result's `licence`.

## Bulk export without a key

`GET https://bfldflbkebyapfagsxnr.supabase.co/functions/v1/olo-query?export=1&after=1970-01-01&limit=500` returns the same pages as the `olo_export` RPC (atoms in creation order, `next_after` for the next page) with no key, cacheable for five minutes. The offline snapshot is built from it. Pass `next_after` back exactly as you received it (it carries microseconds); a reader that rounds it to milliseconds sees the last atom of each page again, so dedupe by `id` if you do.

## Offline snapshot

`https://cdn.jsdelivr.net/gh/Hashim57/olo-commons@snapshot/commons.json` (second source: `https://raw.githubusercontent.com/Hashim57/olo-commons/snapshot/commons.json`), rebuilt every six hours: `{"v":1,"built_at","count","licence_note","fields":["id","title","text","url","source","licence","published_at"],"atoms":[[...]]}`. Each atom keeps its own licence; the compilation is CC BY-SA 4.0.

Beside it, `status.json` on the same branch is the answer of `?status=1` at build time (`olo_stats` and the last twelve ingest runs), so a monitor or an offline check can read the Commons' health up to six hours old without reaching Supabase. It is left out of a build when the status call fails, so read it as optional.

## When no model can be reached

olo-answer then returns `mode: "extractive"`, `verifier: "extractive"` and a `notice`: the passages' own sentences that best match the question, each with its passage as evidence. A written answer carries `mode: "written"` (main provider) or `"written-fallback"` (the Cloudflare writer).
