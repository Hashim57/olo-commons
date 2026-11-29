-- Olo Commons: remove the four Internet Archive atoms whose stored text is, or
-- opens with, the Archive's scan-quality notice.
--
-- Run in the Supabase SQL editor (project bfldflbkebyapfagsxnr) after sql/026.
-- Safe to run again: a delete that finds nothing the second time. Nothing here
-- weakens SECURITY.md: no table or function changes, RLS stays on.
--
-- Why: the Archive's staff append "User reported error: book is missing 79
-- pages" (or "User Reported Error: pages 382-383 missing") to the description
-- of a scan a reader has complained about. It is about the scan, not the
-- work, and it runs to the end of its description part. The ingester stored
-- it as if it were the description: of the four archive_org atoms carrying
-- one on 29 November 2026 (read through the public REST API), two had
-- nothing else in their body and were served as verified (a Bacon essay
-- collection whose whole text is "This book has at least 40 missing pages, a
-- lot of pages have been scanned twice ... 31", and the English Hymnal), and
-- two carry a real description after it. From the same date the ingester
-- cuts the notice from every part before joining them (withoutScanNotice in
-- functions/olo-ingest/text.ts), so an item whose description is only the
-- notice is a stub and is never stored, and the other two come back clean if
-- the random walk finds them again. Rewriting the four texts in place would
-- leave their content hash and embedding out of step with the text, so they
-- go instead, by exact URL and from archive_org only.

with notice(url) as (values
  ('https://archive.org/details/baconsadvancemen00bacouoft'),   -- verified; the notice and "31" are the whole body
  ('https://archive.org/details/theenglishhymnal00milfuoft'),   -- verified; the notice, "Includes indexes" and one hymn's title
  ('https://archive.org/details/anenglishgarner02arbeuoft'),    -- candidate; the notice inside the catalogue notes
  ('https://archive.org/details/frenchrennaisngland00leeuoft')  -- candidate; the notice with three missing pages listed, then the description
), gone as (
  delete from public.olo_atoms a
  using public.olo_sources s, notice
  where s.id = a.source_id and s.slug = 'archive_org' and a.url = notice.url
  returning a.id
)
select count(*) as scan_notices_removed from gone;

-- Keep the per-source count the page shows in step with the table.
update public.olo_sources s set atoms = (select count(*) from public.olo_atoms a where a.source_id = s.id);

-- Check after running: the first statement reports 4 the first time and 0 after, and
--   select count(*) from public.olo_atoms where content ~* 'user reported error';
-- returns 0.
