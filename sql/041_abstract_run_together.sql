-- Olo Commons: a space where a paper abstract's sections or sentences ran together.
--
-- Run in the Supabase SQL editor (project bfldflbkebyapfagsxnr) after sql/039.
-- Safe to run again: a text that has its spaces no longer matches, so the
-- second run changes nothing. Nothing here weakens SECURITY.md: no table,
-- policy or grant changes, RLS stays on; the helper function lives in pg_temp
-- and is gone when the session ends.
--
-- Why (25 December 2026, whole live Commons, 29,614 atoms): publishers send
-- abstracts whose sections were separate paragraphs, and the break is gone when
-- the markup goes: "...Sidik-Jonkman adjustment.ResultsFour independent
-- cohorts", "BackgroundDementia is", "...are discussed.The analysis". 223 of
-- the 8,705 paper atoms carry one or more (82 pubmed, 92 openalex, 34 doaj, 15
-- arxiv). Neither Zeus nor olo-answer finds the end of such a sentence, so two
-- sentences are checked and quoted as one. The ingester now puts the space in
-- (withSentenceSpaces, functions/olo-ingest/text.ts, where the rules are
-- explained); this file does the same to what is stored, with the same
-- expressions. The rules only ever add a space: with the spaces taken out, old
-- and new text are the same. "Clinical.Trials.gov", "Character.AI", "p.F99S",
-- DOIs and "mg.L-1" stay as they are.
--
-- On a doaj or openalex atom the heading rule of sql/039 is applied after the
-- spaces, as the ingester does, because "ABSTRACTNormalization" only shows its
-- heading once it is apart. Only paper sources: elsewhere the same shapes have
-- other causes and were not read.
--
-- content_hash is computed again as the ingester does (sha256 of title, summary
-- and content joined by newlines); an atom whose new text another atom already
-- holds is left alone, as in sql/034 to sql/039. norm_hash (sql/009), quality
-- and the embedding are left as they are: the words do not change.

begin;

create or replace function pg_temp.olo_spaced(t text) returns text language sql immutable as $f$
  select regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(t,
    '([.!?)\]])(Background(?:/Objectives?)?|Introduction|Objectives?|Aims?(?:/Objectives?)?|Purpose|Methods?|Methodology|Design|Results(?:/Findings)?|Findings|Discussion|Conclusions?|Interpretation|Significance|Data [Ss]ources|Data analysis|Review methods|Study sample|BACKGROUND|INTRODUCTION|OBJECTIVES?|AIMS?|PURPOSE|METHODS?|RESULTS|FINDINGS|DISCUSSION|CONCLUSIONS?|IMPORTANCE|SIGNIFICANCE|ABSTRACT)(?=[A-ZÀ-ÖØ-ÞĆČĐĞİŁŚŠŞŹŻŽ][a-zß-öø-ÿāćčďđęěğıłńňōőřśšşťūűůźżž]|[AI] )', '\1 \2 ', 'g'),
    '(^|[.!?)\]] )(Background(?:/Objectives?)?|Introduction|Objectives?|Aims?(?:/Objectives?)?|Purpose|Methods?|Methodology|Design|Results(?:/Findings)?|Findings|Discussion|Conclusions?|Interpretation|Significance|Data [Ss]ources|Data analysis|Review methods|Study sample|BACKGROUND|INTRODUCTION|OBJECTIVES?|AIMS?|PURPOSE|METHODS?|RESULTS|FINDINGS|DISCUSSION|CONCLUSIONS?|IMPORTANCE|SIGNIFICANCE|ABSTRACT)(?=[A-ZÀ-ÖØ-ÞĆČĐĞİŁŚŠŞŹŻŽ][a-zß-öø-ÿāćčďđęěğıłńňōőřśšşťūűůźżž]|[AI] )', '\1\2 ', 'g'),
    '([.!?)\]])(Background|Introduction|Objectives?|Aims?|Purpose|Methods?|Results|Findings|Discussion|Conclusions?)(?=[A-ZÀ-ÖØ-ÞĆČĐĞİŁŚŠŞŹŻŽ]{2,}[ -])', '\1 \2 ', 'g'),
    '(^|[.!?)\]] )(Background|Introduction|Objectives?|Aims?|Purpose|Methods?|Results|Findings|Discussion|Conclusions?)(?=[A-ZÀ-ÖØ-ÞĆČĐĞİŁŚŠŞŹŻŽ]{2,}[ -])', '\1\2 ', 'g'),
    '((?:^|[ (\["“])(?:[a-zß-öø-ÿāćčďđęěğıłńňōőřśšşťūűůźżž][a-zß-öø-ÿāćčďđęěğıłńňōőřśšşťūűůźżžA-ZÀ-ÖØ-ÞĆČĐĞİŁŚŠŞŹŻŽ''’-]*[a-zß-öø-ÿāćčďđęěğıłńňōőřśšşťūűůźżž]{2}|[A-ZÀ-ÖØ-ÞĆČĐĞİŁŚŠŞŹŻŽ][a-zß-öø-ÿāćčďđęěğıłńňōőřśšşťūűůźżžA-ZÀ-ÖØ-ÞĆČĐĞİŁŚŠŞŹŻŽ''’-]{4,}[a-zß-öø-ÿāćčďđęěğıłńňōőřśšşťūűůźżž]{2}|[0-9]{2,})|[)\]%])([.?!])(?=[A-ZÀ-ÖØ-ÞĆČĐĞİŁŚŠŞŹŻŽ][a-zß-öø-ÿāćčďđęěğıłńňōőřśšşťūűůźżž]+(?:[ ,:;''’/)-]|[.] |[.]?$)|[AIÀÉÓ] |[LDC][''’][A-ZÀ-ÖØ-ÞĆČĐĞİŁŚŠŞŹŻŽa-zß-öø-ÿāćčďđęěğıłńňōőřśšşťūűůźżž]|[A-ZÀ-ÖØ-ÞĆČĐĞİŁŚŠŞŹŻŽ]{4,}[ :])', '\1\2 ', 'g')
