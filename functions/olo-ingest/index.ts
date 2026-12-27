// supabase/functions/olo-ingest/index.ts
//
// Grows Olo Commons. Runs every 15 minutes from pg_cron (or by hand with the
// service key). For each enabled source it discovers a few new items from that
// source's own public API, turns each into an atom with provenance, embeds it
// with gte-small INSIDE Supabase (no external AI key, nothing leaves the
// project), inserts it if the content hash is new, and links it to its nearest
// neighbours. A candidate that is the same atom as one already stored from
// another source (same DOI or PMID, or the same or near-identical text) is not
// stored twice: it is recorded as a sighting of that atom, which keeps its
// provenance and counts as corroboration (dedup.ts, sql/009, docs/TRUST.md).
//
// Gap filling: before the random walk, the run takes the most-asked open gap
// (a bag of topic words recorded by olo-answer when a question came back
// uncovered, see olo_gaps in sql/001) and searches the sources that have a
// search API for it, spending up to a third of the budget. So Olo learns from
// being used: what people ask and it cannot answer, it reads next.
//
// Deploy:  supabase functions deploy olo-ingest --no-verify-jwt
// Only the service role may call it. Sources are read from olo_sources; a
// source that is not enabled there is never fetched, whatever the code says.

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { clean, hasEmailAddress, isCourtRecord, isStub, withSentenceSpaces } from './text.ts';
import { dataGovApiBase, dataGovCandidates, dataGovSearchPlan, dataGovSearchUrl } from './datagov.ts';
import { doajCandidates, doajSearchUrl, DOAJ_API, DOAJ_TOPICS } from './doaj.ts';
import { europeanaCandidates, europeanaSearchUrl, redactKey, EUROPEANA_API, EUROPEANA_DEMO_KEY, EUROPEANA_TOPICS } from './europeana.ts';
import { composeNote, embedNote, REST_WINDOW, restingNote, restingSources, stepNote, type RunError } from './runlog.ts';
import { archiveCandidates, archivePage, archiveSearchUrl, arxivCandidates, arxivFeedCandidates, arxivFeedUrl, arxivOaiCandidates, arxivOaiFrom, arxivOaiSet, arxivOaiUrl, fetchTimeoutMs, gutenbergCandidates, gutenbergRdfDiscover, gutenbergRdfIds, GUTENBERG_RDF_TIMEOUT_MS, gutendexPages, openalexCandidates, pubmedCandidates, pubmedSearchIds, searchUrl, wikiCandidate, wikidataCandidates, wikidataClaimsUrl, wikidataEntitiesUrl, wikidataFacts, wikidataLabels, wikidataLabelsUrl, wikidataRandomUrl, wikidataSearchIds, wikidataValueIds, wikinewsCandidates, wikiSearchTitles, waitBefore, type Candidate } from './sources.ts';
import { isNotFound, permalink, planRecheck, retireUpdate, wikidataEntityState, wikiPageState, wikiPageStateUrl, wikiSummaryUrl } from './recheck.ts';
import { bodyOf, decide, NEAR_EMBED, normDoi, normKey, normPmid, type DedupExisting } from './dedup.ts';
import { openLibraryCandidates, openLibrarySearchUrl, openLibrarySubjectUrl, OPENLIBRARY_SUBJECTS } from './openlibrary.ts';
import { europePmcCandidates, europePmcSearchUrl, europePmcWalkUrl, EUROPEPMC_TOPICS } from './europepmc.ts';
import { commonsApiBase, commonsCandidates, commonsSearchUrl, commonsWalkStart, commonsWalkUrl } from './wikimedia_commons.ts';

const UA = 'OloCommons/1.0 (+https://heliusnetwork.app/olo; hello@heliusnetwork.com)';
const MAX_CONTENT = 8000;      // characters of plain text kept per atom
const EMBED_CHARS = 1500;      // characters fed to the embedding model
// Milliseconds of embedding work after which a run stops asking for more and writes its tally (runlog.ts embedNote).
// Why: embedding is the one CPU-bound step the Edge runtime charges to its CPU budget, and from 10 December 2026 a
// fifth to a third of runs (32, 20 and 28 a day) were killed by the runtime after their sixth or seventh atom, 12 to
// 15 s in, at no one source, while every finished run took under 35 s. The tally in every checkpoint note measured
// it: over the 117 runs from 00:35 UTC on 13 December to 06:03 UTC on 14 December, runs whose embeddings took under
// 1,500 ms were cut off 2 times in 39, and runs at 1,500 to 1,799 ms 36 times in 66 (by count, 8 embeddings
// were cut 31 times in 61, while 9 to 11 embeddings that took under 1,500 ms all finished), so it is the CPU time,
// not the number. The first budget, 1,800 ms, stopped one run and let the killed ones through; 1,450 ms stops a
// run before that line, at the cost of about one atom a run, and the run then writes its tally and snapshot.
const EMBED_MS_BUDGET = 1450;
const LINK_K = 5;              // neighbours linked per new atom
const MIN_LINK = 0.72;         // cosine similarity needed to make a link
const AGREE = 0.85;            // similarity at which a neighbour from another source counts as agreement (sql/002 olo_rescore_atom)
const DAILY_CAP = 400;         // new atoms per source per day: a flood from one source is a sign something is wrong, not of knowledge
const RECHECK_N = 3;           // atoms re-read at their source per run (oldest observed first)

// The registry row a connector is called with, so a connector can read its own api_base.
type Source = { id: string; slug: string; kind?: string | null; api_base?: string | null; trust: number; licence?: string | null; atoms?: number | null };

function json(body: unknown, status = 200) { return new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } }); }
async function sha256(s: string) { const b = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(s)); return Array.from(new Uint8Array(b)).map(x => x.toString(16).padStart(2, '0')).join(''); }
async function get(url: string, accept = 'application/json', timeoutMs = fetchTimeoutMs('')) { const r = await fetch(url, { headers: { 'User-Agent': UA, Accept: accept }, signal: AbortSignal.timeout(timeoutMs) }); if (!r.ok) throw new Error(`${r.status} ${url}`); return accept.includes('json') ? r.json() : r.text(); }
const pick = (arr: any[], n: number) => arr.sort(() => Math.random() - 0.5).slice(0, n);

