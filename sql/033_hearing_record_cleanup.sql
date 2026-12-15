-- Olo Commons: remove the Government Publishing Office hearing records stored
-- from the Internet Archive as if they described the hearings.
--
-- Run in the Supabase SQL editor (project bfldflbkebyapfagsxnr) after sql/032.
-- Safe to run again: "create or replace" and a delete that finds nothing the
-- second time. Nothing here weakens SECURITY.md: no table changes, RLS stays
-- on, the new function is server-only with explicit grants and revokes, and
-- the delete is limited to the one source the rule was measured on.
--
-- Why: the Internet Archive mirrors congressional hearings from govinfo.gov
-- and copies the page's fields into the description: "Government Publishing
-- Office U.S. Congress Senate Committee on Judiciary CONFIRMATION HEARINGS ON
-- FEDERAL APPOINTMENTS Date(s) Held: 2002-05-09, 2002-05-23 107th Congress,
-- 2nd Session GPO Document Source: CHRG-107shrg86939 Superintendents of
-- Documents ID: Y 4.J 89/2 Related Items:", sometimes with the witnesses'
-- names and affiliations between the ID and "Related Items:" and the bills
-- after it. Every field is in the title, the date or the identifier already;
-- what is left names people without saying anything about the hearing. The
-- catalogue rule (sql/013) does not see these because the committee, the
-- title and the witness list put many words between the few labels. On the
-- live Commons of 15 December 2026 (24,636 atoms) exactly 13 archive_org
-- atoms stored since 27 November match (3 of them served as verified) and
-- no atom of any other source. The ingester refuses them from the same date
-- (isHearingRecord in functions/olo-ingest/text.ts); this file removes the
-- stored ones.

-- ---------------------------------------------------------------------------
-- 1. The same rule as the ingester's: the body (the longer of summary and
--    content, spaces closed up) starts with the publisher's name and carries
--    the "GPO Document Source:" field. Both signs are needed: prose that
--    names the publisher, or a citation with the field, is kept.
-- ---------------------------------------------------------------------------
create or replace function public.olo_is_hearing_record(p_summary text, p_content text)
returns boolean language sql immutable as $$
  with body as (
    select btrim(regexp_replace(case when length(coalesce(p_content, '')) >= length(coalesce(p_summary, '')) then coalesce(p_content, '') else coalesce(p_summary, '') end, '\s+', ' ', 'g')) as b
  )
  select b ~ '^Government Publishing Office\y' and b ~ '\yGPO Document Source: ' from body
$$;

revoke execute on function public.olo_is_hearing_record(text, text) from public, anon, authenticated;
grant execute on function public.olo_is_hearing_record(text, text) to service_role;

-- ---------------------------------------------------------------------------
-- 2. What would go, by source. Run this first and read it: anything other than
--    archive_org means the rule is wider than it was measured to be, and the
--    delete below is limited to archive_org for that reason. Expect
--    archive_org 13 on the Commons of 15 December 2026.
-- ---------------------------------------------------------------------------
select s.slug, count(*) as hearing_records
from public.olo_atoms a join public.olo_sources s on s.id = a.source_id
where public.olo_is_hearing_record(a.summary, a.content)
group by s.slug
order by s.slug;

-- ---------------------------------------------------------------------------
-- 3. Delete the archive_org hearing records (links go with them through the
--    foreign keys) and recount the source. Finds nothing the second time.
-- ---------------------------------------------------------------------------
delete from public.olo_atoms a
using public.olo_sources s
where s.id = a.source_id and s.slug = 'archive_org'
  and public.olo_is_hearing_record(a.summary, a.content);

update public.olo_sources s set atoms = (select count(*) from public.olo_atoms a where a.source_id = s.id);

-- ---------------------------------------------------------------------------
-- 4. Check: no archive_org hearing record is left. Expect 0.
-- ---------------------------------------------------------------------------
select count(*) as hearing_records_left
from public.olo_atoms a join public.olo_sources s on s.id = a.source_id
where s.slug = 'archive_org' and public.olo_is_hearing_record(a.summary, a.content);
