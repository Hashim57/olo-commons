-- Olo Commons: remove the five Internet Archive atoms whose stored text is a
-- library cataloguer's notes on the parts of a book, nothing else.
--
-- Run in the Supabase SQL editor (project bfldflbkebyapfagsxnr) after sql/045.
-- Safe to run again: a delete that finds nothing the second time. Nothing
-- here weakens SECURITY.md: no table changes, no new function, RLS stays on,
-- and the delete names five atoms of one source, each checked by reading.
--
-- Why: a MARC record cites the parts of a book by the heading each has in
-- the book and the pages it fills ('"Index auctorum": v.[2], p. [xcii]-cv',
-- '"Noticia de la vida de Don Ramon Cabrera ...": v. 1, p. [v]-xvi'), notes
-- how a work in volumes is paged ("Paged continuously"), and gives the
-- collation formula of an early printed book ("Signatures: pi² A-4M²
-- 4N²( -4N2)"). Scans whose catalogue record had no summary carry these
-- notes as their whole description, and none of them says anything about
-- the book a reader could check. Since 29 December 2026 the ingester takes
-- these notes out before it measures what a body says (PART_NOTE_RE,
-- PAGED_NOTE_RE, the collation formula and the bracketed volume number in
-- COPY_NOTE_RE, the wider CATALOGUE_NOTES_RE, all in
-- functions/olo-ingest/text.ts; zeus/quality.py mirrors them), so a record
-- that is only such notes is refused. On the live Commons of that day
-- (31,559 atoms) exactly five stored atoms, all archive_org, fall to the new
-- notes and no atom of any other source is touched; the TypeScript and the
-- Python rule name the same five. The measure itself ("what is left once the
-- notes, the physical description, the title and the authors are taken out
-- is under 40 characters") spans several functions and is not written in
-- SQL, so this file names the five by id, each read, and the delete is
-- guarded by the source and by the note that made each a stub, so that an
-- atom whose text has since changed is left alone.

-- ---------------------------------------------------------------------------
-- 1. Look before deleting. Expect the five rows below on the Commons of
--    29 December 2026, fewer if some were already removed.
--
--    3ec6e539  A law-dictionary and glossary...                 "Printed in two columns Signatures: pi² A-4M² 4N²( -4N2) Digitized at Georgetown University Law Library."
--    77c68ae7  The critical and miscellaneous prose works of    '"Some account of the life and writings of John Dryden" : v. 1, p. [1] -549 Letter of presentation tipped in, v. 1'
--              John Dryden
--    0c239526  Hobson-Jobson : a glossary of colloquial         'xlviii, 1021, [1] pages ; 23 cm "List of fuller titles of books quoted in the glossary": pages xxvii-xlvii Print reproduction'
--              Anglo-Indian words and phrases
--    66395cc8  Diccionario de etimologias de la lengua          '2 volumes 22 cm "Noticia de la vida de Don Ramon Cabrera. Escrita por ... Don Juan de Dios Gil de Lara": v. 1, p. [v]-xvi'
--              castellana
--    42e80419  Inscriptiones Hispaniae latinae                  'Vol. [2] has title: Inscriptionum Hispaniae latinarum supplementum, edidit Aemilius Hübner Paged continuously "Index auctorum": v.[2], p. [xcii]-cv ...'
-- ---------------------------------------------------------------------------
select a.id, s.slug, left(a.title, 60) as title, left(coalesce(a.content, a.summary), 120) as body
from public.olo_atoms a join public.olo_sources s on s.id = a.source_id
where s.slug = 'archive_org'
  and a.id in ('3ec6e539-7ba5-43e9-9053-34ab7985f3d0', '77c68ae7-4e6c-4429-b0dc-dc3c68cf3747', '0c239526-300b-4a1e-9c57-d690dd57096a',
               '66395cc8-f460-4061-b717-2297cf2b0b40', '42e80419-855b-424b-aa4c-1b966e99dce8')
  and (coalesce(a.content, a.summary) ~ '"[^"]{3,200}" ?: ?(v\. ?\[?\d+\]?,? ?)?(p\.|pages?) ?\[?([0-9]+|[xivlc]+)\]?'
       or coalesce(a.content, a.summary) ~ '\mSignatures ?: ')
order by a.id;

-- ---------------------------------------------------------------------------
-- 2. Delete them (links go with them through the foreign keys) and recount.
-- ---------------------------------------------------------------------------
delete from public.olo_atoms a
using public.olo_sources s
where s.id = a.source_id and s.slug = 'archive_org'
  and a.id in ('3ec6e539-7ba5-43e9-9053-34ab7985f3d0', '77c68ae7-4e6c-4429-b0dc-dc3c68cf3747', '0c239526-300b-4a1e-9c57-d690dd57096a',
               '66395cc8-f460-4061-b717-2297cf2b0b40', '42e80419-855b-424b-aa4c-1b966e99dce8')
  and (coalesce(a.content, a.summary) ~ '"[^"]{3,200}" ?: ?(v\. ?\[?\d+\]?,? ?)?(p\.|pages?) ?\[?([0-9]+|[xivlc]+)\]?'
       or coalesce(a.content, a.summary) ~ '\mSignatures ?: ');

update public.olo_sources s set atoms = (select count(*) from public.olo_atoms a where a.source_id = s.id) where s.slug = 'archive_org';

-- ---------------------------------------------------------------------------
-- 3. Check: none of the five left. Expect 0.
-- ---------------------------------------------------------------------------
select count(*) as part_note_records_left
from public.olo_atoms a
where a.id in ('3ec6e539-7ba5-43e9-9053-34ab7985f3d0', '77c68ae7-4e6c-4429-b0dc-dc3c68cf3747', '0c239526-300b-4a1e-9c57-d690dd57096a',
               '66395cc8-f460-4061-b717-2297cf2b0b40', '42e80419-855b-424b-aa4c-1b966e99dce8');