$f$;

create or replace function pg_temp.olo_abstract(slug text, t text) returns text language sql immutable as $f$
  select case when slug in ('doaj', 'openalex')
    then regexp_replace(pg_temp.olo_spaced(t), '^(?:Abstract|ABSTRACT|Summary|SUMMARY|Resumo|RESUMO|Resumen|RESUMEN|Résumé|RÉSUMÉ)\s*[:.]?\s+(?=[A-ZÀ-ÖØ-Þ0-9(«"“])', '')
    else pg_temp.olo_spaced(t) end
$f$;

-- ---------------------------------------------------------------------------
-- 1. Look before changing. Expect arxiv 15, doaj 34, openalex 92 and pubmed 82
--    the first time (more if such atoms were stored before the ingester was
--    deployed), and no rows after.
-- ---------------------------------------------------------------------------
select s.slug, count(*) as run_together
from public.olo_atoms a join public.olo_sources s on s.id = a.source_id
where s.slug in ('pubmed', 'openalex', 'doaj', 'arxiv')
  and (pg_temp.olo_spaced(a.summary) <> a.summary or pg_temp.olo_spaced(a.content) <> a.content)
group by s.slug
order by s.slug;

-- ---------------------------------------------------------------------------
-- 2. Put the spaces in.
-- ---------------------------------------------------------------------------
with fixed as (
  select a.id, a.title, pg_temp.olo_abstract(s.slug, a.summary) as summary, pg_temp.olo_abstract(s.slug, a.content) as content
  from public.olo_atoms a join public.olo_sources s on s.id = a.source_id
  where s.slug in ('pubmed', 'openalex', 'doaj', 'arxiv')
    and (pg_temp.olo_spaced(a.summary) <> a.summary or pg_temp.olo_spaced(a.content) <> a.content)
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
where s.slug in ('pubmed', 'openalex', 'doaj', 'arxiv')
  and (pg_temp.olo_spaced(a.summary) <> a.summary or pg_temp.olo_spaced(a.content) <> a.content);

commit;
