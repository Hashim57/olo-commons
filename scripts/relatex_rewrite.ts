// Olo Commons: write the SQL that gives stored paper abstracts the text the
// ingester's current LaTeX reader would store today.
//
// Why: delatex (functions/olo-ingest/text.ts) learns new commands from time
// to time (18 December 2026: delimiters, sizes, bare font commands, variant
// Greek letters, citation keys; OpenAlex and DOAJ abstracts started going
// through it the same day). The atoms stored before such a change keep the
// old reading ("langle k^2rangle", "mathcal O(M)", "$\ensuremath{\pi}$"),
// and no SQL regular expression can tell "k\rangle" from "wrangle" once the
// backslash is gone. So this script reads each paper again from its source,
// runs the ingester's reading as it is now (and, to count how many of the
// stored texts a known earlier reader wrote, as it was: the modules of an
// earlier commit, given with --old), and emits one update per atom whose
// new reading differs from what is stored. An arXiv version never changes
// its abstract; an OpenAlex or DOAJ record can, so those are taken only when
// an earlier pipeline gives the stored text from today's record or the title
// is still the stored one. Each update is guarded by the stored content_hash,
// so it applies once and never to an atom that has changed since.
//
// Reads only public endpoints: the Commons through olo_export (anon key),
// export.arxiv.org, api.openalex.org and doaj.org. Writes nothing but the
// SQL file. Run from the repository root:
//
//   git show main:functions/olo-ingest/text.ts > /tmp/old/text.ts   (and the other modules)
//   deno run --allow-net --allow-read --allow-write scripts/relatex_rewrite.ts \
//     --anon-key "$SUPABASE_ANON_KEY" --old /tmp/old,/tmp/older --out sql/038_latex_rewrite.sql
//
// --old takes one directory per earlier pipeline (comma-separated): the modules of the last commit, and for
// the atoms stored before the Edge Function had delatex at all, the same modules with delatex made the identity.
// Options: --sources arxiv,openalex,doaj (default all three), --limit N (atoms
// per source, for a trial), --pace-ms 3000 (arXiv asks for 3 s between calls).

import * as newSources from '../functions/olo-ingest/sources.ts';
import * as newDoaj from '../functions/olo-ingest/doaj.ts';
import { clean as newClean } from '../functions/olo-ingest/text.ts';

// What the ingester's store() does to a candidate before hashing it (functions/olo-ingest/index.ts): clean,
// cut to the column widths, empty summary and content stored as null.
const MAX_CONTENT = 8000;
const asStored = (c: any, clean: (s: unknown) => string): Built | undefined => c && { title: clean(c.title).slice(0, 300), summary: clean(c.summary || '').slice(0, 1000) || undefined, content: clean(c.content || '').slice(0, MAX_CONTENT) || undefined };

type Atom = { id: string; source: string; url: string; title: string; summary: string | null; content: string | null; content_hash: string };
type Built = { title: string; summary?: string; content?: string };

const args = new Map<string, string>();
for (let i = 0; i < Deno.args.length; i++) if (Deno.args[i].startsWith('--')) args.set(Deno.args[i].slice(2), Deno.args[i + 1] ?? '');
const ANON = args.get('anon-key') || Deno.env.get('SUPABASE_ANON_KEY') || '';
const URL_ = args.get('supabase-url') || 'https://bfldflbkebyapfagsxnr.supabase.co';
const OLD = args.get('old') || '';
const OUT = args.get('out') || 'sql/038_latex_rewrite.sql';
const SOURCES = (args.get('sources') || 'arxiv,openalex,doaj').split(',');
const SHOW = Number(args.get('show') || 0); // print this many unmatched atoms, to see what pipeline wrote them
const LIMIT = Number(args.get('limit') || 0);
const PACE = Number(args.get('pace-ms') || 3000);
if (!ANON || !OLD) { console.error('need --anon-key and --old <dir with the earlier olo-ingest modules>'); Deno.exit(2); }

// Every earlier pipeline the stored text may have come from, oldest last: a stored text that any of them gives
// from today's source record is one this pipeline wrote, and safe to read again.
const olds: { sources: any; doaj: any; clean: (s: unknown) => string }[] = [];
for (const dir of OLD.split(',')) olds.push({ sources: await import(`file://${Deno.realPathSync(dir)}/sources.ts`), doaj: await import(`file://${Deno.realPathSync(dir)}/doaj.ts`), clean: (await import(`file://${Deno.realPathSync(dir)}/text.ts`)).clean });