/* ---------- discovery per source: each returns a few random candidates from the source's own API ---------- */
async function wikiRandom(lang: string, n: number): Promise<Candidate[]> {
  const out: Candidate[] = [];
  for (let i = 0; i < n; i++) {
    try { const c = wikiCandidate(await get(`https://${lang}.wikipedia.org/api/rest_v1/page/random/summary`), lang); if (c) out.push(c); } catch (_) {}
  }
  return out;
}
async function wikiByTitles(lang: string, titles: string[], n: number): Promise<Candidate[]> {
  const out: Candidate[] = [];
  for (const t of titles) {
    if (out.length >= n) break;
    try { const c = wikiCandidate(await get(`https://${lang}.wikipedia.org/api/rest_v1/page/summary/${encodeURIComponent(t.replace(/ /g, '_'))}`), lang); if (c) out.push(c); } catch (_) {}
  }
  return out;
}
// The facts of the items about to be kept (sources.ts, Wikidata facts): two more calls, the claims of those items and
// the labels of the items their values point at. Enrichment only: when either call fails the plain candidates are
// kept, so a slow Wikidata never costs the run its atoms.
async function wikidataWithFacts(e: any, ids: string[], n: number): Promise<Candidate[]> {
  const plain = wikidataCandidates(e, ids, n);
  if (!plain.length) return plain;
  try {
    const kept = plain.map(c => String(c.external_id));
    const claims: any = await get(wikidataClaimsUrl(kept));
    const valueIds = wikidataValueIds(claims, kept);
    const labels = valueIds.length ? wikidataLabels(await get(wikidataLabelsUrl(valueIds))) : {};
    const facts: Record<string, string[]> = {};
    for (const id of kept) facts[id] = wikidataFacts(claims?.entities?.[id], labels);
    return wikidataCandidates(e, kept, n, facts);
  } catch (_) { return plain; }
}
async function wikidataByIds(ids: string[], n: number): Promise<Candidate[]> {
  if (!ids.length) return [];
  const e: any = await get(wikidataEntitiesUrl(ids));
  return wikidataWithFacts(e, ids, n);
}
// OpenAlex gives keyless callers a small daily budget per IP, which the shared Edge egress IPs use up (issue #16):
// say so in the run note instead of a bare 429.
async function getOpenAlex(url: string) {
  try { return await get(url); } catch (e) {
    const m = e instanceof Error ? e.message : String(e);
    throw new Error(/^429 /.test(m) ? `${m} (daily budget used up: set OPENALEX_KEY)` : m);
  }
}
// Europeana takes its key in the query string; keep it out of error messages, which end up in the run note.
async function getEuropeana(url: string) {
  try { return await get(url); } catch (e) { throw new Error(redactKey(e instanceof Error ? e.message : String(e))); }
}
// arXiv: its API asks for one call every three seconds and answers slowly (sources.ts). A run can call it twice, in the
// gap search and then the random walk, so the second call waits out the gap; a 429 is named for what it is in the run note.
let arxivLastCallAt: number | undefined;
async function getArxiv(url: string): Promise<string> {
  const wait = waitBefore(arxivLastCallAt, Date.now());
  if (wait) await new Promise((r) => setTimeout(r, wait));
  arxivLastCallAt = Date.now();
  try { return await get(url, 'application/atom+xml', fetchTimeoutMs('arxiv')); } catch (e) {
    const m = e instanceof Error ? e.message : String(e);
    // The hint comes first because the run note keeps 90 characters of a message and the URL alone is longer.
    // A 403 is arXiv's robot detection blocking the shared egress IP (arxiv.org/denied.html; every API call since
    // 1 December 2026 21:33 UTC). The random walk reads the listing feed instead (sources.ts, arxivFeedUrl); the gap
    // search needs the API's query and stays blocked until arXiv support unblocks the address.
    throw new Error(/^429 /.test(m) ? `arXiv rate limit (429 with the 3 s pacing on, so another caller shares the IP): ${m}` : /^403 /.test(m) ? `arXiv robot block (403, arxiv.org/denied.html: ask arXiv support to unblock the egress IP): ${m}` : m);
  }
}
async function pubmedByIds(ids: string[]): Promise<Candidate[]> {
  if (!ids.length) return [];
  const xml: string = await get(`https://eutils.ncbi.nlm.nih.gov/entrez/eutils/efetch.fcgi?db=pubmed&id=${ids.join(',')}&rettype=abstract&retmode=xml`, 'text/xml');
  return pubmedCandidates(xml);
}

// gutendex is volunteer-run: a page it has cached answers in under half a second, an uncached one in 15 s or
// never (issues #17 and #113, timed 30 November 2026). Up to three distinct random pages in 1 to 100, 6 s each,
// the first that answers wins (sources.ts, gutendexPages); a page that timed out is usually cached by the time
// it is drawn again. Three misses throw, so the run log and the rest rule count the failure as before.
// Canonical URL (no /books -> /books/ redirect). Since 1 December 2026 this is the fallback behind the RDF route.
async function gutendexBooks(n: number): Promise<Candidate[]> {
  let last: unknown = new Error('gutendex: no page asked');
  for (const page of gutendexPages()) {
    try {
      const r: any = await get(`https://gutendex.com/books/?page=${page}`, 'application/json', fetchTimeoutMs('gutenberg'));
      return pick(gutenbergCandidates(r.results || []), n);
    } catch (e) { last = e; }
  }
  throw last;
}

