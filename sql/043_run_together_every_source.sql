-- Olo Commons: a space where a sentence ran into the next one, in every source.
--
-- Run in the Supabase SQL editor (project bfldflbkebyapfagsxnr) after sql/041.
-- Safe to run again: a text that has its spaces no longer matches, so the
-- second run changes nothing. Nothing here weakens SECURITY.md: no table,
-- policy or grant changes, RLS stays on; the helper function lives in pg_temp
-- and is gone when the session ends.
--
-- Why (27 December 2026, whole live Commons, 30,604 atoms): sql/041 put the
-- space back where a paper abstract's paragraphs had run together, and left
-- the other sources alone because their shapes had not been read. Read now,
-- every one of them: the same break is lost in 66 atoms of five other sources
-- (23 wikipedia_es, 20 data_gov, 9 archive_org, 8 wikipedia, 6 wikinews),
-- "the UTM projection and coordinate system.The specifications for the
-- horizontal control", "en 1904, en 1920 y en 2005.Según el Índice",
-- "translation on opposite pages.The folklorist in Macedonia". Neither Zeus
-- nor olo-answer finds the end of such a sentence, so two sentences are
-- checked and quoted as one. The ingester now applies withSentenceSpaces to
-- every source (functions/olo-ingest/index.ts, the rules in text.ts); this
-- file does the same to what is stored, with the same expressions. Only
-- spaces are added: with the spaces taken out, old and new text are the same.
--
-- Two of the 68 matches on that day were a site name with its ending
-- capitalised, "Silicon.Com" and "GoldenPalace.Com" (Wikinews), so a stop
-- before "Com", "Net" or "Org" standing as a whole word is left alone here and
-- in the ingester. "Public.Resource.Org", "Clinical.Trials.gov", "Character.AI"
-- and DOIs never matched.
--
-- The paper sources are left to sql/041 (they get the heading rule of sql/039
-- after the spaces); on the live Commons of 27 December nothing was left for
-- it to do and the guard above changes none of its rows.
--
-- content_hash is computed again as the ingester does (sha256 of title, summary
-- and content joined by newlines); an atom whose new text another atom already
-- holds is left alone, as in sql/034 to sql/041. norm_hash (sql/009), quality
-- and the embedding are left as they are: the words do not change.

begin;

create or replace function pg_temp.olo_spaced_any(t text) returns text language sql immutable as $f$
  select regexp_replace(t,
    '((?:^|[ (\["“])(?:[a-zß-öø-ÿāćčďđęěğıłńňōőřśšşťūűůźżž][a-zß-öø-ÿāćčďđęěğıłńňōőřśšşťūűůźżžA-ZÀ-ÖØ-ÞĆČĐĞİŁŚŠŞŹŻŽ''’-]*[a-zß-öø-ÿāćčďđęěğıłńňōőřśšşťūűůźżž]{2}|[A-ZÀ-ÖØ-ÞĆČĐĞİŁŚŠŞŹŻŽ][a-zß-öø-ÿāćčďđęěğıłńňōőřśšşťūűůźżžA-ZÀ-ÖØ-ÞĆČĐĞİŁŚŠŞŹŻŽ''’-]{4,}[a-zß-öø-ÿāćčďđęěğıłńňōőřśšşťūűůźżž]{2}|[0-9]{2,})|[)\]%])([.?!])(?!(?:Com|Net|Org)(?![a-zß-öø-ÿāćčďđęěğıłńňōőřśšşťūűůźżž]))(?=[A-ZÀ-ÖØ-ÞĆČĐĞİŁŚŠŞŹŻŽ][a-zß-öø-ÿāćčďđęěğıłńňōőřśšşťūűůźżž]+(?:[ ,:;''’/)-]|[.] |[.]?$)|[AIÀÉÓ] |[LDC][''’][A-ZÀ-ÖØ-ÞĆČĐĞİŁŚŠŞŹŻŽa-zß-öø-ÿāćčďđęěğıłńňōőřśšşťūűůźżž]|[A-ZÀ-ÖØ-ÞĆČĐĞİŁŚŠŞŹŻŽ]{4,}[ :])', '\1\2 ', 'g')
$f$;

-- ---------------------------------------------------------------------------
-- 1. Look before changing. Expect wikipedia_es 23, data_gov 20, archive_org 9,
--    wikipedia 8 and wikinews 6 the first time (more if such atoms were stored
--    before the ingester was deployed), and no rows after.
-- ---------------------------------------------------------------------------
select s.slug, count(*) as run_together
from public.olo_atoms a join public.olo_sources s on s.id = a.source_id
where s.slug not in ('pubmed', 'openalex', 'doaj', 'arxiv')
  and (pg_temp.olo_spaced_any(a.summary) <> a.summary or pg_temp.olo_spaced_any(a.content) <> a.content)
group by s.slug
order by s.slug;

-- ---------------------------------------------------------------------------
-- 2. Put the spaces in.
-- ---------------------------------------------------------------------------
with fixed as (
  select a.id, a.title, pg_temp.olo_spaced_any(a.summary) as summary, pg_temp.olo_spaced_any(a.content) as content
  from public.olo_atoms a join public.olo_sources s on s.id = a.source_id
  where s.slug not in ('pubmed', 'openalex', 'doaj', 'arxiv')
    and (pg_temp.olo_spaced_any(a.summary) <> a.summary or pg_temp.olo_spaced_any(a.content) <> a.content)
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
-- 3. Check: nothing left run together. Expect 0.
-- ---------------------------------------------------------------------------
select count(*) as run_together_left
from public.olo_atoms a join public.olo_sources s on s.id = a.source_id
where s.slug not in ('pubmed', 'openalex', 'doaj', 'arxiv')
  and (pg_temp.olo_spaced_any(a.summary) <> a.summary or pg_temp.olo_spaced_any(a.content) <> a.content);

commit;
