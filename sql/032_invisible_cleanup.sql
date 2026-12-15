-- Olo Commons: take the invisible characters out of stored atoms and decode
-- the Windows-1252 control characters some of them carry.
--
-- Run in the Supabase SQL editor (project bfldflbkebyapfagsxnr) after sql/031.
-- Safe to run again: "create or replace" and an update that finds nothing the
-- second time. Nothing here weakens SECURITY.md: no table changes, RLS stays
-- on, the new function is server-only with explicit grants and revokes, and
-- nothing is deleted.
--
-- Why: a few characters print nothing and split a word in two for the search
-- index, the exact-quote check Zeus is scored on and the reader: the soft
-- hyphen ("environ<U+00AD>mentally", "bio<U+00AD>diversity", "perí<U+00AD>odo"),
-- the zero-width space ("Cyber <U+200B><U+200B>Bullying",
-- "clini<U+200B>caltr<U+200B>ials.gov"), the left-to-right mark the Spanish
-- Wikipedia summary keeps after a place name ("Salamanca<U+200E>, España"),
-- the direction embeddings an Arabic abstract came wrapped in, the word
-- joiner and the byte-order mark. The C1 control characters (U+0080 to
-- U+009F) are Windows-1252 bytes a source read as code points: data.gov
-- descriptions say "<U+0091>High<U+0092> accuracy" and "(1980<U+0096>2010)", a
-- DOAJ abstract "each other<U+0092>s roles", a Gutenberg title "coe<U+009C>ur".
-- On the Commons of 15 December 2026, 75 atoms from ten sources carried one
-- of these (wikipedia_es 29, wikinews 12, data_gov 9, archive_org 5, doaj 5,
-- pubmed 3, openalex 3, wikidata 3, wikipedia 2, gutenberg 1). The ingester
-- now takes them out of every text it stores (withoutInvisibles, inside
-- clean(), in functions/olo-ingest/text.ts); this file does the same for
-- what is already stored. The zero-width joiner and non-joiner are kept
-- between two letters, where Persian, Malayalam and Kannada shape words with
-- them, and taken out next to a space, a digit, punctuation or the end of the
-- text (the non-letters are spelt out, ASCII plus a few common marks, not
-- taken from a locale's character class, so this file and the ingester agree
-- whatever locale the database runs in: a Kannada virama is a mark, not
-- punctuation, and the joiner after it stays); the replacement character
-- U+FFFD is a sign of text damaged at the source and stays.

