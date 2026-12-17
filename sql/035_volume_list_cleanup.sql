-- Olo Commons: remove the catalogue contents notes for works in volumes that
-- the Internet Archive sent as if they described the works.
--
-- Run in the Supabase SQL editor (project bfldflbkebyapfagsxnr) after sql/034.
-- Safe to run again: "create or replace" and a delete that finds nothing the
-- second time. Nothing here weakens SECURITY.md: no table changes, RLS stays
-- on, the new function is server-only with explicit grants and revokes, and
-- the delete is limited to the one source the rule was measured on.
--
-- Why: a scanned set of volumes carries the catalogue's contents note as its
-- description: "v. 1. A-Hezekiah -- v. 2. Hi-Rossini -- v. 3. Rossmann-
-- Zwyssig -- v. 4. Supplement", "4 t. en 2 v. ; 27 cm Contiene: Vol.1: T. I
-- (1847. XI, 310 p.) -- T. II (1847. 312 p.) -- Vol.2: T. III (1848. VIII,
-- 9-306 p.)", "T.1. Das badische Oberland.--T.2. Das badische Unterland".
-- It says how the set is divided, which the catalogue page says, and nothing
-- about the work; the shelf-mark rule (sql/014) does not see it because the
-- parts hold more than four words, and the physical-description rule leaves
-- the parts as the rest. On the live Commons of 16 December 2026 (25,400
-- atoms) exactly 5 archive_org atoms match and no atom of any other source.
-- The ingester refuses them from the same date (isVolumeList in
-- functions/olo-ingest/text.ts); this file removes the stored ones.

-- ---------------------------------------------------------------------------
-- 1. The same rule as the ingester's: the body (the longer of summary and
--    content, spaces closed up) less a leading physical description (with the
--    bracketed, Spanish and "in" paginations the ingester reads since today),
--    the catalogue notes and one leading label ("Contiene:") is two or more
--    parts divided by the MARC double dash, every part starting with a volume
--    mark (v., vol., t., pt., Bd., no. with a number or a roman numeral and a
--    stop, a colon or a bracket after it; or an appendix, supplement, index
--    or atlas named as a part).
-- ---------------------------------------------------------------------------
create or replace function public.olo_is_volume_list(p_summary text, p_content text)
returns boolean language sql immutable as $$
  with body as (
    select btrim(regexp_replace(case when length(coalesce(p_content, '')) >= length(coalesce(p_summary, '')) then coalesce(p_content, '') else coalesce(p_summary, '') end, '\s+', ' ', 'g')) as b
  ), stripped as (
    -- the physical description (PHYSICAL_RE in text.ts), then the catalogue notes, leading punctuation and one label
    select regexp_replace(
             regexp_replace(
               btrim(regexp_replace(
                 regexp_replace(
                   regexp_replace(b,
                     '^(?:(?:\[?(?:\d+|[xivlc]+)\]?, )*\[?(?:\d+|[xivlc]+)\]? (?:p\.|pages?|v\.|t\.|volumes?|leaves|h\.|unnumbered (?:pages?|leaves))(?: of plates)?(?: (?:en|in) \d+(?: v\.)?)?(?:, (?:\[?(?:\d+|[xivlc]+)\]?, )*\[?(?:\d+|[xivlc]+)\]? (?:p\.|pages?|v\.|t\.|volumes?|leaves|h\.|unnumbered (?:pages?|leaves))(?: of plates)?(?: (?:en|in) \d+(?: v\.)?)?)*|volumes?|\d+ (?:volume|guide|portfolio) \((?:unpaged|\d+ p\.?)\))[^A-Za-z0-9]*(?:(?:ill\.?|illustrations|col\.|colou?r|maps?|ports?\.?|facsims?\.?|music|charts?|plates)[^A-Za-z0-9]*)*(?:\d+(?: x \d+)? cm\.?)?',
                     '', 'i'),
                   '\mIncludes? (?:bibliographical references?|bibliography|bibliographies|index(?:es)?|discography|filmography)(?: \((?:p\.|pages?)? ?[\d, -]+\))?(?: and index(?:es)?)?\.?|\mBibliography: (?:p\.|pages?) [\d, -]+\.?', ' ', 'gi'),
                 '\s+', ' ', 'g')),
               '^[^A-Za-z0-9\[]+', ''),
             '^[A-Za-z]+(?: [a-z]+){0,2}: ', '') as rest
    from body
  ), parts as (
    select btrim(p) as part
    from stripped, regexp_split_to_table(stripped.rest, '\s*--\s*') as p
    where btrim(p) <> ''
  )
  select count(*) >= 2
     and count(*) = count(*) filter (where part ~* '^(?:(?:v|vols?|t|pt|bd|no)\.? ?(?:\d+|[IVXLC]+)(?:-(?:\d+|[IVXLC]+))?(?:, pt\.? ?\d+)?(?:[.:]|(?= \())|(?:appendix|supplement|index|atlas)(?: to (?:v|vol|volume)\.? ?\d+)?[.:])')
  from parts
$$;

revoke execute on function public.olo_is_volume_list(text, text) from public, anon, authenticated;
grant execute on function public.olo_is_volume_list(text, text) to service_role;

-- ---------------------------------------------------------------------------
-- 2. What would go, by source. Run this first and read it: anything other than
--    archive_org means the rule is wider than it was measured to be, and the
--    delete below is limited to archive_org for that reason. Expect
--    archive_org 5 on the Commons of 16 December 2026.
-- ---------------------------------------------------------------------------
select s.slug, count(*) as volume_lists
from public.olo_atoms a join public.olo_sources s on s.id = a.source_id
where public.olo_is_volume_list(a.summary, a.content)
group by s.slug
order by s.slug;

-- ---------------------------------------------------------------------------
-- 3. Delete the archive_org volume lists (links go with them through the
--    foreign keys) and recount the source. Finds nothing the second time.
-- ---------------------------------------------------------------------------
delete from public.olo_atoms a
using public.olo_sources s
where s.id = a.source_id and s.slug = 'archive_org'
  and public.olo_is_volume_list(a.summary, a.content);

update public.olo_sources s set atoms = (select count(*) from public.olo_atoms a where a.source_id = s.id);

-- ---------------------------------------------------------------------------
-- 4. Check: no archive_org volume list is left. Expect 0.
-- ---------------------------------------------------------------------------
select count(*) as volume_lists_left
from public.olo_atoms a join public.olo_sources s on s.id = a.source_id
where s.slug = 'archive_org' and public.olo_is_volume_list(a.summary, a.content);
