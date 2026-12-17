-- Olo Commons: take the names of missing image files out of the stored
-- Wikinews atoms.
--
-- Run in the Supabase SQL editor (project bfldflbkebyapfagsxnr) after sql/035.
-- Safe to run again: "create or replace" and an update that finds nothing the
-- second time. Nothing here weakens SECURITY.md: no table changes, RLS stays
-- on, the new function is server-only with explicit grants and revokes, and
-- nothing is deleted.
--
-- Why: when a Wikinews article places a picture that has since been deleted
-- from Wikimedia Commons, the parser renders the link as the plain text
-- "File:Name.jpg", drops the caption, and the extract keeps that text:
-- "File:Oskar Lafontaine.jpg Lafontaine was the Party chair of the SPD",
-- "File:Ivory Billed Woodpecker.jpg Thursday, April 28, 2005 Wildlife
-- scientists confirmed". On the Commons of 17 December 2026, 81 of the 3,751
-- wikinews atoms carry one, 62 of them at the very start of the text, where
-- in 3 it also hid the dateline from the strip that takes it off the body.
-- The search index reads the name as words, the page shows it and Zeus
-- quotes it. The ingester now takes the name out as it reads the extract
-- (withoutFileNames in functions/olo-ingest/text.ts, before the dateline is
-- read and stripped); this file does the same for what is already stored,
-- for wikinews only: "file:" and "image:" open ordinary phrases in abstracts
-- ("the committed image: every conventional claim") and no atom of another
-- source holds a name, so no other source is touched.

-- ---------------------------------------------------------------------------
-- 1. The same rewrite as the ingester's: "File:" at the start or after a
--    space, a name without bars or brackets, up to the first image extension
--    that ends a word (a name may hold dots: "File:7.62x39 mm.jpg"), case
--    ignored. The first quantifier is written non-greedy so the whole
--    expression takes the shortest match, as Postgres regular expressions
--    decide greediness by the first quantified atom; without that, two names
--    in one text would be taken as one match with the words between them.
--    Runs of spaces close up.
-- ---------------------------------------------------------------------------
create or replace function public.olo_without_file_names(p_text text)
returns text language sql immutable as $$
  select btrim(regexp_replace(
    regexp_replace(coalesce(p_text, ''),
      '(^|\s)File:\s*?[^|\[\]{}]{1,120}?\.(?:jpe?g|png|gif|svg|tiff?|webp|ogg|ogv|webm|pdf)(?=\s|$|[.,;:)])', '\1', 'gi'),
    '\s+', ' ', 'g'))
$$;

revoke execute on function public.olo_without_file_names(text) from public, anon, authenticated;
grant execute on function public.olo_without_file_names(text) to service_role;

-- ---------------------------------------------------------------------------
-- 2. Look before changing: how many atoms the rule would rewrite, per source,
--    over the whole Commons. Expect wikinews 81 and no other source on the
--    Commons of 17 December 2026.
-- ---------------------------------------------------------------------------
select s.slug, count(*) as file_names
from public.olo_atoms a join public.olo_sources s on s.id = a.source_id
where public.olo_without_file_names(a.title) <> btrim(regexp_replace(a.title, '\s+', ' ', 'g'))
   or public.olo_without_file_names(coalesce(a.summary, '')) <> btrim(regexp_replace(coalesce(a.summary, ''), '\s+', ' ', 'g'))
   or public.olo_without_file_names(coalesce(a.content, '')) <> btrim(regexp_replace(coalesce(a.content, ''), '\s+', ' ', 'g'))
group by s.slug
order by s.slug;

-- ---------------------------------------------------------------------------
-- 3. Rewrite the wikinews atoms. The body (summary and content) then loses
--    the dateline the ingester strips from every Wikinews body, which the
--    file name had hidden ("Thursday, April 28, 2005 Wildlife scientists"
--    becomes "Wildlife scientists"; published_at already holds the date,
--    since the ingester reads it from the first 120 characters). content_hash
--    is sha256 of title, summary and content joined by newlines (the
--    ingester's store(), summary and content as '' when null), so it is
--    computed again the same way and the duplicate check keeps matching; an
--    atom whose new text another atom already holds is left alone.
--    norm_hash (sql/009) is left as it is, as in sql/034.
-- ---------------------------------------------------------------------------
with fixed as (
  select a.id,
         public.olo_without_file_names(a.title) as title,
         case when a.summary is null then null else regexp_replace(public.olo_without_file_names(a.summary), '^(?:[A-Z][a-z]+day,\s*)?[A-Z][a-z]+\s+\d{1,2},\s+\d{4}\s*', '') end as summary,
         case when a.content is null then null else regexp_replace(public.olo_without_file_names(a.content), '^(?:[A-Z][a-z]+day,\s*)?[A-Z][a-z]+\s+\d{1,2},\s+\d{4}\s*', '') end as content
  from public.olo_atoms a join public.olo_sources s on s.id = a.source_id
  where s.slug = 'wikinews' and (a.title ~* 'File:' or a.summary ~* 'File:' or a.content ~* 'File:')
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
-- 4. Check: no wikinews atom holds a file name. Expect 0.
-- ---------------------------------------------------------------------------
select count(*) as wikinews_with_file_names
from public.olo_atoms a join public.olo_sources s on s.id = a.source_id
where s.slug = 'wikinews'
  and (public.olo_without_file_names(a.title) <> btrim(regexp_replace(a.title, '\s+', ' ', 'g'))
    or public.olo_without_file_names(coalesce(a.summary, '')) <> btrim(regexp_replace(coalesce(a.summary, ''), '\s+', ' ', 'g'))
    or public.olo_without_file_names(coalesce(a.content, '')) <> btrim(regexp_replace(coalesce(a.content, ''), '\s+', ' ', 'g')));