const discover: Record<string, (n: number, src: Source) => Promise<Candidate[]>> = {
  wikipedia: (n) => wikiRandom('en', n),
  wikipedia_es: (n) => wikiRandom('es', n),
  // data.gov dataset descriptions through the catalogue API v4 (datagov.ts). The
  // CKAN API this used to call was switched off in 2026, which is why the source
  // never added an atom. A key from api.data.gov goes in the DATAGOV_API_KEY
  // secret; without one DEMO_KEY is used, which allows 30 calls an hour, more than
  // one call every 15 minutes needs. Only openly licensed, public datasets are kept.
  // Each run searches a random topic, sort order and publisher type (datagov.ts),
  // because a fixed first page per topic ran dry within a week.
  async data_gov(n, src) {
    const api = dataGovApiBase(src.api_base);
    const key = Deno.env.get('DATAGOV_API_KEY') || 'DEMO_KEY';
    const r = await fetch(dataGovSearchUrl(api, dataGovSearchPlan(), Math.min(n * 4, 40)), { headers: { 'User-Agent': UA, Accept: 'application/json', 'X-Api-Key': key }, signal: AbortSignal.timeout(8000) });
    if (!r.ok) throw new Error(`data.gov v4 ${r.status}${r.status === 403 ? ' (api.data.gov key missing or invalid: set DATAGOV_API_KEY)' : r.status === 429 ? ' (api.data.gov rate limit: set DATAGOV_API_KEY to a personal key)' : ''}`);
    return pick(dataGovCandidates(await r.json(), n * 3), n);
  },
  async wikidata(n) {
    const r: any = await get(wikidataRandomUrl());
    const ids = (r.query?.random || []).map((x: any) => x.title).filter((t: string) => /^Q\d+$/.test(t));
    return wikidataByIds(ids, n);
  },
  // Internet Archive: texts under an open licence URL outside the uploader collections, most downloaded first, kept only under an open licence (sources.ts, licence.ts; issue #50).
  // One page of 50 from the 10,000 the search will page (sources.ts, archivePage and ARCHIVE_ROWS), whatever the budget: a window of n * 4 rows was 800 items, nearly all stored, and 7 atoms a day.
  async archive_org(n) {
    const r: any = await get(archiveSearchUrl(archivePage()));
    return pick(archiveCandidates(r.response?.docs || []), n);
  },
  // arXiv, three routes. First the day's announcements of one category from arXiv's own listing feed
  // (rss.arxiv.org, Atom, about 100 entries, under half a second, not under the export API's robot block of
  // 1 December 2026; sources.ts, arxivFeedCandidates), `n` of them at random. The feed is empty from Saturday
  // 05:00 UTC to Monday's announcement (no announcement on Friday or Saturday night; 5 December 2026, every run
  // from 05:48 UTC fell through to the API and got 429 or a timeout), so then the records of one small archive
  // updated in the last ARXIV_OAI_DAYS days come from oaipmh.arxiv.org (sources.ts, arxivOaiCandidates), `n` at
  // random. The export API as before when both fail or are empty, so no deploy makes the source worse than it was.
  async arxiv(n) {
    const cats = ['cs.AI', 'cs.LG', 'cs.CR', 'q-bio', 'physics.soc-ph', 'econ', 'stat.ML', 'cs.CY', 'eess.SP', 'math.OC'];
    const cat = cats[Math.floor(Math.random() * cats.length)];
    try {
      const feed = arxivFeedCandidates(await get(arxivFeedUrl(cat), 'application/atom+xml'));
      if (feed.length) return pick(feed, n);
    } catch (_) { /* the OAI route below */ }
    try {
      const oai = arxivOaiCandidates(await get(arxivOaiUrl(arxivOaiSet(), arxivOaiFrom()), 'text/xml', fetchTimeoutMs('arxiv')));
      if (oai.length) return pick(oai, n);
    } catch (_) { /* the API route below */ }
    const xml: string = await getArxiv(`https://export.arxiv.org/api/query?search_query=cat:${cat}&sortBy=submittedDate&sortOrder=descending&start=${Math.floor(Math.random() * 50)}&max_results=${n}`);
    return arxivCandidates(xml);
  },
  // Project Gutenberg, two routes (issue #113). First its own catalogue: `n * 3` random ebook numbers in 1 to
  // 80,000, each read as the book's RDF record from gutenberg.org's cache, in parallel, 5 s each (sources.ts,
  // gutenbergRdfIds and gutenbergRdfCandidate); a 404, a sound recording, a copyrighted item or a record with
  // neither summary nor subject is skipped. That reaches every book, where gutendex's cached pages hold the 3,200
  // most downloaded, of which 843 were stored by 1 December 2026 and most fetches were duplicates.
  // When no record answers from www.gutenberg.org (it answered 503 "down for maintenance" to this egress address
  // from 28 November to 1 December 2026 and again from 2 December, in under half a second, so the miss costs
  // little) the same records are read from the Foundation's own mirror, gutenberg.pglaf.org (sources.ts,
  // GUTENBERG_RDF_BASES). Only when no base answers does the gutendex route below run as before: it carried every
  // Gutenberg atom of 2 and 3 December and timed out in 29 of 96 runs, so the mirror is what keeps the source fed.
  async gutenberg(n) {
    const found = await gutenbergRdfDiscover(gutenbergRdfIds(n), (url) => get(url, 'application/rdf+xml', GUTENBERG_RDF_TIMEOUT_MS));
    if (found) return pick(found.candidates, n);
    return await gutendexBooks(n);
  },
  // Wikinews: random articles in the main namespace, with the intro and the page's latest revision id.
  async wikinews(n) {
    const r: any = await get(`https://en.wikinews.org/w/api.php?action=query&generator=random&grnnamespace=0&grnlimit=${Math.min(n * 2, 20)}&prop=extracts|info&exintro=1&explaintext=1&exlimit=${Math.min(n * 2, 20)}&inprop=url&format=json`);
    return wikinewsCandidates(r, n);
  },
  // OpenAlex: a random sample of open-access works with abstracts. The optional OPENALEX_KEY raises the daily budget; the mailto puts us in the polite pool.
  async openalex(n, src) {
    const api = (src.api_base || 'https://api.openalex.org').replace(/\/+$/, '');
    const key = Deno.env.get('OPENALEX_KEY') || '';
    const r: any = await getOpenAlex(`${api}/works?filter=has_abstract:true,is_oa:true,is_retracted:false,type:article&sample=${Math.min(n * 2, 25)}&seed=${Math.floor(Math.random() * 1e6)}&per-page=${Math.min(n * 2, 25)}&select=id,doi,title,abstract_inverted_index,authorships,publication_date,primary_location,is_retracted,open_access&mailto=hello@heliusnetwork.com${key ? `&api_key=${encodeURIComponent(key)}` : ''}`);
    return openalexCandidates(r?.results || [], n);
  },
  async pubmed(n) {
    const terms = ['review[pt] AND open access[filter]', 'public health[MeSH] AND review[pt]', 'nutrition[MeSH] AND review[pt]', 'exercise[MeSH] AND review[pt]', 'climate change[MeSH]', 'vaccination[MeSH] AND review[pt]'];
    const term = terms[Math.floor(Math.random() * terms.length)];
    const s: any = await get(`https://eutils.ncbi.nlm.nih.gov/entrez/eutils/esearch.fcgi?db=pubmed&term=${encodeURIComponent(term)}&retmax=${n}&retstart=${Math.floor(Math.random() * 500)}&sort=pub_date&retmode=json`);
    return pubmedByIds(pubmedSearchIds(s));
  },
  // Europeana: cultural heritage records from European museums, libraries and archives (europeana.ts).
  // Only records under PDM, CC0, CC BY or CC BY-SA are requested and kept. The key goes in the
  // EUROPEANA_KEY secret; without one Europeana's public demo key is used.
  async europeana(n, src) {
    const topic = EUROPEANA_TOPICS[Math.floor(Math.random() * EUROPEANA_TOPICS.length)];
    const rows = Math.min(n * 4, 40);
    const r: any = await getEuropeana(europeanaSearchUrl(src.api_base || EUROPEANA_API, Deno.env.get('EUROPEANA_KEY') || EUROPEANA_DEMO_KEY, topic, rows, 1 + Math.floor(Math.random() * 200)));
    return pick(europeanaCandidates(r, n * 3), n);
  },
  // DOAJ: abstracts of articles in peer-reviewed open-access journals (doaj.ts). No key; DOI kept for the retraction check.
  async doaj(n, src) {
    const topic = DOAJ_TOPICS[Math.floor(Math.random() * DOAJ_TOPICS.length)];
    const r: any = await get(doajSearchUrl(src.api_base || DOAJ_API, topic, Math.min(n * 3, 30), 1 + Math.floor(Math.random() * 10)));
    return pick(doajCandidates(r, n * 3), n);
  },
  // Open Library: catalogue facts only (title, authors, subjects, first year), which are CC0; never descriptions (openlibrary.ts).
  async openlibrary(n, src) {
    const subject = OPENLIBRARY_SUBJECTS[Math.floor(Math.random() * OPENLIBRARY_SUBJECTS.length)];
    const r: any = await get(openLibrarySubjectUrl(src.api_base || '', subject, Math.min(n * 4, 40), 1 + Math.floor(Math.random() * 5)));
    return pick(openLibraryCandidates(r, n * 3), n);
  },
  // Europe PMC: open-access papers under CC0, CC BY or CC BY-SA only, checked again per article (europepmc.ts).
  async europepmc(n, src) {
    const topic = EUROPEPMC_TOPICS[Math.floor(Math.random() * EUROPEPMC_TOPICS.length)];
    const year = 2005 + Math.floor(Math.random() * (new Date().getUTCFullYear() - 2005));
    const r: any = await get(europePmcWalkUrl(src.api_base || '', topic, year, Math.min(n * 4, 40)));
    return pick(europePmcCandidates(r, n * 3), n);
  },
  // Wikimedia Commons: captions of quality images whose file licence is CC0, PD, CC BY or CC BY-SA (wikimedia_commons.ts).
  async wikimedia_commons(n, src) {
    const r: any = await get(commonsWalkUrl(commonsApiBase(src.api_base), commonsWalkStart(), Math.min(n * 4, 40)));
    return pick(commonsCandidates(r, n * 3), n);
  },
};

