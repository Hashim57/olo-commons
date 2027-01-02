-- Olo Commons: the tables of contents stored since sql/048.
--
-- Run in the Supabase SQL editor (project bfldflbkebyapfagsxnr) after sql/048
-- and sql/049 (either order gives the same text: no atom is in two of the
-- files). Safe to run again: each trim asks that the stored text still begin
-- with what it keeps and still be longer than it. Nothing here weakens
-- SECURITY.md: no table, policy or grant changes, RLS stays on, and every
-- statement names atoms of one source by id, each read.
--
-- Why (2 January 2027, whole live Commons, 33,411 atoms): the contents-list
-- rule of sql/048 (withoutContentsList in functions/olo-ingest/text.ts, 31
-- December) is not yet on the live ingester, whose Deploy Edge Functions run
-- waits for approval, so three more Internet Archive descriptions with a
-- pasted table of contents were stored on 1 and 2 January: a navy electronics
-- volume whose chapters follow "The chapters in this third book ... are:", an
-- army casualty evacuation publication whose list begins "PREFACE v
-- INTRODUCTION vi Chapter 1 MANUAL EVACUATION METHODS 1-1", and a navy awards
-- manual whose list is ruled with dashes and underscores ("Recommendations
-- ----- --- --- ------ 1", "Brevet Medal __ _______ ____ 6"), which the rule
-- of 31 December did not read because it knew dot leaders only; since today
-- it reads dash and underscore leaders too (CONTENTS_LEADERS_SRC, text.ts;
-- zeus/quality.py mirrors it), and over every live atom the wider rule
-- changes that one atom and no atom of any other source. All three keep a
-- description once the list is gone, so none is deleted.
--
-- The rule is not written in SQL, so this file names each atom by id and
-- carries the text the rule keeps, as sql/048 did. Each trim is guarded by
-- the stored text still beginning with the kept text and being longer than
-- it, so an atom whose text has since changed is left alone. The summary is
-- the first 600 characters of the kept text, trimmed, as the ingester stores
-- it. content_hash is computed again as the ingester does (sha256 of title,
-- summary and content joined by newlines); an atom whose new text another
-- atom already holds is left alone, as in sql/034 to sql/049. The embedding
-- is left: it was computed over the title and the first 1,500 characters of
-- the description, and the description that stays was in it; the search
-- index (tsv) is a generated column and follows the text.

begin;

-- ---------------------------------------------------------------------------
-- 1. Look before changing. Expect the 3 rows below on the Commons of
--    2 January 2027, fewer if some were already done.
-- ---------------------------------------------------------------------------
select a.id, left(a.title, 60) as title, length(coalesce(a.content, '')) as chars, left(coalesce(a.content, a.summary), 120) as body_start
from public.olo_atoms a join public.olo_sources s on s.id = a.source_id
where s.slug = 'archive_org'
  and a.id in ('f1e0bbc5-0091-4ae2-975a-01db3f885bdb', '194d725a-f448-4eee-8c80-2b438bb29300', 'e09e73c7-12ce-4985-bbad-81adc33f15f7')
order by a.id;

-- ---------------------------------------------------------------------------
-- 2. Trim the three: the text each keeps is what the ingester would store
--    today (withoutContentsList on the stored body).
-- ---------------------------------------------------------------------------
with kept(id, body) as (values
  ('f1e0bbc5-0091-4ae2-975a-01db3f885bdb', -- Fundamentals of Electronics, Volume 2: Power Supplies and Amplifiers
   'This book is part of a nine-volume set. The chapters in this third book about Power Supplies and Amplifiers are:'),
  ('194d725a-f448-4eee-8c80-2b438bb29300', -- ATP 4-25.13 Casualty Evacuation
   'Army Techniques Publication # ATP 4-25.13 Casualty Evacuation 2013-02-15.'),
  ('e09e73c7-12ce-4985-bbad-81adc33f15f7', -- Decorations, Medals, Ribbons, Badges of the United States Navy, Marine Corps and Coast Guard 1861-1948
   'NAVPERS 15,790 The primary purpose of decorations, medals, commendations and citations, either individual or by units, is to recognize and reward acts or services of distinction which were above and beyond that normally expected and which distinguished the individual or unit among those performing similar acts or services.')
), hashed as (
  select k.id, k.body, left(k.body, 600) as summary, a.title,
         encode(sha256(convert_to(a.title || E'\n' || left(k.body, 600) || E'\n' || k.body, 'UTF8')), 'hex') as new_hash
  from kept k join public.olo_atoms a on a.id = k.id::uuid join public.olo_sources s on s.id = a.source_id
  where s.slug = 'archive_org'
    and left(a.content, length(k.body)) = k.body
    and length(a.content) > length(k.body)
)
update public.olo_atoms a
set content = h.body,
    summary = h.summary,
    content_hash = h.new_hash
from hashed h
where a.id = h.id::uuid
  and not exists (select 1 from public.olo_atoms o where o.id <> a.id and o.content_hash = h.new_hash);

-- ---------------------------------------------------------------------------
-- 3. Check: no trimmed atom longer than its kept text. Expect 0.
-- ---------------------------------------------------------------------------
with kept(id, chars) as (values
  ('f1e0bbc5-0091-4ae2-975a-01db3f885bdb', 112),
  ('194d725a-f448-4eee-8c80-2b438bb29300', 73),
  ('e09e73c7-12ce-4985-bbad-81adc33f15f7', 324)
)
select count(*) as contents_lists_left
from kept k join public.olo_atoms a on a.id = k.id::uuid
where length(a.content) > k.chars;

commit;
