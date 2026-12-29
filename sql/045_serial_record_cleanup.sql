-- Olo Commons: remove the Internet Archive atoms whose stored text is a
-- library catalogue's record of a serial (a periodical, an annual, a set of
-- minutes), copied into the scan's description.
--
-- Run in the Supabase SQL editor (project bfldflbkebyapfagsxnr) after sql/044.
-- Safe to run again: "create or replace" and a delete that finds nothing the
-- second time. Nothing here weakens SECURITY.md: no table changes, RLS stays
-- on, the new function is server-only with explicit grants and revokes, and
-- the delete is limited to the one source the rule was measured on.
--
-- Why: the cataloguer's notes on a serial run into one another without a
-- stop ("Description based on: Vol. 1, no. 3 (Jan. 1889); title from cover
-- Published: Cheverly, Md. : The Society, Feb. 1991-", "Issued also in
-- French under title: Journaux de la Chambre des communes du Canada. ISSN
-- 0707-9338 Merged with its Journaux ...; to form its Journals.", "Vols. for
-- 1914/15- edited by John William Leonard SERBIB/SERLOC merged record"), so
-- the copy-note rule of sql/032, which cuts a clause, could not reach them,
-- and what they say (when the record was made, which library holds which
-- volumes, who edited which years) is not knowledge a reader could use.
-- On the live Commons of 28 December 2026 (31,076 atoms) 82 archive_org
-- atoms are of this kind, each read, and no atom of any other source. The
-- ingester refuses them from the same date (isSerialRecord in
-- functions/olo-ingest/text.ts; zeus/quality.py mirrors it).

-- ---------------------------------------------------------------------------
-- 1. The same rule as the ingester's, on the body (the longer of summary and
--    content): one strong marker, which only a cataloguer writes, is enough;
--    two different weak markers are needed, since each alone could open a
--    sentence of prose. The markers are read with their capitals.
-- ---------------------------------------------------------------------------
create or replace function public.olo_is_serial_record(p_summary text, p_content text)
returns boolean language plpgsql immutable as $$
declare
  body text;
  weak int;
begin
  body := case when length(coalesce(p_content, '')) >= length(coalesce(p_summary, '')) then coalesce(p_content, '') else coalesce(p_summary, '') end;
  body := btrim(regexp_replace(body, '\s+', ' ', 'g'));
  if body = '' then return false; end if;
  if body ~ '\m(?:SERBIB|PREMARC)/SERLOC merged record\M'
     or body ~ '\mLatest issue consulted\M'
     or body ~ '\mDescription based on\M'
     or body ~ '\mACQN: '
     or body ~ '\mIssued also in [A-Z][a-z]+(?: and [A-Z][a-z]+)? under title\M'
     or body ~ '\mVols?\. for \d'
     or body ~ '\mISSN \d{4}-\d{3}[\dX]\M'
     or body ~ '\mFormed by the union of\M'
     or body ~ '\mContinued by: ' then
    return true;
  end if;
  weak := (body ~ '\mEditors?: [A-Z\d]')::int
        + (body ~ '\mPublished(?: by)?: [A-Z]')::int
        + (body ~ '\mIssued by: [A-Z]')::int
        + (body ~ '\m(?:Imprint|Title|Sub-?title) varies\M')::int
        + (body ~ '\mSome (?:issues|vols?\.|numbers) ')::int
        + (body ~ '\mEach (?:vol\.|volume|issue|no\.) (?:issued|has) ')::int
        + (body ~ '\mTitle from (?:cover|caption|masthead)\M')::int
        + (body ~ '\mIssues? for \d')::int
        + (body ~ '\mMode of access: ')::int
        + (body ~ '\mSupersedes\M')::int
        + (body ~ '\mAbsorbed\M')::int
        + (body ~ '\m(?:Suspended publication|Publication suspended)\M')::int
        + (body ~ '\mIssued (?:jointly )?with: ?[A-Z]')::int
        + (body ~ '\mIndexed (?:in|by): ')::int
        + (body ~ '\mto form(?: its)?:? [A-Z]')::int
        + (body ~ '\mMerged with\M')::int
        + (body ~ '\mSupplements accompany\M')::int
        + (body ~ '\mHas supplements\M')::int
        + (body ~ '\mContinues: ')::int;
  return weak >= 2;
end $$;

revoke execute on function public.olo_is_serial_record(text, text) from public, anon, authenticated;
grant execute on function public.olo_is_serial_record(text, text) to service_role;

-- ---------------------------------------------------------------------------
-- 2. What would go, by source. Expect archive_org 82 on the Commons of
--    28 December 2026, a few more if some were stored before the ingester was
--    deployed, and no other source.
-- ---------------------------------------------------------------------------
select s.slug, count(*) as serial_records
from public.olo_atoms a join public.olo_sources s on s.id = a.source_id
where public.olo_is_serial_record(a.summary, a.content)
group by s.slug
order by s.slug;

-- ---------------------------------------------------------------------------
-- 3. Delete them (links go with them through the foreign keys) and recount.
-- ---------------------------------------------------------------------------
delete from public.olo_atoms a
using public.olo_sources s
where s.id = a.source_id and s.slug = 'archive_org'
  and public.olo_is_serial_record(a.summary, a.content);

update public.olo_sources s set atoms = (select count(*) from public.olo_atoms a where a.source_id = s.id) where s.slug = 'archive_org';

-- ---------------------------------------------------------------------------
-- 4. Check: none left. Expect 0.
-- ---------------------------------------------------------------------------
select count(*) as serial_records_left
from public.olo_atoms a join public.olo_sources s on s.id = a.source_id
where s.slug = 'archive_org' and public.olo_is_serial_record(a.summary, a.content);
