-- Olo Commons: the space an extract left in front of a punctuation mark.
--
-- Run in the Supabase SQL editor (project bfldflbkebyapfagsxnr) after sql/043.
-- Safe to run again: a text without the space no longer matches, so the
-- second run changes nothing. Nothing here weakens SECURITY.md: no table,
-- policy or grant changes, RLS stays on; the helper function lives in pg_temp
-- and is gone when the session ends.
--
-- Why (27 December 2026, whole live Commons, 30,604 atoms): the Wikipedia and
-- Wikinews extracts drop a pronunciation, a name in another script, a footnote,
-- a template or a formula, and leave the space that stood before it in front
-- of the next mark: "Rickshaw Man , also released as", "Eucharius Rösslin , a
-- veces conocido como", "has won 162 seats . The DPA", "Population: 9,906 ;
-- 10,703 (2002 census)", "for every , for large enough , any set". 93 of the
-- 11,374 wikipedia, wikipedia_es and wikinews atoms carry one (111 places in
-- their texts, every one read). The ingester now closes the gap as it reads these three
-- sources (withoutSpacedPunctuation, functions/olo-ingest/text.ts); this file
-- does the same to what is stored, with the same expression. Only a space is
-- taken out, and only when a letter, a digit, a closing bracket or a closing
-- quote stands before it and a space or the end follows the mark; a spaced
-- ellipsis ("I wish . . .", "talks to. . . Bush") is left as written. Only
-- these three sources: in a library record or a data set description the same
-- shape has other causes and was not read.
--
-- content_hash is computed again as the ingester does (sha256 of title, summary
-- and content joined by newlines); an atom whose new text another atom already
-- holds is left alone, as in sql/034 to sql/043. norm_hash (sql/009), quality
-- and the embedding are left as they are: the words do not change.

begin;

create or replace function pg_temp.olo_unspaced(t text) returns text language sql immutable as $f$
  select regexp_replace(t, '([^[:space:][:punct:]]|[)"”''’\]]) ([,;:.])(?= |$)(?! \.)', '\1\2', 'g')
$f$;

-- ---------------------------------------------------------------------------
-- 1. Look before changing. Expect wikinews 36, wikipedia_es 29 and wikipedia 28
--    the first time (more if such atoms were stored before the ingester was
--    deployed), and no rows after.
-- ---------------------------------------------------------------------------
select s.slug, count(*) as spaced
from public.olo_atoms a join public.olo_sources s on s.id = a.source_id
where s.slug in ('wikipedia', 'wikipedia_es', 'wikinews')
  and (pg_temp.olo_unspaced(a.summary) <> a.summary or pg_temp.olo_unspaced(a.content) <> a.content)
group by s.slug
order by s.slug;

-- ---------------------------------------------------------------------------
-- 2. Take the spaces out.
-- ---------------------------------------------------------------------------
with fixed as (
  select a.id, a.title, pg_temp.olo_unspaced(a.summary) as summary, pg_temp.olo_unspaced(a.content) as content
  from public.olo_atoms a join public.olo_sources s on s.id = a.source_id
  where s.slug in ('wikipedia', 'wikipedia_es', 'wikinews')
    and (pg_temp.olo_unspaced(a.summary) <> a.summary or pg_temp.olo_unspaced(a.content) <> a.content)
), hashed as (
  select f.*, encode(sha256(convert_to(f.title || E'\n' || coalesce(f.summary, '') || E'\n' || coalesce(f.content, ''), 'UTF8')), 'hex') as new_hash
  from fixed f
)
update public.olo_atoms a
set summary = h.summary,
    content = h.content,
    content_hash = h.new_hash
from hashed h
where a.id = h.id
  and not exists (select 1 from public.olo_atoms o where o.id <> a.id and o.content_hash = h.new_hash);

-- ---------------------------------------------------------------------------
-- 3. Check: no space left in front of a mark. Expect 0.
-- ---------------------------------------------------------------------------
select count(*) as spaced_left
from public.olo_atoms a join public.olo_sources s on s.id = a.source_id
where s.slug in ('wikipedia', 'wikipedia_es', 'wikinews')
  and (pg_temp.olo_unspaced(a.summary) <> a.summary or pg_temp.olo_unspaced(a.content) <> a.content);

commit;