const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));
// Answers are kept on disk under --cache (default .relatex-cache, never committed), so a run that arXiv's rate
// limit stops can be started again and picks up where it was without asking for the same papers twice.
const CACHE = args.get('cache') || '.relatex-cache';
await Deno.mkdir(CACHE, { recursive: true });
async function cacheKey(url: string): Promise<string> {
  const d = new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(url)));
  return `${CACHE}/${Array.from(d.slice(0, 16)).map((b) => b.toString(16).padStart(2, '0')).join('')}`;
}
async function text(url: string, accept: string): Promise<string> {
  const key = await cacheKey(url);
  try { return await Deno.readTextFile(key); } catch { /* not fetched yet */ }
  const got = await fetchText(url, accept);
  if (got !== null) await Deno.writeTextFile(key, got);
  return got ?? '';
}
// null when the host kept refusing (a rate limit or an outage): the caller counts those atoms as unfetched and goes
// on, and a later run asks again.
async function fetchText(url: string, accept: string): Promise<string | null> {
  for (let attempt = 0; attempt < 5; attempt++) {
    const r = await fetch(url, { headers: { Accept: accept, 'User-Agent': 'olo-commons relatex_rewrite (github.com/Hashim57/olo-commons)' } });
    if (r.ok) return await r.text();
    if (r.status === 404) return '';
    await r.body?.cancel();
    console.error(`${r.status} from ${url.slice(0, 80)}, attempt ${attempt + 1}`);
    if (r.status === 429 || r.status >= 500) { await sleep(30000 * (attempt + 1)); continue; }
    throw new Error(`${r.status} ${url}`);
  }
  console.error(`gave up on ${url.slice(0, 80)} for this run`);
  return null;
}

// All atoms of the three sources, through the public export (creation order, pages of 500).
async function exportAtoms(): Promise<Atom[]> {
  const out: Atom[] = []; let after = '1970-01-01T00:00:00+00:00';
  for (;;) {
    const r = await fetch(`${URL_}/rest/v1/rpc/olo_export`, { method: 'POST', headers: { apikey: ANON, Authorization: `Bearer ${ANON}`, 'Content-Type': 'application/json' }, body: JSON.stringify({ p_after: after, p_limit: 500 }) });
    const body = await r.json(); const page: Atom[] = body.atoms || [];
    for (const a of page) if (SOURCES.includes(a.source)) out.push(a);
    if (page.length < 500 || !body.next_after) break;
    after = body.next_after;
  }
  return out;
}