-- ---------------------------------------------------------------------------
-- 1. The same rewrite as the ingester's. Windows-1252 first (the quotes and
--    dashes spelt as the ingester spells its entities: ' " - ...), the other
--    controls to a space, then the always-invisible characters, then the
--    joiners next to a non-letter, then runs of spaces close up.
-- ---------------------------------------------------------------------------
create or replace function public.olo_without_invisibles(p_text text)
returns text language sql immutable as $$
  select btrim(regexp_replace(
    regexp_replace(
      regexp_replace(
        regexp_replace(
          regexp_replace(
            replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(
            replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(
              coalesce(p_text, ''),
              chr(128), '€'), chr(130), ''''), chr(131), 'ƒ'), chr(132), '"'), chr(133), '...'), chr(134), '†'), chr(135), '‡'),
              chr(136), 'ˆ'), chr(137), '‰'), chr(138), 'Š'), chr(139), '‹'), chr(140), 'Œ'), chr(142), 'Ž'),
              chr(145), ''''), chr(146), ''''), chr(147), '"'), chr(148), '"'), chr(149), '•'), chr(150), '-'), chr(151), '-'),
              chr(152), '˜'), chr(153), '™'), chr(154), 'š'), chr(155), '›'), chr(156), 'œ'), chr(158), 'ž'), chr(159), 'Ÿ'),
            '[\x01-\x08\x0b\x0c\x0e-\x1f\x7f-\x9f]', ' ', 'g'),
          '[\u00ad\u200b\u200e\u200f\u202a-\u202e\u2060-\u2064\u2066-\u2069\ufeff]', '', 'g'),
        '(^|[\s0-9!-/:-@\x5b-\x60{-~\u00ab\u00bb\u060c\u061b\u061f\u201c\u201d\u2018\u2019\u2026])[\u200c\u200d]+', '\1', 'g'),
      '[\u200c\u200d]+([\s0-9!-/:-@\x5b-\x60{-~\u00ab\u00bb\u060c\u061b\u061f\u201c\u201d\u2018\u2019\u2026]|$)', '\1', 'g'),
    '\s+', ' ', 'g'))
$$;

revoke execute on function public.olo_without_invisibles(text) from public, anon, authenticated;
grant execute on function public.olo_without_invisibles(text) to service_role;

-- ---------------------------------------------------------------------------
-- 2. Look before changing: how many atoms the rule would rewrite, per source,
--    over the whole Commons. Expect 72 on the Commons of 15 December 2026
--    (wikipedia_es 29, wikinews 12, data_gov 9, archive_org 5, doaj 5,
--    pubmed 3, openalex 3, wikidata 3, wikipedia 2, gutenberg 1; three more
--    atoms carry only joiners between letters and are left as they are). The
--    comparison is against the text with its spaces closed up, so an older
--    atom stored with doubled spaces does not count.
-- ---------------------------------------------------------------------------
select s.slug, count(*) as atoms_to_rewrite
from public.olo_atoms a join public.olo_sources s on s.id = a.source_id
where public.olo_without_invisibles(a.title) <> btrim(regexp_replace(a.title, '\s+', ' ', 'g'))
   or public.olo_without_invisibles(coalesce(a.summary, '')) <> btrim(regexp_replace(coalesce(a.summary, ''), '\s+', ' ', 'g'))
   or public.olo_without_invisibles(coalesce(a.content, '')) <> btrim(regexp_replace(coalesce(a.content, ''), '\s+', ' ', 'g'))
group by s.slug
order by s.slug;

-- ---------------------------------------------------------------------------
-- 3. Rewrite them. content_hash is sha256 of title, summary and content
--    joined by newlines (the ingester's store(), summary and content as ''
--    when null), so it is computed again the same way and the duplicate check
--    keeps matching; an atom whose new text another atom already holds is
--    left alone. norm_hash (sql/009) is left as it is, as in sql/021.
-- ---------------------------------------------------------------------------
with fixed as (
  select a.id,
         public.olo_without_invisibles(a.title) as title,
         case when a.summary is null then null else public.olo_without_invisibles(a.summary) end as summary,
         case when a.content is null then null else public.olo_without_invisibles(a.content) end as content
  from public.olo_atoms a
  where a.title ~ '[\x01-\x08\x0b\x0c\x0e-\x1f\x7f-\x9f\u00ad\u200b-\u200f\u202a-\u202e\u2060-\u2064\u2066-\u2069\ufeff]'
     or a.summary ~ '[\x01-\x08\x0b\x0c\x0e-\x1f\x7f-\x9f\u00ad\u200b-\u200f\u202a-\u202e\u2060-\u2064\u2066-\u2069\ufeff]'
     or a.content ~ '[\x01-\x08\x0b\x0c\x0e-\x1f\x7f-\x9f\u00ad\u200b-\u200f\u202a-\u202e\u2060-\u2064\u2066-\u2069\ufeff]'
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
-- 4. Check: no atom is left that the rule would still change. Expect 0.
-- ---------------------------------------------------------------------------
select count(*) as atoms_still_to_rewrite
from public.olo_atoms a
where public.olo_without_invisibles(a.title) <> btrim(regexp_replace(a.title, '\s+', ' ', 'g'))
   or public.olo_without_invisibles(coalesce(a.summary, '')) <> btrim(regexp_replace(coalesce(a.summary, ''), '\s+', ' ', 'g'))
   or public.olo_without_invisibles(coalesce(a.content, '')) <> btrim(regexp_replace(coalesce(a.content, ''), '\s+', ' ', 'g'));
