-- Olo Commons: paper abstracts without their own heading, and one library notice stored as an abstract.
--
-- Run in the Supabase SQL editor (project bfldflbkebyapfagsxnr) after sql/038.
-- Safe to run again: the second run finds nothing to change or delete (a text
-- that has lost its heading no longer matches, and the deleted atom is gone).
-- Nothing here weakens SECURITY.md: no table, function or grant changes, RLS
-- stays on; one atom is deleted and its links go with it (on delete cascade).
--
-- Why (25 December 2026, whole live Commons, 29,468 atoms):
--
-- 1. 133 of the 2,053 doaj and openalex atoms (86 doaj, 47 openalex) open with
--    the abstract's own heading fused to the first sentence: "Abstract The
--    focal ratio degradation...", "ABSTRACT: In this study...", "RESUMEN : En
--    este artículo...", "Summary: Pancreatic cancer...", "Résumé Si la
--    nomination...". A claim checked against such a passage quotes the heading
--    as if it belonged to the sentence. The ingester now cuts it
--    (withoutAbstractLabel, functions/olo-ingest/text.ts; ABSTRACT_LABEL_RE);
--    this file cuts it from what is stored, with the same expression: only at
--    the very start, only before a capital, a digit or an opening bracket or
--    quote, so "Abstract algebra" or "Summary statistics" would be left alone.
--    Each of the 133 was read by eye before this file was written; none is a
--    sentence. Only doaj and openalex: in other sources the same word opens
--    real text ("Abstract line added to convey movement", a Wikipedia
--    caption; "Abstract courtesy of the Department of State:", an Archive
--    description). A structured abstract's own section names ("Background",
--    "METHODS:") stay, so "Abstract Background Gestational diabetes..." becomes
--    "Background Gestational diabetes...".
--    The summary loses the heading too. It is not lengthened again to 600
--    characters as a fresh ingest would make it, so a long summary can end up
--    to 10 characters shorter than the ingester would now store.
--
-- 2. One openalex atom (2bd7c5ca, "Sulla coomologia del C^n privato
--    dell'origine") holds no abstract: its text is the Numdam library's notice
--    ("L'accès aux archives de la revue ... implique l'accord avec les
--    conditions générales d'utilisation ... Toute utilisation commerciale ou
--    impression systématique est constitutive d'une infraction pénale. Toute
--    copie ... doit contenir la présente mention de copyright."). The ingester
--    now refuses such an abstract (isAccessNotice); this file deletes the
--    stored one with the same rule, read on the summary (the abstract alone,
--    without the "Published in ..." sentence the content adds). The rule matches
--    no other atom of any source.
--
-- content_hash is sha256 of title, summary and content joined by newlines (the
-- ingester's store(), summary and content as '' when null), computed again the
-- same way; an atom whose new text another atom already holds is left alone,
-- as in sql/034 to sql/038. norm_hash (sql/009), quality and the embedding are
-- left as they are: the change is a heading word, not the meaning.

begin;

-- ---------------------------------------------------------------------------
-- 1. Look before changing. Expect doaj 86 and openalex 47 the first time
--    (more if new atoms with a heading were stored before the ingester was
--    deployed), and no rows after.
-- ---------------------------------------------------------------------------
select s.slug, count(*) as with_heading
from public.olo_atoms a join public.olo_sources s on s.id = a.source_id
where s.slug in ('doaj', 'openalex')
  and (a.summary ~ '^(?:Abstract|ABSTRACT|Summary|SUMMARY|Resumo|RESUMO|Resumen|RESUMEN|Résumé|RÉSUMÉ)\s*[:.]?\s+(?=[A-ZÀ-ÖØ-Þ0-9(«"“])'
    or a.content ~ '^(?:Abstract|ABSTRACT|Summary|SUMMARY|Resumo|RESUMO|Resumen|RESUMEN|Résumé|RÉSUMÉ)\s*[:.]?\s+(?=[A-ZÀ-ÖØ-Þ0-9(«"“])')
group by s.slug
order by s.slug;

-- ---------------------------------------------------------------------------
-- 2. Cut the heading from summary and content.
-- ---------------------------------------------------------------------------
with fixed as (
  select a.id, a.title,
         regexp_replace(a.summary, '^(?:Abstract|ABSTRACT|Summary|SUMMARY|Resumo|RESUMO|Resumen|RESUMEN|Résumé|RÉSUMÉ)\s*[:.]?\s+(?=[A-ZÀ-ÖØ-Þ0-9(«"“])', '') as summary,
         regexp_replace(a.content, '^(?:Abstract|ABSTRACT|Summary|SUMMARY|Resumo|RESUMO|Resumen|RESUMEN|Résumé|RÉSUMÉ)\s*[:.]?\s+(?=[A-ZÀ-ÖØ-Þ0-9(«"“])', '') as content
  from public.olo_atoms a join public.olo_sources s on s.id = a.source_id
  where s.slug in ('doaj', 'openalex')
    and (a.summary ~ '^(?:Abstract|ABSTRACT|Summary|SUMMARY|Resumo|RESUMO|Resumen|RESUMEN|Résumé|RÉSUMÉ)\s*[:.]?\s+(?=[A-ZÀ-ÖØ-Þ0-9(«"“])'
      or a.content ~ '^(?:Abstract|ABSTRACT|Summary|SUMMARY|Resumo|RESUMO|Resumen|RESUMEN|Résumé|RÉSUMÉ)\s*[:.]?\s+(?=[A-ZÀ-ÖØ-Þ0-9(«"“])')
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
-- 3. Delete a doaj or openalex atom whose abstract is a library's access
--    notice: at most 60 words of two or more letters, every sentence about its
--    legal standing (the words of isRightsNotice, French included), and a
--    pointer to terms of use. Expect 1 the first time (openalex 2bd7c5ca).
-- ---------------------------------------------------------------------------
delete from public.olo_atoms a
using public.olo_sources s
where s.id = a.source_id
  and s.slug in ('doaj', 'openalex')
  and coalesce(a.summary, '') <> ''
  and a.summary ~* '(conditions générales d.utilisation|\mterms (and conditions )?of use\M)'
  and (select count(*) from regexp_matches(a.summary, '[[:alpha:]]{2,}', 'g')) <= 60
  and not exists (
    select 1 from regexp_split_to_table(a.summary, '[.!?]\s+') as t(sentence)
    where btrim(t.sentence) <> ''
      and btrim(t.sentence) !~* '(\m(public domain|copyright(ed)?|all rights reserved|no known (copyright )?restrictions|metadata|crossref|source url|full record)\M|conditions générales d.utilisation|infraction pénale|tous droits réservés)'
  );

update public.olo_sources s set atoms = (select count(*) from public.olo_atoms a where a.source_id = s.id) where s.slug in ('doaj', 'openalex');

-- ---------------------------------------------------------------------------
-- 4. Check: no heading left. Expect 0.
-- ---------------------------------------------------------------------------
select count(*) as heading_left
from public.olo_atoms a join public.olo_sources s on s.id = a.source_id
where s.slug in ('doaj', 'openalex')
  and (a.summary ~ '^(?:Abstract|ABSTRACT|Summary|SUMMARY|Resumo|RESUMO|Resumen|RESUMEN|Résumé|RÉSUMÉ)\s*[:.]?\s+(?=[A-ZÀ-ÖØ-Þ0-9(«"“])'
    or a.content ~ '^(?:Abstract|ABSTRACT|Summary|SUMMARY|Resumo|RESUMO|Resumen|RESUMEN|Résumé|RÉSUMÉ)\s*[:.]?\s+(?=[A-ZÀ-ÖØ-Þ0-9(«"“])');

commit;