/* ---------- search per source, for gap filling: the same mappers, a topic instead of chance ---------- */
const search: Record<string, (topic: string, n: number) => Promise<Candidate[]>> = {
  async wikipedia(topic, n) { const r: any = await get(searchUrl('wikipedia', topic, n * 2)!); return wikiByTitles('en', wikiSearchTitles(r), n); },
  async wikipedia_es(topic, n) { const r: any = await get(searchUrl('wikipedia_es', topic, n * 2)!); return wikiByTitles('es', wikiSearchTitles(r), n); },
  async wikidata(topic, n) { const r: any = await get(searchUrl('wikidata', topic, n * 2)!); return wikidataByIds(wikidataSearchIds(r), n); },
  async arxiv(topic, n) { const xml: string = await getArxiv(searchUrl('arxiv', topic, n)!); return arxivCandidates(xml); },
  async pubmed(topic, n) { const s: any = await get(searchUrl('pubmed', topic, n)!); return pubmedByIds(pubmedSearchIds(s)); },
  async wikinews(topic, n) { const r: any = await get(searchUrl('wikinews', topic, n)!); return wikinewsCandidates(r, n); },
  async openalex(topic, n) { const r: any = await getOpenAlex(searchUrl('openalex', topic, n, Deno.env.get('OPENALEX_KEY') || '')!); return openalexCandidates(r?.results || [], n); },
  async europeana(topic, n) { const r: any = await getEuropeana(europeanaSearchUrl(EUROPEANA_API, Deno.env.get('EUROPEANA_KEY') || EUROPEANA_DEMO_KEY, topic, n * 3, 1)); return europeanaCandidates(r, n); },
  async doaj(topic, n) { const r: any = await get(doajSearchUrl(DOAJ_API, topic, n * 2, 1)); return doajCandidates(r, n); },
  async openlibrary(topic, n) { const r: any = await get(openLibrarySearchUrl('', topic, n * 3)); return openLibraryCandidates(r, n); },
  async europepmc(topic, n) { const r: any = await get(europePmcSearchUrl('', topic, n * 3)); return europePmcCandidates(r, n); },
  async wikimedia_commons(topic, n) { const r: any = await get(commonsSearchUrl('', topic, n * 4)); return commonsCandidates(r, n); },
};

