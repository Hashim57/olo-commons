-- Olo Commons: take the MathJax source of each rendered formula out of the
-- stored DOAJ atoms.
--
-- Run in the Supabase SQL editor (project bfldflbkebyapfagsxnr) after sql/036.
-- Safe to run again: "create or replace" and an update that finds nothing the
-- second time. Nothing here weakens SECURITY.md: no table changes, RLS stays
-- on, the new function is server-only with explicit grants and revokes, and
-- nothing is deleted.
--
-- Why: Springer Nature abstracts reach DOAJ with each formula written twice,
-- as its MathJax source between double dollars and then its rendering:
-- "$$\pi $$ π", "$$W^+W^-$$ W + W -", "$$92.4\%$$ 92.4 %",
-- "$${\mathscr {O}}(10^{-12})$$ O(10-12)". On the Commons of 17 December
-- 2026, 7 of the 577 doaj atoms carry one (23 formulas), stored since 27
-- November; the search index reads the backslashes and braces as part of the
-- words, and a quote of the sentence holds both copies. The ingester now
-- drops the source and keeps the rendering as it reads the abstract
-- (withoutDoubledFormulas in functions/olo-ingest/text.ts); this file does
-- the same for what is already stored, for doaj only: a single dollar is
-- currency in a Wikinews article, an arXiv abstract's maths goes through
-- delatex, and no atom of another source holds a double-dollar pair.

-- ---------------------------------------------------------------------------
-- 1. The same rewrite as the ingester's: everything between a pair of double
--    dollars (up to 255 characters, the most a Postgres repetition count
--    allows, never crossing another dollar) goes, with the whitespace after
--    it; runs of spaces close up.
-- ---------------------------------------------------------------------------
create or replace function public.olo_without_doubled_formulas(p_text text)
returns text language sql immutable as $$
  select btrim(regexp_replace(
    regexp_replace(coalesce(p_text, ''), '\$\$[^$]{1,255}\$\$\s*', '', 'g'),
    '\s+', ' ', 'g'))
$$;

revoke execute on function public.olo_without_doubled_formulas(text) from public, anon, authenticated;
grant execute on function public.olo_without_doubled_formulas(text) to service_role;

-- ---------------------------------------------------------------------------
-- 2. Look before changing: how many atoms the rule would rewrite, per source,
--    over the whole Commons. Expect doaj 7 and no other source on the Commons
--    of 17 December 2026.
-- ---------------------------------------------------------------------------
select s.slug, count(*) as doubled_formulas
from public.olo_atoms a join public.olo_sources s on s.id = a.source_id
where public.olo_without_doubled_formulas(a.title) <> btrim(regexp_replace(a.title, '\s+', ' ', 'g'))
   or public.olo_without_doubled_formulas(coalesce(a.summary, '')) <> btrim(regexp_replace(coalesce(a.summary, ''), '\s+', ' ', 'g'))
   or public.olo_without_doubled_formulas(coalesce(a.content, '')) <> btrim(regexp_replace(coalesce(a.content, ''), '\s+', ' ', 'g'))
group by s.slug
order by s.slug;

-- ---------------------------------------------------------------------------
-- 3. Rewrite the doaj atoms. content_hash is sha256 of title, summary and
--    content joined by newlines (the ingester's store(), summary and content
--    as '' when null), so it is computed again the same way and the
--    duplicate check keeps matching; an atom whose new text another atom
--    already holds is left alone. norm_hash (sql/009) is left as it is, as
--    in sql/034.
-- ---------------------------------------------------------------------------
with fixed as (
  select a.id,
         public.olo_without_doubled_formulas(a.title) as title,
         case when a.summary is null then null else public.olo_without_doubled_formulas(a.summary) end as summary,
         case when a.content is null then null else public.olo_without_doubled_formulas(a.content) end as content
  from public.olo_atoms a join public.olo_sources s on s.id = a.source_id
  where s.slug = 'doaj' and (a.title like '%$$%' or a.summary like '%$$%' or a.content like '%$$%')
)
update public.olo_atoms a
set title = f.title,
    summary = f.summary,
    content = f.content,
    content_hash = encode(sha256(convert_to(f.title || E'\n' || coalesce(f.summary, '') || E'\n' || coalesce(f.content, ''), 'UTF8')), 'hex')
from fixed f
where a.id = f.id
  and (f.title is distinct from a.title or f.summary is distinct from a.summary or f.content is distinct from a.content)
  and not exists (select 1 from public.olo_atoms o where o.id <> a.id and o.content_hash = encode(sha256(convert_to(f.title || E'\n' || coalesce(f.summary, '') || E'\n' || coalesce(f.content, ''), 'UTF8')), 'hex'));

-- ---------------------------------------------------------------------------
-- 4. Check: no doaj atom holds a double-dollar pair. Expect 0.
-- ---------------------------------------------------------------------------
select count(*) as doaj_with_doubled_formulas
from public.olo_atoms a join public.olo_sources s on s.id = a.source_id
where s.slug = 'doaj'
  and (public.olo_without_doubled_formulas(a.title) <> btrim(regexp_replace(a.title, '\s+', ' ', 'g'))
    or public.olo_without_doubled_formulas(coalesce(a.summary, '')) <> btrim(regexp_replace(coalesce(a.summary, ''), '\s+', ' ', 'g'))
    or public.olo_without_doubled_formulas(coalesce(a.content, '')) <> btrim(regexp_replace(coalesce(a.content, ''), '\s+', ' ', 'g')));