function externalId(a: Atom): string {
  if (a.source === 'arxiv') return a.url.replace(/^https?:\/\/arxiv\.org\/abs\//, '');
  if (a.source === 'openalex') return (a.url.match(/openalex\.org\/(W\d+)/) || [])[1] || '';
  if (a.source === 'doaj') return (a.url.match(/doaj\.org\/article\/([a-f0-9]+)/i) || [])[1] || '';
  return '';
}

const same = (b: Built | undefined, a: Atom) => !!b && b.title === a.title && (b.summary ?? null) === a.summary && (b.content ?? null) === a.content;
const differs = (b: Built | undefined, a: Atom) => !!b && !same(b, a);
// A text literal; the en and em dashes some abstracts carry ("4U 1626\u201367") are spelt as chr() calls, so the
// committed file holds none of those characters and the database still gets the abstract byte for byte.
const lit = (s: string | null | undefined) => s == null ? 'null' : `'${s.replace(/'/g, "''").replace(/[\u2013\u2014]/g, (d) => `' || chr(${d.charCodeAt(0)}) || '`)}'`;

const atoms = await exportAtoms();
console.error(`${atoms.length} atoms of ${SOURCES.join(', ')}`);
const updates: { a: Atom; n: Built }[] = []; const skipped: Record<string, number> = { unfetched: 0, oldDiffers: 0, unchanged: 0 };
let shown = 0, known = 0;
function unmatched(a: Atom, os: (Built | undefined)[]) {
  skipped.oldDiffers++;
  if (shown++ >= SHOW) return;
  const b = os[0]; const s = a.content || '', t = b?.content || ''; let i = 0; while (i < s.length && s[i] === t[i]) i++;
  console.error(`unmatched ${a.source} ${a.url}: ${b ? `content differs at ${i}: stored ${JSON.stringify(s.slice(Math.max(0, i - 30), i + 60))} / built ${JSON.stringify(t.slice(Math.max(0, i - 30), i + 60))}` : 'no candidate'}${b && b.title !== a.title ? `; title stored ${JSON.stringify(a.title)} / built ${JSON.stringify(b.title)}` : ''}${b && (b.summary ?? null) !== a.summary ? `; summary stored ${JSON.stringify((a.summary || '').slice(-50))} (${(a.summary || '').length}) / built ${JSON.stringify((b.summary || '').slice(-50))} (${(b.summary || '').length})` : ''}`);
}

// arXiv: id_list takes 50 ids per call (100 is refused); one call every PACE ms as arXiv asks.
const arxiv = atoms.filter((a) => a.source === 'arxiv' && externalId(a)).slice(0, LIMIT || undefined);
for (let i = 0; i < arxiv.length; i += 50) {
  const batch = arxiv.slice(i, i + 50);
  const xml = await text(`https://export.arxiv.org/api/query?id_list=${batch.map(externalId).join(',')}&max_results=${batch.length}`, 'application/atom+xml');
  const byId = (cands: any[], clean: (s: unknown) => string) => new Map(cands.map((c: any) => [String(c.external_id), asStored(c, clean)]));
  const oldCs = olds.map((m) => byId(m.sources.arxivCandidates(xml), m.clean)), newC = byId(newSources.arxivCandidates(xml), newClean);
  for (const a of batch) {
    const id = externalId(a); const n = newC.get(id);
    if (!n) { skipped.unfetched++; continue; }
    if (!differs(n, a)) { skipped.unchanged++; continue; }
    // An arXiv version never changes its abstract, so what the ingester reads from it today is what it would have
    // stored; the earlier pipelines are only counted, to say how many of these texts a known reader wrote.
    if (oldCs.some((m) => same(m.get(id), a))) known++; else unmatched(a, oldCs.map((m) => m.get(id)));
    updates.push({ a, n });
  }
  console.error(`arxiv ${Math.min(i + 50, arxiv.length)}/${arxiv.length}, ${updates.length} to rewrite`);
  if (i + 50 < arxiv.length) await sleep(PACE);
}

// OpenAlex: one work per call; only the atoms whose text still shows LaTeX or a written-out line break.
const LATEX_LEFT = /\\[a-zA-Z]|\$[^$]{1,200}\$|\\n[a-zA-Z ]/;
for (const a of atoms.filter((a) => a.source === 'openalex' && externalId(a) && LATEX_LEFT.test(`${a.title} ${a.content ?? ''}`)).slice(0, LIMIT || undefined)) {
  const body = await text(`https://api.openalex.org/works/${externalId(a)}`, 'application/json');
  if (!body) { skipped.unfetched++; continue; }
  const w = JSON.parse(body);
  const os = olds.map((m) => asStored(m.sources.openalexCandidates([w], 1)[0], m.clean)), n = asStored(newSources.openalexCandidates([w], 1)[0], newClean);
  if (!n) { skipped.unfetched++; continue; }
  if (!differs(n, a)) { skipped.unchanged++; continue; }
  // An OpenAlex record can change under the same id, so the rewrite needs the stored text to be one an earlier
  // pipeline gives from today's record, or at least the same title from it (W7209926929 came back as another text).
  if (os.some((o) => same(o, a))) known++; else if (n.title !== a.title) { unmatched(a, os); continue; }
  updates.push({ a, n });
  await sleep(300);
}

// DOAJ: one article per call, the same filter.
for (const a of atoms.filter((a) => a.source === 'doaj' && LATEX_LEFT.test(`${a.title} ${a.content ?? ''}`)).slice(0, LIMIT || undefined)) {
  // The DOI URL hides the article id; the search API finds the record by its DOI.
  const id = externalId(a); const doi = (a.url.match(/^https:\/\/doi\.org\/(.+)$/) || [])[1];
  const body = id
    ? await text(`https://doaj.org/api/articles/${id}`, 'application/json')
    : doi ? await text(`https://doaj.org/api/search/articles/${encodeURIComponent(`doi:"${doi}"`)}?pageSize=3`, 'application/json') : '';
  if (!body) { skipped.unfetched++; continue; }
  const parsed = JSON.parse(body);
  const recs: any[] = id ? [parsed] : (parsed.results || []);
  const pick = (mod: any) => recs.map((r) => mod.doajCandidate(r)).find((c: any) => c && c.url === a.url);
  const os = olds.map((m) => asStored(pick(m.doaj), m.clean)), n = asStored(pick(newDoaj), newClean);
  if (!n) { skipped.unfetched++; continue; }
  if (!differs(n, a)) { skipped.unchanged++; continue; }
  if (os.some((o) => same(o, a))) known++; else if (n.title !== a.title) { unmatched(a, os); continue; }
  updates.push({ a, n });
  await sleep(500);
}

console.error(`rewrite ${updates.length} (${known} of them texts an earlier pipeline gives from today's record); skipped ${JSON.stringify(skipped)}`);
const counts: Record<string, number> = {};
for (const u of updates) counts[u.a.source] = (counts[u.a.source] || 0) + 1;

const today = new Date().toISOString().slice(0, 10);
const lines: string[] = [];
lines.push(`-- Olo Commons: the LaTeX left in stored paper abstracts, read again.
--
-- Run in the Supabase SQL editor (project bfldflbkebyapfagsxnr) after sql/037.
-- Safe to run again: every update is guarded by the atom's content_hash as it
-- was when this file was written, so the second run changes nothing, and an
-- atom that has changed since is left alone. Nothing here weakens
-- SECURITY.md: no table changes, RLS stays on, nothing is deleted.
--
-- Why: delatex (functions/olo-ingest/text.ts) learned on ${today} to read
-- the delimiters (\\langle, \\rangle, \\lvert, \\lfloor), the sizes (\\left,
-- \\bigl), a font command written without braces (\\mathcal O), the variant
-- Greek letters (\\varepsilon), braceless fractions (\\tfrac12), citation keys
-- and ties; and OpenAlex and DOAJ abstracts started going through it. The
-- atoms stored before kept the old reading ("langle k^2rangle", "mathcal
-- O(M)", "$\\ensuremath{\\pi}$"), and no regular expression can tell
-- "k\\rangle" from "wrangle" once the backslash is gone, so each of these
-- papers was read again from its source (export.arxiv.org by the stored
-- version, api.openalex.org, doaj.org) by scripts/relatex_rewrite.ts, which
-- wrote the current pipeline's text below. An arXiv version never changes
-- its abstract; an OpenAlex or DOAJ record is taken only when an earlier
-- pipeline gives the stored text from it or its title is still the stored
-- one. Atoms rewritten: ${Object.entries(counts).map(([k, v]) => `${k} ${v}`).join(', ') || 'none'}
-- (of ${atoms.length} atoms of ${SOURCES.join(', ')} on the Commons of ${today});
-- ${known} of them are texts an earlier pipeline gives from today's record.
--
-- content_hash is sha256 of title, summary and content joined by newlines
-- (the ingester's store(), summary and content as '' when null), computed
-- again the same way; an atom whose new text another atom already holds is
-- left alone, as in sql/034 to sql/037. norm_hash (sql/009) is left as it is.
`);
lines.push('begin;');
lines.push(`create temporary table olo_latex_rewrite (id uuid primary key, old_hash text not null, title text not null, summary text, content text) on commit drop;`);
lines.push('');
for (const { a, n } of updates) {
  lines.push(`insert into olo_latex_rewrite values (${lit(a.id)}, ${lit(a.content_hash)}, ${lit(n.title)}, ${lit(n.summary)}, ${lit(n.content)});`);
}
lines.push('');
lines.push(`-- Look before changing: how many stored atoms still carry the hash this file was written against. Expect ${updates.length} the first time and 0 after.`);
lines.push(`select count(*) as to_rewrite from public.olo_atoms a join olo_latex_rewrite r on r.id = a.id and r.old_hash = a.content_hash;`);
lines.push('');
lines.push(`update public.olo_atoms a
set title = r.title,
    summary = r.summary,
    content = r.content,
    content_hash = encode(sha256(convert_to(r.title || E'\\n' || coalesce(r.summary, '') || E'\\n' || coalesce(r.content, ''), 'UTF8')), 'hex')
from olo_latex_rewrite r
where a.id = r.id
  and a.content_hash = r.old_hash
  and not exists (select 1 from public.olo_atoms o where o.id <> a.id and o.content_hash = encode(sha256(convert_to(r.title || E'\\n' || coalesce(r.summary, '') || E'\\n' || coalesce(r.content, ''), 'UTF8')), 'hex'));`);
lines.push('');
lines.push(`-- Check: none of them still carries the old hash. Expect 0.`);
lines.push(`select count(*) as still_old from public.olo_atoms a join olo_latex_rewrite r on r.id = a.id and r.old_hash = a.content_hash;`);
lines.push('commit;');
lines.push('');
await Deno.writeTextFile(OUT, lines.join('\n'));
console.error(`wrote ${OUT}`);