function quality(c: Candidate, trust: number) {
  let q = trust;
  if (!c.summary || c.summary.length < 120) q -= 15;
  if ((c.content || '').length < 300) q -= 10;
  if (c.authors && c.authors.length) q += 3;
  if (c.published_at) q += 2;
  return Math.max(0, Math.min(100, Math.round(q)));
}

// Only the service role may call this. The bearer is accepted when it equals the
// key injected into this function, or when it passes a real admin call against
// the project (which only a service key can). That keeps the cron working across
// key rotations and the legacy-JWT / sb_secret changeover, without trusting the
// caller's say-so.
async function isServiceCaller(req: Request, supabaseUrl: string, serviceKey: string) {
  const token = (req.headers.get('Authorization') || '').replace(/^Bearer\s+/i, '').trim();
  if (!token || token.length < 32) return false;
  if (token === serviceKey) return true;
  try {
    const r = await fetch(`${supabaseUrl}/auth/v1/admin/users?per_page=1`, { headers: { apikey: token, Authorization: `Bearer ${token}` } });
    return r.status === 200;
  } catch { return false; }
}

Deno.serve(async (req) => {
  if (req.method !== 'POST') return json({ error: 'method_not_allowed' }, 405);
  const supabaseUrl = Deno.env.get('SUPABASE_URL')!, serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
  if (!(await isServiceCaller(req, supabaseUrl, serviceKey))) return json({ error: 'forbidden' }, 403);
  const body = await req.json().catch(() => ({}));
  // Small batches: the Edge runtime's CPU budget allows roughly a dozen embeddings
  // per invocation, so the cron calls this every 15 minutes with a small budget
  // rather than hourly with a large one.
  const budget = Math.max(2, Math.min(Number(body.budget) || 8, 120));
  // Edge Functions have a hard CPU and wall-clock budget; embedding is the costly
  // part. Stop discovering new sources after this and write the tally, so a run
  // that gets cut off still leaves an accurate record. The next run continues.
  const DEADLINE_MS = 40_000, t0 = Date.now();
  // Embeddings made this run and the milliseconds they took (model.run is synchronous CPU work, so its wall time is
  // the CPU it cost). Over EMBED_MS_BUDGET the run stops like the deadline does; the note says which one stopped it.
  let embeds = 0, embedMs = 0;
  const outOfTime = () => Date.now() - t0 > DEADLINE_MS || embedMs > EMBED_MS_BUDGET;
  const sb = createClient(supabaseUrl, serviceKey, { auth: { persistSession: false } });
  // @ts-ignore Supabase.ai is provided by the Edge runtime
  const model = new Supabase.ai.Session('gte-small');

  const { data: run } = await sb.from('olo_ingest_runs').insert({ note: body.source || 'manual' }).select().single();
  // Least recently run first, so no source is starved when a run is cut short.
  const { data: sources } = await sb.from('olo_sources').select('*').eq('enabled', true).order('last_run_at', { ascending: true, nullsFirst: true });
  const stats = { fetched: 0, added: 0, skipped: 0, failed: 0, linked: 0 };
  // Why things failed, per source, written into the run note at the end (see runlog.ts).
  const errors: RunError[] = [];
  const fail = (slug: string, e: unknown) => { stats.failed++; errors.push({ slug, message: e instanceof Error ? e.message : String(e) }); };
  let cutShort = false;
  // The step in progress, for the checkpoint note (runlog.ts stepNote); cleared before the final write.
  let step = '';
  // The clauses the run note is made of (runlog.ts composeNote), filled in as the run goes.
  let gapNote = '', recheckNote = '', sightings = 0, stubs = 0, withEmail = 0, courtRecords = 0;
  // A source that failed each of the last few finished runs rests, except for one probe an hour (runlog.ts restingSources).
  // Read REST_WINDOW runs, not four: with four, the four-of-six rule (gutendex, 28 November 2026) never saw six runs live.
  const { data: recentRuns } = await sb.from('olo_ingest_runs').select('note').not('finished_at', 'is', null).order('started_at', { ascending: false }).limit(REST_WINDOW);
  const resting = restingSources((recentRuns || []).map((r: any) => r.note), (sources || []).map((s: Source) => s.slug), new Date());
  const noteSoFar = () => composeNote({ source: body.source || 'manual', gap: gapNote, recheck: recheckNote, sightings, stubs, withEmail, courtRecords, resting: restingNote(resting), cutShort, embeddings: embedNote(embeds, embedMs, EMBED_MS_BUDGET), step: stepNote(step, Date.now() - t0), errors });
  // Counts and the note so far, so a run the runtime kills still leaves an accurate record (closed by run_olo_ingest, sql/001).
  const checkpoint = () => sb.from('olo_ingest_runs').update({ ...stats, note: noteSoFar() }).eq('id', run?.id);

  // How many atoms a source added today; a source over the daily cap is skipped until tomorrow.
  const addedToday = new Map<string, number>();
  async function overCap(src: Source) {
    if (!addedToday.has(src.id)) {
      const { count: n } = await sb.from('olo_atoms').select('id', { count: 'exact', head: true }).eq('source_id', src.id).gte('created_at', new Date().toISOString().slice(0, 10));
      addedToday.set(src.id, n || 0);
    }
    return (addedToday.get(src.id) || 0) >= DAILY_CAP;
  }

  const embed = async (title: string, summary: string, content: string): Promise<number[]> => {
    const t = Date.now();
    try { return await model.run((title + '. ' + (summary || content)).slice(0, EMBED_CHARS), { mean_pool: true, normalize: true }); }
    finally { embeds++; embedMs += Date.now() - t; }
  };

  // Insert one atom with provenance and trust, link it, and score it and the neighbours that now agree with it.
  // Returns the new id, or null when it was a duplicate or could not be stored. `pre` reuses the embedding and
  // neighbours the duplicate check already computed; `normHash` is dedup.ts normKey hashed (sql/009).
  async function store(src: Source, c: Candidate, title: string, summary: string, content: string, hash: string, normHash?: string, pre?: { emb: number[]; nb: any[] }): Promise<string | null> {
    const emb: number[] = pre ? pre.emb : await embed(title, summary, content);
    const row = { source_id: src.id, external_id: c.external_id || null, url: c.url, title, summary: summary || null, content: content || null, lang: c.lang || 'en', licence: c.licence || src.licence, authors: c.authors || null, published_at: c.published_at || null, content_hash: hash, quality: quality({ ...c, summary, content }, src.trust), tokens: Math.round((title + summary + content).length / 4), embedding: emb,
      // sql/002: time and provenance. A fact is assumed to hold from its publication date; observed_at is now.
      valid_from: c.published_at || null, source_revision: c.source_revision || null, doi: c.doi || null, pmid: c.pmid || null, observed_at: new Date().toISOString(),
      // sql/009: the normalised-text hash the duplicate check looks up.
      norm_hash: normHash || null };
    const schemaMiss = (e: any) => !!e && /column|schema cache/i.test(e.message || '');
    let { data: atom, error } = await sb.from('olo_atoms').insert(row).select('id').single();
    if (schemaMiss(error)) {
      // sql/009 not run yet: store without norm_hash.
      const { norm_hash: _n, ...pre009 } = row;
      ({ data: atom, error } = await sb.from('olo_atoms').insert(pre009).select('id').single());
    }
    if (error || !atom) {
      // Older schema (sql/002 not run yet): store without the new columns rather than lose the atom.
      if (schemaMiss(error)) {
        const { valid_from: _v, source_revision: _r, doi: _d, pmid: _p, observed_at: _o, norm_hash: _n, ...legacy } = row;
        const again = await sb.from('olo_atoms').insert(legacy).select('id').single();
        if (again.error || !again.data) return null;
        return again.data.id;
      }
      return null;
    }
    const nb = pre ? pre.nb : (await sb.rpc('olo_neighbours', { p_embedding: emb, p_exclude: atom.id, p_k: LINK_K })).data;
    const near = (nb || []).filter((x: any) => x.sim >= MIN_LINK);
    const links = near.flatMap((x: any) => [{ from_atom: atom.id, to_atom: x.id, relation: 'similar', weight: x.sim }, { from_atom: x.id, to_atom: atom.id, relation: 'similar', weight: x.sim }]);
    if (links.length) { const { error: le } = await sb.from('olo_links').upsert(links, { onConflict: 'from_atom,to_atom,relation', ignoreDuplicates: true }); if (!le) stats.linked += links.length; }
    // Score: this atom, and the close neighbours whose agreement count may have risen (sql/002; ignored on the older schema).
    await sb.rpc('olo_rescore_atom', { p_id: atom.id }).then(() => {}, () => {});
    for (const x of near.filter((x: any) => x.sim >= AGREE).slice(0, 5)) await sb.rpc('olo_rescore_atom', { p_id: x.id }).then(() => {}, () => {});
    addedToday.set(src.id, (addedToday.get(src.id) || 0) + 1);
    return atom.id;
  }

  // Cross-source duplicates (dedup.ts): stored atoms that could be the same as this candidate, oldest first.
  // Identifier and normalised-hash lookups are indexed and cheap; any that fails (older schema) is just empty.
  const POOL_COLS = 'id, source_id, url, title, summary, content, doi, pmid, status, created_at';
  async function dedupPool(doi: string | null, pmid: string | null, normHash: string): Promise<DedupExisting[]> {
    const qs = [];
    if (doi) qs.push(sb.from('olo_atoms').select(POOL_COLS).eq('doi', doi).neq('status', 'superseded').order('created_at').limit(5));
    if (pmid) qs.push(sb.from('olo_atoms').select(POOL_COLS).eq('pmid', pmid).neq('status', 'superseded').order('created_at').limit(5));
    qs.push(sb.from('olo_atoms').select(POOL_COLS).eq('norm_hash', normHash).neq('status', 'superseded').order('created_at').limit(5));
    const rows = (await Promise.all(qs)).flatMap((r: any) => (r.error ? [] : r.data || []));
    return [...new Map(rows.map((r: any) => [r.id, r])).values()].sort((a: any, b: any) => String(a.created_at).localeCompare(String(b.created_at))) as DedupExisting[];
  }
  // Record a duplicate as a sighting of the stored atom (sql/009). False when that is not possible (sql/009 not run),
  // in which case the caller stores the atom as before rather than lose the second source.
  async function sight(atomId: string, src: Source, c: Candidate, reason: string, score: number): Promise<boolean> {
    const { error } = await sb.rpc('olo_record_sighting', { p_atom: atomId, p_source: src.id, p_url: c.url, p_external_id: c.external_id || null, p_doi: normDoi(c.doi), p_pmid: normPmid(c.pmid), p_title: clean(c.title).slice(0, 300), p_licence: c.licence || src.licence || null, p_reason: reason, p_similarity: score });
    if (error) return false;
    sightings++;
    return true;
  }

  // Insert candidates for one source: clean, hash, refuse duplicates, embed, insert, link. Returns how many were added.
  // withSentenceSpaces runs on every source's summary and content (27 December 2026): a paragraph break lost in a
  // data.gov, Internet Archive, Wikinews or Wikipedia text glues two sentences as it did in paper abstracts (text.ts).
  // The paper connectors already apply it before the heading rule; a second pass adds nothing.
  async function ingest(src: Source, cands: Candidate[]): Promise<number> {
    stats.fetched += cands.length;
    let addedHere = 0;
    if (cands.length && await overCap(src)) { errors.push({ slug: src.slug, message: `daily cap of ${DAILY_CAP} atoms reached; skipped ${cands.length}` }); stats.skipped += cands.length; return 0; }
    for (const c of cands) {
      if (outOfTime()) { cutShort = true; break; }
      try {
        const title = clean(c.title).slice(0, 300), summary = clean(withSentenceSpaces(c.summary || '')).slice(0, 1000), content = clean(withSentenceSpaces(c.content || '')).slice(0, MAX_CONTENT);
        if (!title || !/^https:\/\//.test(c.url)) { stats.skipped++; continue; }
        // A body that says nothing beyond the title (a file name, one word repeated, a tag list) is not knowledge: skip it before it costs an embedding.
        if (isStub(title, summary, content, c.authors)) { stats.skipped++; stubs++; continue; }
        // No personal data: a description that carries an email address is a contact line or a notice, never a fact about the item.
        if (hasEmailAddress(title, summary, content)) { stats.skipped++; withEmail++; continue; }
        // No personal data either way: a court order names private people as parties and accused (text.ts, isCourtRecord).
        if (isCourtRecord(title, summary, content)) { stats.skipped++; courtRecords++; continue; }
        const hash = await sha256(title + '\n' + summary + '\n' + content);
        const { data: dup } = await sb.from('olo_atoms').select('id, source_id, url').or(`content_hash.eq.${hash},url.eq.${c.url}`).limit(1);
        if (dup && dup.length) {
          // Byte-identical text from another source: keep that source as a sighting (best effort; skipped either way, as before).
          if (dup[0].source_id !== src.id && dup[0].url !== c.url) await sight(dup[0].id, src, c, 'same_text', 1);
          stats.skipped++; continue;
        }
        // Cross-source duplicate check: identifiers and normalised text first, then the closest neighbours by embedding.
        const doi = normDoi(c.doi), pmid = normPmid(c.pmid);
        const normHash = await sha256(normKey(title, bodyOf({ summary, content })));
        const me = { source_id: src.id, url: c.url, title, summary, content, doi, pmid };
        let verdict = decide(me, await dedupPool(doi, pmid, normHash));
        let pre: { emb: number[]; nb: any[] } | undefined;
        if (verdict.action === 'insert') {
          const emb = await embed(title, summary, content);
          const { data: nb } = await sb.rpc('olo_neighbours', { p_embedding: emb, p_exclude: '00000000-0000-0000-0000-000000000000', p_k: LINK_K });
          pre = { emb, nb: nb || [] };
          const close = pre.nb.filter((x: any) => x.sim >= NEAR_EMBED).map((x: any) => x.id);
          if (close.length) {
            const { data: rows } = await sb.from('olo_atoms').select(POOL_COLS).in('id', close).order('created_at');
            verdict = decide(me, (rows || []) as DedupExisting[]);
          }
        }
        if (verdict.action === 'duplicate' && await sight(verdict.of, src, c, verdict.reason, verdict.score)) { stats.skipped++; continue; }
        const id = await store(src, c, title, summary, content, hash, normHash, pre);
        if (!id) { stats.failed++; continue; }
        stats.added++; addedHere++;
        await checkpoint();
      } catch (e) { fail(src.slug, e); }
    }
    if (addedHere) { src.atoms = (src.atoms || 0) + addedHere; await sb.from('olo_sources').update({ atoms: src.atoms }).eq('id', src.id); }
    return addedHere;
  }

  // Re-check: read the oldest-observed Wikipedia and Wikidata atoms at their source again. Unchanged: observed_at moves
  // forward. Changed text: the old atom becomes history (status superseded, its url the permalink of its revision,
  // valid_to today) and the new text is stored as a new atom that points back. Page gone, or no longer an article: the
  // old atom becomes history the same way, with no successor (recheck.ts, retireUpdate). Nothing is ever overwritten or
  // deleted. Every atom in the batch leaves the queue one way or another; one that could not be read is the only kind
  // that stays, and it is counted as a failure in the run note so a source outage shows.
  async function recheck(src: Source) {
    const { data: batch } = await sb.rpc('olo_recheck_batch', { p_slug: src.slug, p_n: RECHECK_N });
    if (!Array.isArray(batch) || !batch.length) return;
    let same = 0, changed = 0, withdrawn = 0;
    async function keep(old: any, revision?: string | null) {
      same++;
      await sb.from('olo_atoms').update({ observed_at: new Date().toISOString(), source_revision: revision || old.source_revision || null }).eq('id', old.id);
    }
    async function retire(old: any) {
      const r = await sb.from('olo_atoms').update(retireUpdate(src.slug, old)).eq('id', old.id);
      if (r.error) { fail(src.slug + ' (recheck)', r.error.message); return; }
      await sb.rpc('olo_rescore_atom', { p_id: old.id });  // credibility takes the superseded penalty (sql/002)
      withdrawn++;
    }
    for (const old of batch) {
      if (outOfTime()) { cutShort = true; break; }
      try {
        let c: Candidate | null = null, revision: string | undefined;
        if (src.slug === 'wikipedia' || src.slug === 'wikipedia_es') {
          const lang = src.slug === 'wikipedia_es' ? 'es' : 'en';
          const title = decodeURIComponent(String(old.url).split('/wiki/')[1] || old.title).replace(/_/g, ' ');
          let page: any;
          try { page = await get(wikiSummaryUrl(lang, title)); } catch (e) {
            if (!isNotFound(e)) throw e;
            const state = wikiPageState(await get(wikiPageStateUrl(lang, title)));
            if (state.state === 'gone') { await retire(old); continue; }
            if (state.state !== 'at' || state.title === title) throw e;
            page = await get(wikiSummaryUrl(lang, state.title));  // the title moved: read it where it is now
          }
          revision = page?.revision ? String(page.revision) : undefined;
          c = wikiCandidate(page, lang);
        } else if (src.slug === 'wikidata') {
          const id = String(old.external_id);
          const e: any = await get(wikidataEntitiesUrl([id]));
          const state = wikidataEntityState(e, id);
          if (state.state === 'gone') { await retire(old); continue; }
          revision = state.revision;
          c = (await wikidataWithFacts(e, [id], 1))[0] || null;
        }
        if (!c) {
          // The page is there but is not an article to quote any more (a redirect, a disambiguation page, a stub, an item
          // without a description). At the revision we stored it from, nothing changed; otherwise the text we hold is history.
          if (revision && old.source_revision && revision === String(old.source_revision)) await keep(old, revision); else await retire(old);
          continue;
        }
        const title = clean(c.title).slice(0, 300), summary = clean(withSentenceSpaces(c.summary || '')).slice(0, 1000), content = clean(withSentenceSpaces(c.content || '')).slice(0, MAX_CONTENT);
        const hash = await sha256(title + '\n' + summary + '\n' + content);
        const plan = planRecheck(old, { hash, revision: c.source_revision });
        if (plan.action === 'same') { await keep(old, c.source_revision); continue; }
        // changed: the old row keeps its text under a permalink; the new text takes the live url
        const oldUrl = permalink(src.slug, String(old.url), old.source_revision ? String(old.source_revision) : null);
        const moved = await sb.from('olo_atoms').update({ url: oldUrl }).eq('id', old.id);
        if (moved.error) { fail(src.slug + ' (recheck)', moved.error.message); continue; }
        // No duplicate check here: a changed page is always stored as the new atom its old one points to.
        const id = await store(src, { ...c, url: String(old.url) }, title, summary, content, hash, await sha256(normKey(title, bodyOf({ summary, content }))));
        if (!id) { await sb.from('olo_atoms').update({ url: String(old.url) }).eq('id', old.id); continue; }
        await sb.rpc('olo_supersede', { p_old: old.id, p_new: id });
        changed++; stats.added++;
      } catch (e) { fail(src.slug + ' (recheck)', e); }
    }
    if (same || changed || withdrawn) recheckNote += ` (${src.slug} re-check: ${same} unchanged, ${changed} updated${withdrawn ? `, ${withdrawn} withdrawn` : ''})`;
  }

  // 1. Gap filling: the most-asked open topic, searched across the sources that can search.
  const searchable = (sources || []).filter((s: Source) => search[s.slug] && !resting.has(s.slug));
  if (budget >= 6 && searchable.length) {
    const { data: gap } = await sb.rpc('olo_next_gap');
    if (gap && gap.topic) {
      const gapBudget = Math.max(2, Math.floor(budget / 3));
      const perSrc = Math.max(1, Math.ceil(gapBudget / searchable.length));
      let gapAdded = 0, gapFetched = 0;
      for (const src of searchable) {
        if (outOfTime() || gapAdded >= gapBudget) break;
        let cands: Candidate[] = [];
        step = `${src.slug} gap search`; await checkpoint();
        try { cands = await search[src.slug](gap.topic, perSrc); } catch (e) { fail(src.slug + ' (gap search)', e); continue; }
        gapFetched += cands.length;
        gapAdded += await ingest(src, cands.slice(0, gapBudget - gapAdded));
      }
      await sb.from('olo_gaps').update({ tries: (gap.tries || 0) + 1, last_tried_at: new Date().toISOString(), atoms_added: gapAdded, ...(gapAdded > 0 ? { filled_at: new Date().toISOString() } : {}) }).eq('id', gap.id);
      gapNote = ` (gap "${gap.topic}": ${gapAdded} added of ${gapFetched} found)`;
      await checkpoint();
    }
  }

  // 2. Re-checks at the source (sql/002): a few atoms per run, so every Wikipedia and Wikidata atom is re-read within weeks.
  if (budget >= 6) {
    for (const src of (sources || []).filter((s: Source) => ['wikipedia', 'wikipedia_es', 'wikidata'].includes(s.slug))) {
      if (outOfTime()) { cutShort = true; break; }
      step = `${src.slug} re-check`; await checkpoint();
      await recheck(src);
      await checkpoint();
    }
  }

  // 3. The random walk through every enabled source, as before.
  const perSource = Math.max(1, Math.floor(budget / Math.max(1, (sources || []).length)));
  for (const src of sources || []) {
    if (outOfTime()) { cutShort = true; break; }
    const fn = discover[src.slug]; if (!fn) continue;
    // Resting: not asked, and last_run_at stays as it was, because this was not an attempt.
    if (resting.has(src.slug)) continue;
    let cands: Candidate[] | null = null;
    step = src.slug; await checkpoint();
    try { cands = await fn(perSource, src); } catch (e) { fail(src.slug, e); }
    if (cands) await ingest(src, cands);
    // An attempt is a run, whether or not the source answered. Until 17 November 2026 a source whose call failed kept
    // its old last_run_at, so it was first in the queue again next time; with arXiv and gutendex both allowed 20 s
    // (fetchTimeoutMs), two timeouts at the head of the queue were the whole 40 s deadline, and 3 of 12 runs that
    // morning ended with 0 or 1 atoms and "time budget reached" before any other source was asked. The failure itself
    // stays in the run note (errors clause); the source goes to the back of the queue for the next run.
    await sb.from('olo_sources').update({ last_run_at: new Date().toISOString() }).eq('id', src.id);
    await checkpoint();
    if (cutShort) break;
  }
  step = '';
  await sb.from('olo_ingest_runs').update({ ...stats, finished_at: new Date().toISOString(), note: noteSoFar() }).eq('id', run?.id);
  await sb.rpc('olo_snapshot');
  return json({ ok: true, run: run?.id, ...stats });
});
