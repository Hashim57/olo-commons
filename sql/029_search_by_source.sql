-- Olo Commons: search within chosen sources.
--
-- Run in the Supabase SQL editor (project bfldflbkebyapfagsxnr) after sql/002.
-- Safe to run again: create or replace, grants and revokes that are idempotent.
-- Nothing here weakens SECURITY.md: both functions are read-only, bounded as
-- before, and keep the grants of the functions they sit beside (olo_search_text
-- to anon and authenticated, olo_match to the service role only). RLS stays on.
--
-- Why: the read API (functions/olo-query) could search the whole Commons or
-- nothing. A caller who wants only papers ("what does PubMed say"), only the
-- encyclopaedias, or everything but one source had to ask for the maximum k
-- and throw most of it away, and a question whose answer lives in a small
-- source (DOAJ has 476 atoms against Wikidata's 3,203) often never reached
-- the top 20. These two overloads take a list of source slugs and search only
-- those atoms; the ranking, the trust fields and the limits are the same as
-- sql/002's versions, which stay in place for every caller that does not pass
-- a list. The overloads have no defaults, so PostgREST never has two
-- candidates for one call: two or three named arguments reach the old
-- functions, three or four with p_sources reach these.
--
-- olo-query sends `source` (a comma-separated list, or an array under
-- `sources`) as these slugs, lower case, letters, digits and underscores, at
-- most eight; an unknown slug matches nothing. Until this file is run, the
-- function falls back to the unfiltered search and keeps only the sources
-- asked for, so the parameter works either way and better once this is in.

-- Keyword search within sources. Same body as sql/002's olo_search_text, with
-- the atoms of the named sources only.
create or replace function public.olo_search_text(p_q text, p_k int, p_sources text[]) returns json language sql stable security definer set search_path = public as $$
  select coalesce(json_agg(json_build_object('id', a.id, 'title', a.title, 'summary', left(coalesce(a.summary, ''), 400), 'url', a.url, 'source', s.name, 'source_slug', s.slug, 'source_kind', s.kind, 'licence', a.licence, 'published_at', a.published_at, 'retrieved_at', a.retrieved_at,
           'observed_at', a.observed_at, 'valid_from', a.valid_from, 'valid_to', a.valid_to, 'status', a.status, 'credibility', a.credibility, 'corroboration', a.corroboration, 'source_revision', a.source_revision, 'rank', r.rank) order by r.rank desc), '[]'::json)
  from (select id, ts_rank(tsv, websearch_to_tsquery('english', left(coalesce(p_q, ''), 200))) as rank from public.olo_atoms
         where tsv @@ websearch_to_tsquery('english', left(coalesce(p_q, ''), 200)) and status not in ('retracted','superseded') and not generated
           and source_id in (select id from public.olo_sources where slug = any(coalesce(p_sources, '{}'::text[])))
         order by rank desc limit least(greatest(coalesce(p_k, 10), 1), 50)) r
  join public.olo_atoms a on a.id = r.id join public.olo_sources s on s.id = a.source_id;
$$;
grant execute on function public.olo_search_text(text, int, text[]) to anon, authenticated;

-- Meaning search within sources, called by olo-query with an embedding. Same
-- body as sql/002's olo_match with the atoms of the named sources only. The
-- source filter sits on the index scan, so a small source still fills its k.
create or replace function public.olo_match(p_embedding extensions.vector(384), p_k int, p_min float, p_sources text[]) returns json language sql stable security definer set search_path = public, extensions as $$
  select coalesce(json_agg(json_build_object('id', a.id, 'title', a.title, 'summary', left(coalesce(a.summary, ''), 600), 'content', left(coalesce(a.content, ''), 2000), 'url', a.url, 'source', s.name, 'source_slug', s.slug, 'source_kind', s.kind, 'licence', a.licence, 'published_at', a.published_at, 'retrieved_at', a.retrieved_at,
           'observed_at', a.observed_at, 'valid_from', a.valid_from, 'valid_to', a.valid_to, 'status', a.status, 'credibility', a.credibility, 'corroboration', a.corroboration, 'source_revision', a.source_revision, 'similarity', m.sim) order by m.sim desc), '[]'::json)
  from (select id, 1 - (embedding <=> p_embedding) as sim from public.olo_atoms
         where embedding is not null and status not in ('retracted','superseded') and not generated
           and source_id in (select id from public.olo_sources where slug = any(coalesce(p_sources, '{}'::text[])))
         order by embedding <=> p_embedding limit least(greatest(coalesce(p_k, 8), 1), 30)) m
  join public.olo_atoms a on a.id = m.id join public.olo_sources s on s.id = a.source_id
  where m.sim >= coalesce(p_min, 0.55);
$$;
revoke execute on function public.olo_match(extensions.vector, int, float, text[]) from public, anon, authenticated;
grant execute on function public.olo_match(extensions.vector, int, float, text[]) to service_role;
