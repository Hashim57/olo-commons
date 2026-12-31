-- Olo Commons: the tables of contents pasted into Internet Archive descriptions.
--
-- Run in the Supabase SQL editor (project bfldflbkebyapfagsxnr) after sql/047.
-- Safe to run again: the deletes find nothing the second time, and each trim
-- asks that the stored text still be longer than what it keeps. Nothing here
-- weakens SECURITY.md: no table, policy or grant changes, RLS stays on, and
-- every statement names atoms of one source by id, each read.
--
-- Why (31 December 2026, whole live Commons, 32,512 atoms): an uploader
-- pastes the contents page of a scanned book into the item's description,
-- so what the Commons stores and serves as a passage is the chapter
-- headings with their page numbers ("Pearl Harbor 63 The Solomons Campaign
-- 66 Guadalcanal 67", "Chapter 1 Personnel and Weapons 1-1 Chapter 2 Basic
-- Tactical Doctrine 2-1", "Table of Contents Author's Preface ... Chapter 1:
-- Thinking About Thinking; Chapter 2: ..."). The list names the parts of the
-- book, which the scan's own pages do, and says nothing a reader could
-- check. Since today the ingester cuts the list off the description before
-- it measures what the description says (withoutContentsList in
-- functions/olo-ingest/text.ts, applied in archiveCandidates; zeus/quality.py
-- mirrors it), so a description that was only its contents page is refused
-- and one with a summary before the list keeps the summary. Read over every
-- live atom the rule touches 16 archive_org descriptions and no atom of any
-- other source (one data_gov body, the legend of a land-cover raster, would
-- match the pattern and is left alone because the rule runs on archive_org
-- only); the TypeScript and the Python name the same 16 and agree on the text
-- each keeps. Eight of them were only their title, number and date before
-- the list, or nothing at all, and go (part 2); eight keep a description
-- (part 3): a publisher's blurb, a paragraph on a manual series, "This manual
-- was written for men in the Navy ...", a series name with its date.
--
-- The measure ("what is left") spans several functions and is not written in
-- SQL, so this file names each atom by id and carries the text the rule
-- keeps, as sql/038 did for LaTeX. Each delete is guarded by the source and by
-- the contents list that made the atom a stub (a heading and a page number
-- five times over, or the "Contents" label), and each trim by the stored text
-- still beginning with what is kept and being longer than it, so an atom whose
-- text has since changed is left alone. content_hash is computed again as the
-- ingester does (sha256 of title, summary and content joined by newlines); an
-- atom whose new text another atom already holds is left alone, as in sql/034
-- to sql/047. The embedding is left: it was computed over the title and the
-- first 1,500 characters of the description, the title and the summary that
-- stay were in it, and the chapter list that goes was about the same book;
-- the search index (tsv) is a generated column and follows the text.

begin;

-- ---------------------------------------------------------------------------
-- 1. Look before changing. Expect the 16 rows below on the Commons of
--    31 December 2026 (8 to delete, 8 to trim), fewer if some were already
--    done.
-- ---------------------------------------------------------------------------
select a.id, left(a.title, 60) as title, length(coalesce(a.content, '')) as chars, left(coalesce(a.content, a.summary), 100) as body
from public.olo_atoms a join public.olo_sources s on s.id = a.source_id
where s.slug = 'archive_org'
  and a.id in ('351b1da0-3b48-4427-8113-8bcb6673e22e', '38628d67-9bf8-49af-9f72-e269204d3f6a', '3c68ceec-d7c9-47f3-b018-4e4f387b0010',
               '4797f2cb-45e2-4539-95a3-2a6f478034e3', '495cd1c6-8150-4c84-9e96-cd17e76994fd', '6fce8636-cd57-4f28-9f30-7fcdfe47176b',
               'aa064f8b-1b8f-4e74-96b5-fa532da03259', 'b4046aca-1b72-49f9-9dee-89ab8671b895', '04e1e041-a4cf-4911-a3dc-ce923f9fc204',
               '050343d0-0c3c-46cd-8e5f-a250de32e00f', '09be6c51-6c87-4cb7-a3c0-1c03fcaec29a', '18196193-3cce-41c1-8f1d-9edd6ff85cb5',
               '89b63d85-fa5d-4b07-bcee-9e74b7fbc625', '9f85214b-f475-4c14-acda-9c1a2ae124a8', 'c7deac90-baef-43a0-802b-21fa36e7bbb6',
               'e08ba452-4155-406d-a280-40d630e395b1')
order by a.id;

-- ---------------------------------------------------------------------------
-- 2. Delete the eight that were only their title, number and date before the
--    list (links go with them through the foreign keys).
--
--    351b1da0  FM 55-506-1 Basic Electricity                                  what was left: "FM 55-506-1 Basic Electricity . 1977-04-22"
--    38628d67  FM 3-55.93 Long Range Unit Surveillance Operations             what was left: "US Army Field Manual # FM 3-55.93 Long Range Unit Surveillance Operati"
--    3c68ceec  FM 30-102 Opposing Forces: Europe                              what was left: "FM 30-102 Opposing Forces: Europe . 1977-11-18"
--    4797f2cb  Electronics Technician 3 Navy Training Course (NAVPERS 10188   what was left: ""
--    495cd1c6  FM 6-02.53 Tactical Radio Operations                           what was left: "FM 6-02.53 Tactical Radio Operations August 2009"
--    6fce8636  Medical Aspects Of Chemical And Biological Warfare             what was left: ""
--    aa064f8b  Military Preventive Medicine: Mobilization and Deployment Vo   what was left: ""
--    b4046aca  THE HISTORY OF THE MEDICAL DEPARTMENT OF THE UNITED STATES N   what was left: "Navmed P-5031"
-- ---------------------------------------------------------------------------
delete from public.olo_atoms a
using public.olo_sources s
where s.id = a.source_id and s.slug = 'archive_org'
  and a.id in ('351b1da0-3b48-4427-8113-8bcb6673e22e', '38628d67-9bf8-49af-9f72-e269204d3f6a', '3c68ceec-d7c9-47f3-b018-4e4f387b0010',
               '4797f2cb-45e2-4539-95a3-2a6f478034e3', '495cd1c6-8150-4c84-9e96-cd17e76994fd', '6fce8636-cd57-4f28-9f30-7fcdfe47176b',
               'aa064f8b-1b8f-4e74-96b5-fa532da03259', 'b4046aca-1b72-49f9-9dee-89ab8671b895')
  and (coalesce(a.content, a.summary) ~ '([A-Z][^0-9.,;:#()\[\]/]{1,80}[ .]{1,120}([0-9]{1,3}( ?-[0-9]{1,3})?|[ivxl]{1,6}|[A-Z]-[l1])( |$)){5,}'
       or coalesce(a.content, a.summary) ~ '\m(Table of Contents|TABLE OF CONTENTS|Contents|CONTENTS)\M');

-- ---------------------------------------------------------------------------
-- 3. Trim the eight that keep a description: the text each keeps is what the
--    ingester would store today (withoutContentsList on the stored body).
-- ---------------------------------------------------------------------------
with kept(id, body) as (values
  ('04e1e041-a4cf-4911-a3dc-ce923f9fc204', -- Psychology of Intelligence Analysis
   'Center for the Study of Intelligence, Central Intelligence Agency 1999'),
  ('050343d0-0c3c-46cd-8e5f-a250de32e00f', -- TC 9-64 Communications-Electronics Fundamentals: Wave Propag
   'U.S. Army Training Circular # TC 9-64 Communications-Electronics Fundamentals: Wave Propagation, Transmission Lines, and Antennas. 2004-07.'),
  ('09be6c51-6c87-4cb7-a3c0-1c03fcaec29a', -- Fundamentals of Electronics, Volume 1b: Basic Electricity, A
   'This book is part of a nine-volume set. The chapters in this second book about Alternating Current are:'),
  ('18196193-3cce-41c1-8f1d-9edd6ff85cb5', -- PAM 550-81 North Korea A Country Study, 5th Edition
   'DA PAM 550-81 North Korea: A Country Study . 2008 ISBN 978-0-8444-1188-0'),
  ('89b63d85-fa5d-4b07-bcee-9e74b7fbc625', -- Draftsman 2, NAVPERS 10473
   'This manual was written for men in the Navy and Naval Reserve who are studying for advancement to Draftsman 2. The qualifications for advancement are listed in appendix II.'),
  ('9f85214b-f475-4c14-acda-9c1a2ae124a8', -- Differential Diagnosis Chapmann
   'Chapman and Nakielny’s Aids to Radiological Differential Diagnosis has become a classic resource for trainees and practitioners worldwide, to hone their knowledge of radiological differential diagnosis for the most commonly encountered conditions throughout the body. It is an invaluable quick-reference companion in everyday practice, as well as an essential study tool when preparing for the FRCR or similar examinations. View more > Key Features Lists of differential diagnoses. Notes on radiological apperances. Ideal for preparation for radiological examinations.'),
  ('c7deac90-baef-43a0-802b-21fa36e7bbb6', -- TC 9-60 Communications-Electronics Fundamentals: Basic Princ
   'U.S. Army Training Circular # TC 9-60 Communications-Electronics Fundamentals: Basic Principles of Alternating Current and Direct Current. August 2004.'),
  ('e08ba452-4155-406d-a280-40d630e395b1', -- Antennas and radio propagation
   'TM 11-666 Antennas And Radio Propagation 1953-02-09 ELECTRONIC FUNDAMENTALS SERIES The manuals on electronic fundamentals form a progressive series of educational texts which present the theory and application of electronics for the military services. The series starts with the basic electrical fundamentals and extends to the most recent technical concepts, as applied to telegraphy, telephony, radio, loran, facsimile, radio direction finding, radar, meteorological radio, television, and other military equipments. See SR 310-20-4 for published, available manuals in this series.')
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

update public.olo_sources s set atoms = (select count(*) from public.olo_atoms a where a.source_id = s.id) where s.slug = 'archive_org';

-- ---------------------------------------------------------------------------
-- 4. Check: none of the eight left, and no trimmed atom longer than its kept
--    text. Expect 0 and 0.
-- ---------------------------------------------------------------------------
select count(*) as contents_records_left
from public.olo_atoms a
where a.id in ('351b1da0-3b48-4427-8113-8bcb6673e22e', '38628d67-9bf8-49af-9f72-e269204d3f6a', '3c68ceec-d7c9-47f3-b018-4e4f387b0010',
               '4797f2cb-45e2-4539-95a3-2a6f478034e3', '495cd1c6-8150-4c84-9e96-cd17e76994fd', '6fce8636-cd57-4f28-9f30-7fcdfe47176b',
               'aa064f8b-1b8f-4e74-96b5-fa532da03259', 'b4046aca-1b72-49f9-9dee-89ab8671b895');

with kept(id, chars) as (values
  ('04e1e041-a4cf-4911-a3dc-ce923f9fc204', 70),
  ('050343d0-0c3c-46cd-8e5f-a250de32e00f', 139),
  ('09be6c51-6c87-4cb7-a3c0-1c03fcaec29a', 103),
  ('18196193-3cce-41c1-8f1d-9edd6ff85cb5', 72),
  ('89b63d85-fa5d-4b07-bcee-9e74b7fbc625', 172),
  ('9f85214b-f475-4c14-acda-9c1a2ae124a8', 568),
  ('c7deac90-baef-43a0-802b-21fa36e7bbb6', 151),
  ('e08ba452-4155-406d-a280-40d630e395b1', 583)
)
select count(*) as contents_lists_left
from kept k join public.olo_atoms a on a.id = k.id::uuid
where length(a.content) > k.chars;

commit;
