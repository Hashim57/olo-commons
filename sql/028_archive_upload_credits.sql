-- Olo Commons: remove the eighteen Internet Archive atoms whose stored text is
-- the title and an upload credit, or an upload credit alone.
--
-- Run in the Supabase SQL editor (project bfldflbkebyapfagsxnr) after sql/027.
-- Safe to run again: a delete that finds nothing the second time. Nothing here
-- weakens SECURITY.md: no table or function changes, RLS stays on.
--
-- Why: the Archive's bulk uploaders write who made the digital copy as the
-- whole description. Public.Resource.Org describes every volume of the
-- California Code of Regulations it uploaded as the title followed by
-- "Uploaded by Public.Resource.Org. Please see our page on the California
-- Building Standards Commission for more information on these documents."
-- (14 volumes stored between 27 November and 6 December 2026, three of them
-- served as verified); Google's library scans carry "Book digitized by Google
-- from the library of Harvard University and uploaded to the Internet Archive
-- by user tpb." and nothing else (2); two more are an uploader's name with a
-- rights line or a file name. None says anything about the work that a reader
-- could check. From the same date the quality gate takes an upload credit or a
-- "please see our page" pointer out of the measure before deciding whether a
-- body is a stub (withoutUploadCredit in functions/olo-ingest/text.ts; on the
-- 2026-12-06 snapshot of 19,792 atoms the rule refuses exactly these 18 and
-- no atom of any other source), so they are never stored again. Rewriting the
-- texts in place would leave their content hash and embedding out of step
-- with the text, so they go instead, by exact URL and from archive_org only.

with credit(url) as (values
  ('https://archive.org/details/ca.ccr.02.1'),      -- candidate; California Code of Regulations, Title 2, Administration (Part 1)
  ('https://archive.org/details/ca.ccr.05.1'),      -- candidate; Title 5, Education (Part 1)
  ('https://archive.org/details/ca.ccr.13'),        -- candidate; Title 13, Motor Vehicles
  ('https://archive.org/details/ca.ccr.14.1'),      -- verified;  Title 14, Natural Resources (Part 1)
  ('https://archive.org/details/ca.ccr.14.2'),      -- verified;  Title 14, Natural Resources (Part 2)
  ('https://archive.org/details/ca.ccr.22.2'),      -- candidate; Title 22, Social Security (Part 2)
  ('https://archive.org/details/ca.ccr.25'),        -- candidate; Title 25, Housing and Community Development
  ('https://archive.org/details/ca.ccr.28'),        -- verified;  Title 28, Managed Health Care
  ('https://archive.org/details/gov.ca.ccr.08.3'),  -- candidate; Title 8, Industrial Relations (Part 3)
  ('https://archive.org/details/gov.ca.ccr.09'),    -- candidate; Title 9, Rehabilitative and Developmental Services
  ('https://archive.org/details/gov.ca.ccr.15'),    -- candidate; Title 15, Crime Prevention and Corrections
  ('https://archive.org/details/gov.ca.ccr.16'),    -- candidate; Title 16, Professional and Vocational Regulations
  ('https://archive.org/details/gov.ca.ccr.17'),    -- candidate; Title 17, Public Health
  ('https://archive.org/details/gov.ca.ccr.19'),    -- candidate; Title 19, Public Safety
  ('https://archive.org/details/JaalKaMuqabla'),    -- verified;  "This best novel is uploaded by Shaaheen Institute . All Right Reserved."
  ('https://archive.org/details/suiprincipiidir00alimgoog'),  -- candidate; the Google credit alone
  ('https://archive.org/details/lefranaisetsapa00talbgoog'),  -- verified;  the Google credit alone
  ('https://archive.org/details/BaglamukhiRahasyam1stEdition1964PitambaraPeeth')  -- candidate; a collection name, an uploader and the file name
), gone as (
  delete from public.olo_atoms a
  using public.olo_sources s, credit
  where s.id = a.source_id and s.slug = 'archive_org' and a.url = credit.url
  returning a.id
)
select count(*) as upload_credits_removed from gone;

-- Keep the per-source count the page shows in step with the table.
update public.olo_sources s set atoms = (select count(*) from public.olo_atoms a where a.source_id = s.id);

-- Check after running: the first statement reports 18 the first time and 0 after, and
--   select count(*) from public.olo_atoms where content ~* 'uploaded by public\.resource\.org';
-- returns 0.
