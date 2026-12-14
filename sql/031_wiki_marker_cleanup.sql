-- Olo Commons: take the footnote marks out of stored Wikinews atoms and the
-- inline maintenance tags out of stored Spanish Wikipedia atoms.
--
-- Run in the Supabase SQL editor (project bfldflbkebyapfagsxnr) after sql/030.
-- Safe to run again: "create or replace" and updates that find nothing the
-- second time. Nothing here weakens SECURITY.md: no table changes, RLS stays
-- on, the new functions are server-only with explicit grants and revokes, and
-- nothing is deleted.
--
-- Why: a Wikinews extract keeps the footnote marks of its inline references
-- as plain text ("can be found here[1] (warning", "the United States [1], a
-- Colombian ally", "(EICTA, [1])", "under extreme stress.[1] They also say"),
-- and the Spanish Wikipedia summary keeps the tags editors leave inside a
-- sentence ("como drag queen.[cita requerida] Derya Seyhan Arman es"; the
-- English summary strips them). On the Commons of 14 December 2026, 52 of
-- the 3,599 wikinews atoms carry a mark ([1] in every one, [6] the highest)
-- and 16 of the 2,552 wikipedia_es atoms carry a tag. The search index reads
-- them as words, the page shows them and Zeus quotes them as part of the
-- sentence. The ingester now takes them out as it reads the extract
-- (withoutFootnoteMarks and withoutMaintenanceTags in
-- functions/olo-ingest/text.ts); this file does the same for what is already
-- stored, for those two sources only: "[8]-anuleno" in a Spanish chemistry
-- article, "[23]" in an arXiv abstract and "[1] f." in an Archive catalogue
-- line are not marks, so no other source is touched.

-- ---------------------------------------------------------------------------
-- 1. The same rewrites as the ingester's. A footnote mark is one or two
--    digits in square brackets, taken with the comma or space before it; a
--    maintenance tag is one of the listed phrases in square brackets, taken
--    with the space before it (case-insensitive). Runs of spaces close up.
-- ---------------------------------------------------------------------------
create or replace function public.olo_without_footnote_marks(p_text text)
returns text language sql immutable as $$
  select btrim(regexp_replace(regexp_replace(coalesce(p_text, ''), ',?\s*\[\d{1,2}\]', '', 'g'), '\s+', ' ', 'g'))
$$;

revoke execute on function public.olo_without_footnote_marks(text) from public, anon, authenticated;
grant execute on function public.olo_without_footnote_marks(text) to service_role;

create or replace function public.olo_without_maintenance_tags(p_text text)
returns text language sql immutable as $$
  select btrim(regexp_replace(regexp_replace(coalesce(p_text, ''),
    '\s*\[(?:cita requerida|citation needed|aclaraci[oó]n requerida|clarification needed|verification needed|better source needed|sin fuente|fuente insuficiente|dead link|enlace roto|original research\?|according to whom\?|by whom\?|who\?|when\?|which\?|where\?|why\?|dubious(?: [^\]]{0,20})?|¿[^\]]{1,30}\?|nota \d{1,3}|n\.? ?\d{1,3})\]', '', 'gi'), '\s+', ' ', 'g'))
$$;

revoke execute on function public.olo_without_maintenance_tags(text) from public, anon, authenticated;
grant execute on function public.olo_without_maintenance_tags(text) to service_role;

-- ---------------------------------------------------------------------------
-- 2. Look before changing: how many atoms each rule would rewrite, per
--    source, over the whole Commons. Expect 52 wikinews (and 18 archive_org,
--    8 openalex, 5 pubmed, 4 arxiv, 1 gutenberg, 1 doaj, 1 wikipedia_es that
--    the update below leaves alone) for the marks, and 16 wikipedia_es for
--    the tags, on the Commons of 14 December 2026. The tag count compares
--    against the text with its spaces closed up, so an older atom stored
--    with doubled spaces does not count as one with a tag.
-- ---------------------------------------------------------------------------
select s.slug,
       count(*) filter (where a.title ~ ',?\s*\[\d{1,2}\]' or a.summary ~ ',?\s*\[\d{1,2}\]' or a.content ~ ',?\s*\[\d{1,2}\]') as footnote_marks,
       count(*) filter (where public.olo_without_maintenance_tags(a.title) <> btrim(regexp_replace(a.title, '\s+', ' ', 'g'))
                           or public.olo_without_maintenance_tags(coalesce(a.summary, '')) <> btrim(regexp_replace(coalesce(a.summary, ''), '\s+', ' ', 'g'))
                           or public.olo_without_maintenance_tags(coalesce(a.content, '')) <> btrim(regexp_replace(coalesce(a.content, ''), '\s+', ' ', 'g'))) as maintenance_tags
from public.olo_atoms a join public.olo_sources s on s.id = a.source_id
group by s.slug
having count(*) filter (where a.title ~ ',?\s*\[\d{1,2}\]' or a.summary ~ ',?\s*\[\d{1,2}\]' or a.content ~ ',?\s*\[\d{1,2}\]') > 0
    or count(*) filter (where public.olo_without_maintenance_tags(a.title) <> btrim(regexp_replace(a.title, '\s+', ' ', 'g'))
                           or public.olo_without_maintenance_tags(coalesce(a.summary, '')) <> btrim(regexp_replace(coalesce(a.summary, ''), '\s+', ' ', 'g'))
                           or public.olo_without_maintenance_tags(coalesce(a.content, '')) <> btrim(regexp_replace(coalesce(a.content, ''), '\s+', ' ', 'g'))) > 0
order by s.slug;

-- ---------------------------------------------------------------------------
-- 3. Rewrite them, each rule for the source it was written for. content_hash
--    is sha256 of title, summary and content joined by newlines (the
--    ingester's store(), summary and content as '' when null), so it is
--    computed again the same way and the duplicate check keeps matching; an
--    atom whose new text another atom already holds is left alone.
--    norm_hash (sql/009) is left as it is, as in sql/021.
-- ---------------------------------------------------------------------------
with fixed as (
  select a.id,
         case when s.slug = 'wikinews' then public.olo_without_footnote_marks(a.title) else public.olo_without_maintenance_tags(a.title) end as title,
         case when a.summary is null then null when s.slug = 'wikinews' then public.olo_without_footnote_marks(a.summary) else public.olo_without_maintenance_tags(a.summary) end as summary,
         case when a.content is null then null when s.slug = 'wikinews' then public.olo_without_footnote_marks(a.content) else public.olo_without_maintenance_tags(a.content) end as content
  from public.olo_atoms a join public.olo_sources s on s.id = a.source_id
  where (s.slug = 'wikinews' and (a.title ~ ',?\s*\[\d{1,2}\]' or a.summary ~ ',?\s*\[\d{1,2}\]' or a.content ~ ',?\s*\[\d{1,2}\]'))
     or (s.slug in ('wikipedia', 'wikipedia_es') and (a.title ~ '\[' or a.summary ~ '\[' or a.content ~ '\['))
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
-- 4. Check: no wikinews atom holds a mark and no Wikipedia atom holds a tag.
-- ---------------------------------------------------------------------------
select count(*) filter (where s.slug = 'wikinews') as wikinews_with_marks,
       count(*) filter (where s.slug <> 'wikinews') as wikipedia_with_tags
from public.olo_atoms a join public.olo_sources s on s.id = a.source_id
where (s.slug = 'wikinews' and (a.title ~ ',?\s*\[\d{1,2}\]' or a.summary ~ ',?\s*\[\d{1,2}\]' or a.content ~ ',?\s*\[\d{1,2}\]'))
   or (s.slug in ('wikipedia', 'wikipedia_es') and (public.olo_without_maintenance_tags(a.title) <> btrim(regexp_replace(a.title, '\s+', ' ', 'g'))
        or public.olo_without_maintenance_tags(coalesce(a.summary, '')) <> btrim(regexp_replace(coalesce(a.summary, ''), '\s+', ' ', 'g'))
        or public.olo_without_maintenance_tags(coalesce(a.content, '')) <> btrim(regexp_replace(coalesce(a.content, ''), '\s+', ' ', 'g'))));
