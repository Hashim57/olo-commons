-- Olo Commons: the bulk export keeps every link (and atom) at the edge of a page.
--
-- Run in the Supabase SQL editor (project bfldflbkebyapfagsxnr) after sql/039.
-- Safe to run again: both functions are replaced by themselves. Nothing here
-- weakens SECURITY.md: no table or policy changes, both functions stay
-- read-only and bounded, and their grants are written out again as they were.
--
-- Why (25 December 2026): olo_links_export() pages by created_at, "newer than
-- the last one you saw, 2,000 at a time". The ingester writes up to ten links
-- for a new atom in one statement, so they share one created_at. When a page
-- ended in the middle of such a group, the next page started after that
-- created_at and the rest of the group was never served. Walking the export to
-- its end on the live Commons gave 283,480 links where the table held 283,882:
-- 402 links (0.14 percent) that nobody using the bulk export could see, on 142
-- page edges. olo_export() pages atoms the same way; no two atoms share a
-- created_at today (29,614 of 29,614 were served), but two rows written by one
-- statement would, so it gets the same guard.
--
-- The change is "with ties": a page ends after the last row that shares the
-- created_at of its final row, so it can be a few rows longer than p_limit (at
-- most nine links with today's ingester) and next_after never cuts a group. A
-- reader that stops at a page shorter than p_limit, or at a null next_after,
-- works as before.

begin;

create or replace function public.olo_export(p_after timestamptz default '1970-01-01', p_limit int default 500) returns json language sql stable security definer set search_path = public as $$
  select json_build_object(
    'atoms', coalesce((select json_agg(json_build_object('id', a.id, 'title', a.title, 'summary', a.summary, 'content', a.content, 'url', a.url, 'source', s.slug, 'source_kind', s.kind, 'licence', a.licence, 'authors', a.authors, 'published_at', a.published_at, 'content_hash', a.content_hash, 'quality', a.quality, 'retrieved_at', a.retrieved_at, 'created_at', a.created_at,
                               'status', a.status, 'credibility', a.credibility, 'corroboration', a.corroboration, 'valid_from', a.valid_from, 'valid_to', a.valid_to, 'observed_at', a.observed_at, 'source_revision', a.source_revision, 'superseded_by', a.superseded_by, 'doi', a.doi) order by a.created_at)
                 from (select * from public.olo_atoms where created_at > p_after and not generated order by created_at fetch first (least(greatest(p_limit, 1), 500)) rows with ties) a join public.olo_sources s on s.id = a.source_id), '[]'::json),
    'next_after', (select max(created_at) from (select created_at from public.olo_atoms where created_at > p_after and not generated order by created_at fetch first (least(greatest(p_limit, 1), 500)) rows with ties) x),
    'licence_note', 'Each atom carries its own licence; the compilation is CC BY-SA 4.0. Attribute Olo Commons by Helius Network.'
  );
$$;
revoke all on function public.olo_export(timestamptz, int) from public;
grant execute on function public.olo_export(timestamptz, int) to anon, authenticated, service_role;

create or replace function public.olo_links_export(p_after timestamptz default '1970-01-01', p_limit int default 2000) returns json language sql stable security definer set search_path = public as $$
  with page as (
    select l.from_atom, l.to_atom, l.relation, l.weight, l.created_at from public.olo_links l
    where l.created_at > p_after order by l.created_at
    fetch first (least(greatest(p_limit, 1), 2000)) rows with ties
  )
  select json_build_object(
    'links', coalesce((select json_agg(json_build_object('from', from_atom, 'to', to_atom, 'relation', relation, 'weight', weight, 'created_at', created_at) order by created_at) from page), '[]'::json),
    'next_after', (select max(created_at) from page)
  );
$$;
revoke all on function public.olo_links_export(timestamptz, int) from public;
grant execute on function public.olo_links_export(timestamptz, int) to anon, authenticated, service_role;

commit;

-- Check: a page of one row brings its whole group (expect 1 distinct created_at, and usually 10 links).
select count(*) as links_in_page, count(distinct x->>'created_at') as distinct_times
from json_array_elements(public.olo_links_export('1970-01-01', 1)->'links') as x;
