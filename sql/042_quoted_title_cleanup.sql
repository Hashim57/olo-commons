-- Olo Commons: remove the Internet Archive atoms whose stored text is the
-- item's own title in quotation marks and the name of a collection.
--
-- Run in the Supabase SQL editor (project bfldflbkebyapfagsxnr) after sql/041.
-- Safe to run again: "create or replace" and a delete that finds nothing the
-- second time. Nothing here weakens SECURITY.md: no table changes, RLS stays
-- on, the new function is server-only with explicit grants and revokes, and
-- the delete is limited to the one source the rule was measured on.
--
-- Why: sql/019 removed the file records of the Indian scanning projects, but
-- its rule reads a stop inside the quotation marks as the end of a sentence
-- and a collection name over six words as a phrase. So "'Ujjwal Nilamani of
-- Rupa Goswami by Pt. Durga Prasad Sharma - Chaukhamba Sanskrit Pratishthan
-- Delhi'" and "Rare Books at Panini Kanya Maha Vidyalaya Varanasi, 'Raja
-- Nighantu By Indra Dev Tripathi 1982 Benaras - Krishnadas Academy'" passed.
-- On the live Commons of 26 December 2026 (30,131 atoms) 30 archive_org atoms
-- are of this kind and no atom of any other source. The ingester refuses them
-- from the same date (isQuotedTitle in functions/olo-ingest/text.ts).

-- ---------------------------------------------------------------------------
-- 1. The same rule as the ingester's: the body (the longer of summary and
--    content, read once when it is written twice) ends in one quoted run with
--    at most twelve words before it, closed by a comma, a colon or a stop; the
--    run holds at least 80 percent of the title's words (three or more) and at
--    most four others.
-- ---------------------------------------------------------------------------
create or replace function public.olo_is_quoted_title(p_title text, p_summary text, p_content text)
returns boolean language plpgsql immutable as $$
declare
  body text;
  h int;
  m text[];
  inside text[];
  named text[];
begin
  body := case when length(coalesce(p_content, '')) >= length(coalesce(p_summary, '')) then coalesce(p_content, '') else coalesce(p_summary, '') end;
  body := btrim(regexp_replace(body, '\s+', ' ', 'g'));
  h := (length(body) - 1) / 2;
  if length(body) > 40 and substr(body, h + 1, 1) = ' ' and left(body, h) = substr(body, h + 2) then body := left(body, h); end if;
  m := regexp_match(body, '^(.*[,:;.])?\s*(?:''([^"“”]{3,})''|"([^"“”]{3,})"|‘([^‘’]{3,})’|“([^“”]{3,})”)\s*[.,]?$');
  if m is null then return false; end if;
  inside := array(select t[1] from regexp_matches(lower(coalesce(m[2], m[3], m[4], m[5])), '[[:alnum:]]+', 'g') as t);
  named := array(select distinct t[1] from regexp_matches(lower(coalesce(p_title, '')), '[[:alnum:]]+', 'g') as t);
  if cardinality(named) < 3 or (select count(*) from regexp_matches(coalesce(m[1], ''), '[[:alnum:]]+', 'g')) > 12 then return false; end if;
  return (select count(*) from unnest(named) w where w = any (inside)) >= cardinality(named) * 0.8
     and (select count(*) from unnest(inside) w where w <> all (named)) <= 4;
end $$;

revoke execute on function public.olo_is_quoted_title(text, text, text) from public, anon, authenticated;
grant execute on function public.olo_is_quoted_title(text, text, text) to service_role;

-- ---------------------------------------------------------------------------
-- 2. What would go, by source. Expect archive_org 30 on the Commons of
--    26 December 2026, a few more if some were stored before the ingester was
--    deployed, and no other source.
-- ---------------------------------------------------------------------------
select s.slug, count(*) as quoted_titles
from public.olo_atoms a join public.olo_sources s on s.id = a.source_id
where public.olo_is_quoted_title(a.title, a.summary, a.content)
group by s.slug
order by s.slug;

-- ---------------------------------------------------------------------------
-- 3. Delete them (links go with them through the foreign keys) and recount.
-- ---------------------------------------------------------------------------
delete from public.olo_atoms a
using public.olo_sources s
where s.id = a.source_id and s.slug = 'archive_org'
  and public.olo_is_quoted_title(a.title, a.summary, a.content);

update public.olo_sources s set atoms = (select count(*) from public.olo_atoms a where a.source_id = s.id) where s.slug = 'archive_org';

-- ---------------------------------------------------------------------------
-- 4. Check: none left. Expect 0.
-- ---------------------------------------------------------------------------
select count(*) as quoted_titles_left
from public.olo_atoms a join public.olo_sources s on s.id = a.source_id
where s.slug = 'archive_org' and public.olo_is_quoted_title(a.title, a.summary, a.content);
