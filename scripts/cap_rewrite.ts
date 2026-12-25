// Writes sql/039_capped_text_rewrite.sql: the stored atoms whose title or content the ingester cut with a bare slice
// (300 and 8,000 characters) before capText (functions/olo-ingest/text.ts) existed, cut again at a sentence end or
// a word boundary. The new text is always a prefix of the stored one, so the SQL keeps only how many characters of
// each field to keep, guarded by the content_hash the atom carries now.
//
//   deno run --allow-read --allow-write scripts/cap_rewrite.ts atoms.json [out.sql]
//
// atoms.json is a list of {id, source, title, summary, content, content_hash} read from the public read API
// (olo_atoms, every atom whose title is 300 UTF-16 units or whose content is 8,000, the units the ingester counted). Read only; nothing is written to
// the database from here.
import { capText } from '../functions/olo-ingest/text.ts';

const TITLE_MAX = 300, CONTENT_MAX = 8000; // the caps in functions/olo-ingest/index.ts

type Atom = { id: string; source: string; title: string; summary: string | null; content: string | null; content_hash: string };

async function sha256(s: string) { const b = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(s)); return Array.from(new Uint8Array(b)).map(x => x.toString(16).padStart(2, '0')).join(''); }
const chars = (s: string) => [...s].length; // Postgres left() counts code points, not UTF-16 units

/** What capText gives a field stored cut at exactly `max` characters (one more character lets it read the cut as a cut). */
export function recap(stored: string, max: number): string {
  return stored.length >= max ? capText(stored + 'x', max) : stored;
}

if (import.meta.main) {
  const [inp, out = 'sql/039_capped_text_rewrite.sql'] = Deno.args;
  const atoms: Atom[] = JSON.parse(await Deno.readTextFile(inp));
  const rows: string[] = [];
  const by: Record<string, number> = {};
  let titles = 0, contents = 0;
  for (const a of atoms.sort((x, y) => x.id.localeCompare(y.id))) {
    const title = a.title || '', content = a.content || '';
    if (await sha256(title + '\n' + (a.summary || '') + '\n' + content) !== a.content_hash) { console.error(`hash formula does not match ${a.id}; left out`); continue; }
    const t = recap(title, TITLE_MAX), c = recap(content, CONTENT_MAX);
    if (t === title && c === content) continue;
    if (!title.startsWith(t) || !content.startsWith(c) || !t || !c) throw new Error(`not a prefix: ${a.id}`);
    if (t !== title) titles++;
    if (c !== content) contents++;
    by[a.source] = (by[a.source] || 0) + 1;
    rows.push(`  ('${a.id}', '${a.content_hash}', ${chars(t)}, ${a.content === null ? 'null' : chars(c)})`);
  }
  const sources = Object.entries(by).sort((x, y) => y[1] - x[1]).map(([s, n]) => `${s} ${n}`).join(', ');
  const sql = `-- Olo Commons: titles and contents the ingester cut in the middle of a word, cut again at a sentence end.
--
-- Run in the Supabase SQL editor (project bfldflbkebyapfagsxnr) after sql/038.
-- Safe to run again: every update is guarded by the atom's content_hash as it
-- was when this file was written, so the second run changes nothing, and an
-- atom that has changed since is left alone. Nothing here weakens
-- SECURITY.md: no table changes, RLS stays on, nothing is deleted.
--
-- Why: until 25 December 2026 the ingester cut title (300 characters) and
-- content (8,000) with a bare slice, so a long Wikinews article, Internet
-- Archive description or Data.gov record stopped wherever the count ran out,
-- often inside a word ("... by RT-PCR. Journa"). capText
-- (functions/olo-ingest/text.ts) now ends a long text after its last
-- sentence end, or at a word boundary. Written by scripts/cap_rewrite.ts from
-- the atoms of the live Commons of 2026-12-25 at the cap: ${rows.length} rewritten
-- (${sources}; ${contents} contents, ${titles} titles). The new text is always the
-- start of the stored one, so each row keeps only how many characters of
-- the title and the content stay.
--
-- content_hash is sha256 of title, summary and content joined by newlines,
-- computed again the same way; an atom whose new text another atom already
-- holds is left alone, as in sql/034 to sql/038. norm_hash (sql/009), the
-- embedding and tsv (title and summary; titles change only where cut) are
-- left as they are.

begin;
create temporary table olo_capped_rewrite (id uuid primary key, old_hash text not null, title_chars int not null, content_chars int) on commit drop;

insert into olo_capped_rewrite values
${rows.join(',\n')};

-- Look before changing: how many stored atoms still carry the hash this file was written against. Expect ${rows.length} the first time and 0 after.
select count(*) as to_rewrite from public.olo_atoms a join olo_capped_rewrite r on r.id = a.id and r.old_hash = a.content_hash;

with n as (
  select a.id, left(a.title, r.title_chars) as title, a.summary,
         case when a.content is null then null else left(a.content, r.content_chars) end as content
  from public.olo_atoms a join olo_capped_rewrite r on r.id = a.id and r.old_hash = a.content_hash
), h as (
  select n.*, encode(sha256(convert_to(n.title || E'\\n' || coalesce(n.summary, '') || E'\\n' || coalesce(n.content, ''), 'UTF8')), 'hex') as hash from n
)
update public.olo_atoms a
set title = h.title, content = h.content, content_hash = h.hash
from h
where a.id = h.id
  and not exists (select 1 from public.olo_atoms o where o.id <> a.id and o.content_hash = h.hash);

-- Check: none of them still carries the old hash. Expect 0.
select count(*) as still_old from public.olo_atoms a join olo_capped_rewrite r on r.id = a.id and r.old_hash = a.content_hash;
commit;
`;
  await Deno.writeTextFile(out, sql);
  console.log(`${rows.length} atoms (${sources}); ${contents} contents, ${titles} titles -> ${out}`);
}
