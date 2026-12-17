-- Olo Commons: turn the wiki links an editor left broken into their labels in
-- the stored Wikinews atoms.
--
-- Run in the Supabase SQL editor (project bfldflbkebyapfagsxnr) after sql/033.
-- Safe to run again: "create or replace" and an update that finds nothing the
-- second time. Nothing here weakens SECURITY.md: no table changes, RLS stays
-- on, the new function is server-only with explicit grants and revokes, and
-- nothing is deleted.
--
-- Why: when a Wikinews editor mistypes a link or a template, the parser never
-- recognises it and the extract keeps it as written: "{{w|Hakimullah
-- Mehsud]]", "{w|carbon monoxide}}", "[[w:Bucharest, Romania|Bucharest,
-- Romania]]", "{{w|BMW Sauber|Sauber}", "[[|Pakistani Talian|Taliban]]",
-- "[[Agence France-Presse|AFP] ]he", "[US]]". On the Commons of 16 December
-- 2026, 10 of the 3,724 wikinews atoms carry one; the search index reads the
-- bars and brackets as part of the words, the page shows them and Zeus quotes
-- them. The ingester now replaces each one by its label as it reads the
-- extract (withoutBrokenWikiLinks in functions/olo-ingest/text.ts); this file
-- does the same for what is already stored, for wikinews only: the braces of
-- the LaTeX in OpenAlex and DOAJ abstracts and "[[144,12,12]]" in an arXiv
-- abstract are not links, so no other source is touched.

-- ---------------------------------------------------------------------------
-- 1. The same rewrite as the ingester's, in three passes: a link with a
--    doubled opener or a "w|" / "w:" prefix whose closer holds a space (the
--    space after the link, put back), the same without the space, then a
--    single opener with a doubled closer. The label is the last part between
--    the bars; a part holding "=" is a template parameter and is left alone.
--    Runs of spaces close up.
-- ---------------------------------------------------------------------------
create or replace function public.olo_without_broken_wiki_links(p_text text)
returns text language sql immutable as $$
  select btrim(regexp_replace(
    regexp_replace(
      regexp_replace(
        regexp_replace(coalesce(p_text, ''),
          '(?:[{\[]{2}\|?(?:w[|:])?|[{\[]\|?w[|:])(?:[^{}\[\]|=]{1,120}\|)*([^{}\[\]|=]{1,120})[}\]] [}\]]', '\1 ', 'g'),
        '(?:[{\[]{2}\|?(?:w[|:])?|[{\[]\|?w[|:])(?:[^{}\[\]|=]{1,120}\|)*([^{}\[\]|=]{1,120})[}\]]{1,2}', '\1', 'g'),
      '[{\[](?:[^{}\[\]|=]{1,120}\|)*([^{}\[\]|=]{1,120})[}\]]{2}', '\1', 'g'),
    '\s+', ' ', 'g'))
$$;

revoke execute on function public.olo_without_broken_wiki_links(text) from public, anon, authenticated;
grant execute on function public.olo_without_broken_wiki_links(text) to service_role;

-- ---------------------------------------------------------------------------
-- 2. Look before changing: how many atoms the rule would rewrite, per source,
--    over the whole Commons. Expect wikinews 10 (and openalex 4, doaj 4,
--    arxiv 1, pubmed 1 that the update below leaves alone) on the Commons of
--    16 December 2026. The count compares against the text with its spaces
--    closed up, so an older atom stored with doubled spaces does not count;
--    the update below closes those up as well (4 more wikinews atoms, so it
--    reports 14 rows the first time and 0 the second).
-- ---------------------------------------------------------------------------
select s.slug, count(*) as broken_links
from public.olo_atoms a join public.olo_sources s on s.id = a.source_id
where public.olo_without_broken_wiki_links(a.title) <> btrim(regexp_replace(a.title, '\s+', ' ', 'g'))
   or public.olo_without_broken_wiki_links(coalesce(a.summary, '')) <> btrim(regexp_replace(coalesce(a.summary, ''), '\s+', ' ', 'g'))
   or public.olo_without_broken_wiki_links(coalesce(a.content, '')) <> btrim(regexp_replace(coalesce(a.content, ''), '\s+', ' ', 'g'))
group by s.slug
order by s.slug;

-- ---------------------------------------------------------------------------
-- 3. Rewrite the wikinews atoms. content_hash is sha256 of title, summary and
--    content joined by newlines (the ingester's store(), summary and content
--    as '' when null), so it is computed again the same way and the
--    duplicate check keeps matching; an atom whose new text another atom
--    already holds is left alone. norm_hash (sql/009) is left as it is, as in
--    sql/031.
-- ---------------------------------------------------------------------------
with fixed as (
  select a.id,
         public.olo_without_broken_wiki_links(a.title) as title,
         case when a.summary is null then null else public.olo_without_broken_wiki_links(a.summary) end as summary,
         case when a.content is null then null else public.olo_without_broken_wiki_links(a.content) end as content
  from public.olo_atoms a join public.olo_sources s on s.id = a.source_id
  where s.slug = 'wikinews' and (a.title ~ '[{\[]' or a.summary ~ '[{\[]' or a.content ~ '[{\[]')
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
-- 4. Check: no wikinews atom holds a broken link. Expect 0.
-- ---------------------------------------------------------------------------
select count(*) as wikinews_with_broken_links
from public.olo_atoms a join public.olo_sources s on s.id = a.source_id
where s.slug = 'wikinews'
  and (public.olo_without_broken_wiki_links(a.title) <> btrim(regexp_replace(a.title, '\s+', ' ', 'g'))
    or public.olo_without_broken_wiki_links(coalesce(a.summary, '')) <> btrim(regexp_replace(coalesce(a.summary, ''), '\s+', ' ', 'g'))
    or public.olo_without_broken_wiki_links(coalesce(a.content, '')) <> btrim(regexp_replace(coalesce(a.content, ''), '\s+', ' ', 'g')));
