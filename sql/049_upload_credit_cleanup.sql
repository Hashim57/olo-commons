-- Olo Commons: the digitisation credits in Internet Archive descriptions.
--
-- Run in the Supabase SQL editor (project bfldflbkebyapfagsxnr) after sql/048
-- (either order gives the same text: no atom is in both files). Safe to run
-- again: the deletes find nothing the second time, and each trim asks that the
-- stored text still carry the credit and still be longer than what it keeps.
-- Nothing here weakens SECURITY.md: no table, policy or grant changes, RLS
-- stays on, and every statement names atoms of one source by id, each read.
--
-- Why (1 January 2027, whole live Commons, 32,965 atoms): the military
-- libraries that upload field manuals to the Internet Archive end the
-- description with a credit to themselves and their address, after the quoted
-- extract of the manual and with no stop before the address ('... nonnuclear
-- warfare." Digitized by the Combined Arms Research Library Digital Library,
-- US Army Combined Arms Center. http://cgsc.cdmhost.com/cdm/', '... accessory
-- equipment." Digitized by AHEC (U.S. Army Heritage Collections)
-- http://www.carlisle.army.mil/ahec/'), and other uploaders write "Digitized
-- by http://www.afhso.af.mil/", "Digitized from the microfilm by
-- http://www.fultonhistory.com." or "Originally digitized by unwcc.org". The
-- credit says who scanned the item and nothing about it, and the Commons
-- stored and served it as part of the passage. The ingester's credit rule
-- (withoutUploadCredit in functions/olo-ingest/text.ts) read the older shapes
-- ("Book digitized by Google from the library of Harvard University ...",
-- "Uploaded by Public.Resource.Org.") in its stub measure only; since today it
-- reads these shapes too and is applied to the stored archive_org description
-- (archiveCandidates, sources.ts; zeus/quality.py mirrors it). Read over every
-- live atom the rule cuts a credit from 57 archive_org descriptions and from
-- no atom of any other source; the TypeScript and the Python name the same 57
-- and agree on the text each keeps. Two of them were only their title, a
-- collection name and the credit, and go (part 2); 55 keep their description
-- (part 3), which is the same text with the credit taken out.
--
-- The rule is not written in SQL (the sentence end before the credit, the
-- address after it), so this file names each atom by id and carries the text
-- the rule keeps, as sql/048 did for the contents lists. Each delete is
-- guarded by the source and by the credit that made the atom a stub, and each
-- trim by the stored text still carrying a credit and being longer than what
-- is kept, so an atom whose text has since changed is left alone. The summary
-- is the first 600 characters of the kept text, trimmed, as the ingester
-- stores it.
-- content_hash is computed again as the ingester does (sha256 of title,
-- summary and content joined by newlines); an atom whose new text another
-- atom already holds is left alone, as in sql/034 to sql/048. The embedding is
-- left: it was computed over the title and the first 1,500 characters of the
-- description, the description that stays was in it, and the credit that
-- goes named the same library; the search index (tsv) is a generated column
-- and follows the text. A dash inside a kept text is written as chr(8212), so
-- that this file holds none.

begin;

-- ---------------------------------------------------------------------------
-- 1. Look before changing. Expect the 57 rows below on the Commons of
--    1 January 2027 (2 to delete, 55 to trim), fewer if some were already
--    done.
-- ---------------------------------------------------------------------------
select a.id, left(a.title, 60) as title, length(coalesce(a.content, '')) as chars, right(coalesce(a.content, a.summary), 100) as body_end
from public.olo_atoms a join public.olo_sources s on s.id = a.source_id
where s.slug = 'archive_org'
  and a.id in ('f4f533da-6a1d-4b76-9a4a-1c77cb554abe', 'b4905460-c758-47b3-b5ec-42131895ccab', 'adebece0-6d1a-4b2d-bf54-815df68ef69a',
               '6fe83631-ab20-46e5-98d9-56ff05555b30', '979db000-d165-4e1a-8840-4158e1a69a8a', 'e9411434-1084-4c02-a93b-4cc3794fa38f',
               'cf0eb5e2-c63b-4908-9662-a92877e21bd1', '2aeb4bcf-4d00-4706-990e-34115811c47d', '7ab40258-d7c9-419d-aef9-c9c4118b0c16',
               'a6245cae-c50d-4b42-934b-6b8f49b3953d', 'c29a28e1-be12-4dab-bcbc-ad14beabbbae', 'ca516499-95ee-446c-94f1-fe69c1452e5e',
               '02d9b7ba-18da-4caa-aa57-3fc60b1b753f', '98211fcf-d677-46c2-b6d1-b9c578206085', '577987e5-b038-46d6-84b8-a8f284e80067',
               '1cc4d1da-3dab-4d2d-8eda-57e8e805a157', 'cec5ab0a-a9ea-404a-968d-7e611b66bc41', '45edfb4f-f672-416c-908c-99fe486fbee5',
               'da59c53b-3fd2-4e5d-a0dd-75b85dbd8f48', '58e75979-a233-4279-9687-85f3ac6ff591', '7357faff-871d-4ac5-9167-095254164d3f',
               '506daf0b-09b1-4376-9221-e3adaeb00ee3', 'fc221469-4799-4c56-821c-763d623b5477', '07dcc8f0-f884-4010-8a88-59008de5fe76',
               '30a258fa-2731-450d-9ed1-2d60c2676e12', '1203b2c6-df17-4ced-a415-83c50b32a32f', '9778dd12-e17e-49cf-a11a-d6e198a5e413',
               '87261386-563d-454e-bb32-72c3995acb9d', '59c380ad-9e7e-4827-ab39-4e294902cc43', '7f573b4e-c7f0-4ade-bc82-1e77e54b1814',
               '8a8510d9-9ecd-482c-8e42-001763c42383', '223ed4e1-f516-4e49-98cf-fb211c8abbd8', '4f606c3c-eae1-489f-bd80-992ef6fb3c10',
               'c797e872-92f3-4c99-99cc-f4849b10d3af', '7b9e2418-ecc2-48db-a11a-47649519b3f6', '28b0d740-39db-4e80-87bd-ef77eb1cec7f',
               '563dbea6-c9bb-4331-94ae-27ea42f426fd', 'cba24cbc-e1d8-4b0a-86e1-fe6e8c68b325', 'daf5e5e9-ec03-4622-ba11-65a3daa68907',
               'd342aede-c1de-4c6e-a68a-37808ef4b831', '87bae8c9-fc82-44e4-b6da-b9824431a79f', '368c7b5d-a645-48ea-ad38-060e0c2fb4d9',
               '6c8f1118-ad78-449a-aae9-fa195ccf475a', '0d7c3386-4740-42f3-afd7-055953d025aa', '45174daf-a857-4a11-86ff-b8d4ad73ead1',
               '3b8a7bdf-20e1-4f3c-a81a-c6afbc2dd706', 'f417896a-ac38-4697-af97-e6f06f1604cb', 'e847718c-61a0-46ca-9ee6-6bfedbc0fb1f',
               'dffc5402-e768-4836-b96b-47dff1444de8', 'b9655118-34d8-4a07-aa1f-960d6d51cd3c', '78526c6f-36b9-44e3-a57d-cb1f0f3af38b',
               'ca767490-7f0b-4373-9431-99b3eff6eb78', '45aa6f30-8676-4a91-9035-bbd075c84901', '02d56743-9133-4276-970d-b8a0bf8e38b5',
               'ac3ff20c-13c2-4800-8ba9-2daf36126d91', '017dc2c4-4ac7-4b97-ac08-b175df0ebd11', '65971bee-38ba-4c81-9a93-9c1181533305')
order by a.id;

-- ---------------------------------------------------------------------------
-- 2. Delete the two that were only their title, a collection name and the
--    credit (links go with them through the foreign keys).
--
--    98211fcf  Parshuram Kalpa Sutra Gaekwad Oriental Series                  what was left: "Collection of Tantric Works."
--    1cc4d1da  California Code of Regulations, (Vol. 30), Title 22, Social Se what was left: "California Code of Regulations, (Vol. 30), Title 22, Social Security ("
-- ---------------------------------------------------------------------------
delete from public.olo_atoms a
using public.olo_sources s
where s.id = a.source_id and s.slug = 'archive_org'
  and a.id in ('98211fcf-d677-46c2-b6d1-b9c578206085', '1cc4d1da-3dab-4d2d-8eda-57e8e805a157')
  and coalesce(a.content, a.summary) ~* '(created and uploaded|digiti[sz]ed( from (the )?(original|microfilm|microfiche|print)s?( copy| edition)?)?|scanned|uploaded|contributed|archived)\s+by';

-- ---------------------------------------------------------------------------
-- 3. Trim the 55 that keep a description: the text each keeps is what the
--    ingester would store today (withoutUploadCredit on the stored body).
-- ---------------------------------------------------------------------------
with kept(id, body) as (values
  ('017dc2c4-4ac7-4b97-ac08-b175df0ebd11', -- PAM 360-518 Know Your Enemy - The Viet Cong
   'PAM 360-518 Know Your Enemy - The Viet Cong 1966-03-08 "Literally translated, the phrase Viet Cong (VC) means Vietnamese Communist, and those who are Viet Cong employ the whole Communist arsenal of deceit and violence. A Viet Cong is a man, woman, or a tough fighter, with words or weapons, for what he is taught to call the “liberation” of South Vietnam-the Republic of Vietnam."'),
  ('02d56743-9133-4276-970d-b8a0bf8e38b5', -- FM 22-10: Leadership
   'FM 22-10: Leadership, March 6, 1951 "The purpose of this manual is to provide military leaders, actual and prospective, with a practical guide for applying the principles of leadership. In the ultimate sense, leadership is not inherent; it depends upon traits which can be developed, and upon the application of techniques which can be learned. It is an art which can be acquired, cultivated, and practiced by anyone who possesses the mental and physical ability and the moral and ethical integrity expected of a commissioned or noncommissioned officer. Developing the art is a continuing process which involves the recognition and practice of the basic traits of leadership and the understanding and application of sound leadership principles and techniques. This manual stresses the importance of self-improvement. The principles, character traits, and procedures set forth are offered as an assistance to the leader in the problem of controlling others. By applying these procedures to his own practice and by analyzing his own traits of character, the leader will possess a yardstick for measuring his own success or failure. Despite this guide, it constantly must be borne in mind that successful leaders of the past were not all of the same pattern; nor did they all use the same methods of attaining success. All of them, hpwever, consciously or unconsciously understood the basic concepts of leadership and successfully practiced many of the techniques presented in this manual. The principles and techniques presented herein are the result of an analysis of outstanding leadership displayed by successful leaders, both military and civilian, of this and other countries. Thorough study of these, combined with actual practice with troops, will develop and foster the high standard of leadership so urgently demanded by our Army today."'),
  ('02d9b7ba-18da-4caa-aa57-3fc60b1b753f', -- FM 17-12 Tank Gunnery
   'FM 17-12 Tank Gunnery 1961-05-03 "This manual is divided into five parts. Part one outlines the purpose and scope of this manual. Part two presents general characteristics of tank armaments, turrets, armament controls, ammunition, and ballistics; part three, the fundamentals of tank gunnery and fire control equipment; part four, the conduct of fire, both direct and indirect; and part five, tank gunnery training, testing, and qualification, familiarization, and practice firing, and procedures for establishing and conducting tank firing ranges."'),
  ('07dcc8f0-f884-4010-8a88-59008de5fe76', -- Project Blue Book Indexes, 1947-1969
   'Indexes for UFO sightings recorded by Project Blue Book extracted from two sets of microfilm reels: the redacted copies transferred to the National Archives in 1975 and the unredacted copies originally held by Maxwell Air Force Base and rediscovered at the National Archives in 1998.'),
  ('0d7c3386-4740-42f3-afd7-055953d025aa', -- TM 30-506 German Military Dictionary: German-English, Englis
   'TM 30-506 German Military Dictionary: German-English, English-German. 1944-05-20 "This dictionary has been intentionally limited in scope to military subject matter and directly related fields. It has been compiled primarily for use by American military personnel with at least a fair knowledge of German."'),
  ('1203b2c6-df17-4ced-a415-83c50b32a32f', -- Victory Garden Leader's Handbook
   '"This handbook offers some suggestions to those who are leading the great drive for Victory Gardens, and points out certain things to watch out for -- common errors which waste seed, fertilizer, land arid labor, and therefore must be most carefully avoided in wartime."'),
  ('223ed4e1-f516-4e49-98cf-fb211c8abbd8', -- FM 21-18 Foot Marches
   'FM 21-18 Foot Marches 1966-11-22 "This manual is a guide to commanders and staffs in the procedures and techniques of foot marches. It describes the march mission, characteristics and types of foot marches, and march training to include planning procedures, duties of commanders, march discipline, march hygiene, and march safety."'),
  ('28b0d740-39db-4e80-87bd-ef77eb1cec7f', -- FM 5-15 Field Fortifications 1959
   'FM 5-15 Field Fortifications 1959-10-08 "This manual provides information on the use of field fortifications and obstacles in proper combinations with mobility and dispersion for the protection of individuals, units, and administrative support installations in the field." "Supersedes FM 5-15, 17 August 1949, and TB ENG 117, 19 December 1955." Includes index TAGO 10025-B, Sept. 1959'),
  ('2aeb4bcf-4d00-4706-990e-34115811c47d', -- Chinese War Crimes Trial Reports
   'Documents from Nationalist Chinese (Taiwan) war crimes trials of Japanese personnel.'),
  ('30a258fa-2731-450d-9ed1-2d60c2676e12', -- Sacramento Jail Register, 1929
   'This jail register includes the prisoner''s name, charge, date of arrest, and bond or deposit amount, the actions taken, and the name of the arresting officer. The register covers January 1929 to October 1929.'),
  ('368c7b5d-a645-48ea-ad38-060e0c2fb4d9', -- The Identification of Indian Butterflies
   'Evans WH (1927) The Identification of Indian Butterflies. BNHS, The Diocesan press, Madras.'),
  ('3b8a7bdf-20e1-4f3c-a81a-c6afbc2dd706', -- The Automotor Journal: 1896 to September 1898
   'A compilation of issues of Automotor Journal from August 1896 to September 1898. From the collection of The Crittenden Automotive Library @ CarsAndRacingStuff.com, more from The Automotor Journal available there.'),
  ('45174daf-a857-4a11-86ff-b8d4ad73ead1', -- TM 9-319 75mm Pack Howitzer M1A1 and Carriage M8
   'TM 9-319 75mm Pack Howitzer M1A1 and Carriage M8 1948-11-17 "This manual is published for the information of the using arms and services. It contains technical information required for the identification, operation, use, and care of the howitzer, carriage, ammunition, and accessory equipment."'),
  ('45aa6f30-8676-4a91-9035-bbd075c84901', -- FM 72-20 Jungle Operations
   'FM 72-20 Jungle Operations 1954-07-24 "This manual describes the difficulties of military operations in a jungle and explains how they may be overcome. It describes how military units may most easily navigate a jungle, and is designed to amplify accepted tactical doctrine and techniques when applied to jungle operations. It tells how to solve the problems of supply and establishes the methods that must be practiced for individual and group survival."'),
  ('45edfb4f-f672-416c-908c-99fe486fbee5', -- TM 5-810-5 Plumbing
   'U.S. Army and U.S Air Force technical manual TM 5-810-5 Plumbing 1990-01-12. CHAPTER 1. GENERAL Purpose Scope Basic principles Drawings Design analysis Central systems CHAPTER 2. MATERIALS AND FIXTURES Fixtures Fixture allowances Selection of piping and storage tank materials Backwater valves and floor drains CHAPTER 3. EQUIPMENT Pumps and ejectors Water pressure booster system Tanks Interceptors Food waste grinders Reverse osmosis water treatment equipment Water softening treatment equipment Central drinking water systems CHAPTER 4. WATER SUPPLY AND DISTRIBUTION Quality of water Protection of water supplys Water service Service water heating CHAPTER 5. WATER PIPING SYSTEMS General layout Water for plantings Standpipes and hose systems for fire protection systems Expansion of piping Water hammer arresters Kitchen and scullery area piping CHAPTER 6. DRAINAGE SYSTEMS Types of systems . Vents and venting Storm drainage APPENDIX A. REFERENCES A-l A-2 LIST OF TABLES Water closet allowances. Lavatory allowances. Fixture allowances for UOPH Fixture allowances for UEPH (minimum number of persons per fixture). Fixture allowances for facilities, where separate toilet facilities are provided for persons other than employees (minimum number of persons per fixture when more than one fixture is required). Size of food waste grinders. Gas heating values. "1-1. Purpose. This manual provides guidance in the design of plumbing systems, together with the criteria for selecting plumbing materials, fixtures, and equipment and is applicable to all elements of the Army or Air Force charged with planning military construction. 1-2. Scope. The design of plumbing will comply with the National Standard Plumbing Code, unless otherwise stated. In general, it is not the intent of this manual to duplicate information contained in this and other standards cited herein, but to reference them as appropriate. Appendix A contains a list of references used in this manual. A plumbing system is considered to consist of water supply distribution system; fixtures, and fixture traps; soil, waste, and vent piping; storm water drainage; and acid and industrial waste disposal systems. The system extends from connections within a structure to a point 5 feet outside the structure."'),
  ('4f606c3c-eae1-489f-bd80-992ef6fb3c10', -- The Fulton (NY) Times, 1881
   'The Fulton Times issues from September 1881 to December 1881. Most issues are present, but some may be missing. Published in Fulton, New York.'),
  ('506daf0b-09b1-4376-9221-e3adaeb00ee3', -- The Automotor Journal: First Half 1904
   'A compilation of issues of Automotor Journal from January to June 1904. From the collection of The Crittenden Automotive Library @ CarsAndRacingStuff.com, more from The Automotor Journal available there.'),
  ('563dbea6-c9bb-4331-94ae-27ea42f426fd', -- Nitisaram Malayalam (Collection of Sanskrit Subhashitas with
   'Malayalam translation of Niti-Saram, a collection of Subhashitas from Sanskrit literature. The Subhashitas are Sanskrit verses that are full of wit and wisdom. Neeti or Niti is art of doing the right action at right time and place. This booklet contains the Malayalam text and translation of the Sanskrit Subhashitas of Nitisara which has been used by Sanskrit as well as Malayalam students and scholars in Kerala for decades. Visit http://malayalamebooks.org/ for more Malayalam E-books.'),
  ('577987e5-b038-46d6-84b8-a8f284e80067', -- UNWCC Lists of War Criminals
   'Lists compiled by the United Nations War Crimes Commission indexing known war criminals during World War II. These records would eventually be consolidated into the CROWCASS lists.'),
  ('58e75979-a233-4279-9687-85f3ac6ff591', -- Simple Sabotage Field Manual, Strategic Services, (Provision
   'January 17, 1944. "This information is to characterize simple sabotage, to outline its possible effects, and to present suggestions for inciting and executing it."'),
  ('59c380ad-9e7e-4827-ab39-4e294902cc43', -- TM 8-230 Army Medical Department Handbook Of Basic Nursing 1
   'TM 8-230 Technical Manual Army Medical Department Handbook Of Basic Nursing 1970-11 "This manual is for use in training medical corps-men, MOS 91A10; medical specialists, MOS 91B20; and clinical specialists, MOS 91C20, in the nursing aspects of medical care and treatment. It also serves as a ready reference for use by other Army Medical Department units and activities."'),
  ('65971bee-38ba-4c81-9a93-9c1181533305', -- Air Corps News Letter, January 1, 1940
   '"The chief purpose of this publication is to distribute information on aeronautics to the flying personnel in the Regular Arny, Reserve Corps, National Guard, and others connected with aviation."'),
  ('6c8f1118-ad78-449a-aae9-fa195ccf475a', -- Fighting Firsts
   '"FOREWORD When the tentacles of warfare reach out and drag a nation into unavoidable conflict three considerations transcend all else in importance. These three are: men, munitions, and money' || chr(8212) || ' collectively known as the "sinews of war." Underlying these essentials prevails the spirit to survive and the will to win. There is need for unfaltering teamwork, but in the final analysis, individual effort is the foundation upon which rests hope for victory. With these thoughts in mind, Fighting Firsts was inspired by a desire to place particular emphasis on the personal roles of outstanding contenders in World War II, to perpetuate the glory that attended their accomplishments. Something never before attempted in a step-by-step recounting of war events, is the goal of the narrator' || chr(8212) || ' the listing of all available names of those men and women who were "firsts" in their line of military effort...."'),
  ('6fe83631-ab20-46e5-98d9-56ff05555b30', -- FM 5-15 Field Fortifications 1968
   'FM 5-15 Field Fortifications 1968-08-09 "This manual is a training guide for small units in the construction of field fortifications, including protected firing positions for weapons, personnel shelters, and defensive obstacles." Supersedes FM 5-15, 26 F ''65 Superseded by FM 5-15, 27 Je ''72 Paperbound'),
  ('7357faff-871d-4ac5-9167-095254164d3f', -- Air Corps News Letter, January 1, 1941
   '"The chief purpose of this publication is to distribute information on aeronautics to the flying personnel in the Regular Army, Reserve Corps, National Guard, and others connected with aviation."'),
  ('78526c6f-36b9-44e3-a57d-cb1f0f3af38b', -- TM 9-729 Light Tank M24
   'TM 9-729 Light Tank M24 1951-05-28 "These instructions are published for the information and guidance of the personnel to whom the materiel is issued. They contain information on the operation and organizational maintenance of the materiel as well as descriptions of major units and their functions in relation to other components of the materiel."'),
  ('7ab40258-d7c9-419d-aef9-c9c4118b0c16', -- Mahanirvana Tantram Pt. Baldeo Prasad Mishra
   'Collection of Tantric Works. Baldeo Prasad Mishra'''),
  ('7b9e2418-ecc2-48db-a11a-47649519b3f6', -- FM 19-90 The Provost Marshal 1953
   'FM 19-90 The Provost Marshal 1953-08-14 "This manual is designed to serve as a guide for all provost marshals. It is also intended as a source of information for commanders in their use of provost marshals and military police in the fulfillment of command responsibilities, and for staffs in their relations with provost marshals in the implementing of plans and directives of commanders." Cover title'),
  ('7f573b4e-c7f0-4ade-bc82-1e77e54b1814', -- ಬಸವಣ್ಣನವರ ವಚನಸಂಪುಟ - ೧
   'ಈ ಪುಸ್ತಕವನ್ನು ಸರ್ವೆಂಟ್ಸ್ ಆಫ್ ನಾಲೆಡ್ಜ್ (ಜ್ಞಾನದ ಸೇವಕರು) ಯೋಜನೆಯ ಮೂಲಕ ಸಂಚಿ ಫೌಂಡೇಶನ್® (https://sanchifoundation.org) & ಸಂಚಯ (https://sanchaya.org) ಡಿಜಿಟಲೀಕರಣಗೊಳಿಸಿದೆ. ಈ ಪುಸ್ತಕವನ್ನು ಡಿಜಿಟಲೀಕರಣಗೊಳಿಸಲು ಸ್ಥಳಾವಕಾಶ ಮತ್ತು ಸಹಕಾರಕ್ಕೆ ಇಂಡಿಯನ್ ಅಕಾಡೆಮಿ ಆಫ್ ಸೈನ್ಸ್‌ಗೆ ಆಭಾರಿ ಆ‍ಗಿರುತ್ತೇವೆ. The Servants of Knowledge gratefully acknowledges the contribution of the Indian Academy of Sciences to our efforts by providing space and logistical support in Bangalore. Jai Gyan!'),
  ('87261386-563d-454e-bb32-72c3995acb9d', -- FM 31-10 Denial Operations and Barriers
   'FM 31-10 Denial Operations and Barriers 1968-09-16 "This manual provides guidance to commanders and staff officers in the conduct of denial operations and the employment of barriers in a theater of operations. It sets forth responsibilities, principles of employment, and procedures for planning and coordinating the conduct of denial operations and the employment of barriers at various command echelons. This manual does not include, in its discussion of barriers, guidance and doctrine on the emplacement of individual obstacles for local security."'),
  ('87bae8c9-fc82-44e4-b6da-b9824431a79f', -- FM 23-11 90MM Recoilless Rifle, M67 1965
   'FM 23-11 90MM Recoilless Rifle, M67 1965-07-06 "This manual provides information for training personnel to operate the 90mm recoilless rifle. It includes mechanical training, fire control instruments, spare parts and equipment maintenance, ammunition and fuzes, crew drill marksmanship, technique of fire, and advice to instructors concerning the weapon. The material presented herein is applicable to nuclear and nonnuclear warfare." Includes bibliographical references (page 59)'),
  ('8a8510d9-9ecd-482c-8e42-001763c42383', -- Unit Histories Of World War II, United States Army, Air Forc
   '"This list is concerned only with histories covering unit operations in World War II and published in some form. Although a certain number of these histories were prepared and published by Information and Education sections of Army commands, the great majority were unofficial. This list includes, within both types, all publications that were intended for general distribution to members of a unit. After-action and other official reports required by the regulations of the several services are not listed, nor are the publications concerned with the training phase of a unit."'),
  ('9778dd12-e17e-49cf-a11a-d6e198a5e413', -- The Fulton (NY) Times, 1914
   'The Fulton Times issues for 1914. Many issues are present, although there may be some that are missing. Published in Fulton, New York.'),
  ('979db000-d165-4e1a-8840-4158e1a69a8a', -- FM 23-71 Rifle Marksmanship
   'FM 23-71 Rifle Marksmanship 1964-07-27 "This manual provides training guidance in developing and maintaining the rifle marksmanship proficiency of the individual soldier and is applicable to both nuclear and nonnuclear warfare."'),
  ('a6245cae-c50d-4b42-934b-6b8f49b3953d', -- US Military Commission Records (Microfilm Reels)
   'Unabridged microfilm records of United States military commissions for investigating and prosecuting Axis war crimes. Reel 93 is missing.'),
  ('ac3ff20c-13c2-4800-8ba9-2daf36126d91', -- FM 7-15 Rifle Platoon and Squads: Infantry, Airborne and Mec
   'FM 7-15 Rifle Platoon and Squads: Infantry, Airborne and Mechanized 1965-03-10 "This manual provides doctrinal guidance on the organization and tactical employment of each rifle platoon and squad organic to the infantry, airborne, and mechanized rifle company."'),
  ('adebece0-6d1a-4b2d-bf54-815df68ef69a', -- A Kannada-English Dictionary
   'A Kannaḍa-English Dictionary by Reverend Ferdinand Kittel. Published in Mangalore by the Basel Mission Book & Tract Depository, 1894.'),
  ('b4905460-c758-47b3-b5ec-42131895ccab', -- Chanakya Niti - Malayalam translation
   'Complete text and translation of "Chanakya Niti" in Malayalam. This book contains nearly 340 verses on Niti (right conduct) in 17 chapters. Chanakya was an adviser and a prime minister to the first Maurya Emperor Chandragupta, and was the chief architect of his rise to power. Kautilya and Vishnugupta, the names by which the ancient Indian political treatise called the ArthaÅÄstra identifies its author, are traditionally identified with Chanakya. Though most of these verses deal with Raja Niti, i.e. how a king should deal with his duty of ruling the kingdom, this book is also useful to common man as Chanakya instructs how a man should conduct is various life situations. Visit http://malayalamebooks.org/ for more Malayalam E-books.'),
  ('b9655118-34d8-4a07-aa1f-960d6d51cd3c', -- The Automotor Journal: 1st Half 1903
   'A compilation of issues of Automotor Journal from January to June 1903. From the collection of The Crittenden Automotive Library @ CarsAndRacingStuff.com, more from The Automotor Journal available there.'),
  ('c29a28e1-be12-4dab-bcbc-ad14beabbbae', -- TM 9-1005-213-10 Operator's Manual: Machine Gun, Caliber .50
   'TM9-1005-213-10 Operator''s Manual: Machine Gun, Caliber .50, Browning, M2, Heavy Barrel, Flexible, W/E (1005-322-9715), Mount, Tripod, Machine Gun, Caliber .50, M3, W/E (1005-322-9716), Mount, Machine Gun, Antiaircraft, Caliber .50, M63, W/E (1005-673-3246) . 1973-08-29 Chapter 1. INTRODUCTION Section I. General 1-1, 1-2 3 II. Description and data 1-3,1-4 4 Chapter 2. OPERATING INSTRUCTIONS Section I. Service upon receipt of materiel 2-1 12 Appendix A. Controls and instruments 2-2,2-3 13 Operation under usual conditions 2-4 2-8 17 Operation under unusual conditions 2-9 ' || chr(8212) || ' 2-13 45 MAINTENANCE INSTRUCTIONS Operator''s tools and equipment 3-1 48 Lubrication instructions 3-2 ' || chr(8212) || ' 3-4 48 Preventive maintenance checks and services 3-5 52 Troubleshooting 3-6, 3-7 56 Maintenance of machine gun 3-8 ' || chr(8212) || ' 3-10 58 Maintenance of Tripod Mount, M3 3-11 ' || chr(8212) || ' 83 3-13 Maintenance of Anti-aircraft Mount, M63 3-13 3-16 AMMUNITION 4-1' || chr(8212) || '4-3 86 DEMOLITION OF MATERIEL TO PREVENT ENEMY USE 5-1 89 REFERENCES 90 BASIC ISSUE ITEMS LIST 91 1-1. Scope This manual contains instructions for the operation and maintenance of Caliber .50 Machine Gun, Browning, M2, Heavy Barrel, Flexible, Machine Gun Tripod Mount, M8, and Machine Gun Antiaircraft Mount, M63 allocated to the operator/crew by the MAC.'),
  ('c797e872-92f3-4c99-99cc-f4849b10d3af', -- FM 7-20 Infantry, Airborne Infantry and Mechanized Infantry 
   'FM 7-20 Infantry, Airborne Infantry and Mechanized Infantry Battalions 1962-01-16 "This manual provides guidance on doctrine, tactics, and techniques for employment of the foregoing infantry units. It includes specific doctrine pertaining to the organization, control, tactical employment and administrative support of these infantry battalions under all conditions of conflict. The basic material applies to nuclear warfare. Where appropriate, modifying guidance for nonactive nuclear and nonnuclear warfare is included."'),
  ('ca516499-95ee-446c-94f1-fe69c1452e5e', -- FM 4-25.11 First Aid
   'FM 4-25.11 First Aid 2002-12-23 "This manual meets the first aid training needs of individual service members. Because medical personnel will not always be readily available, the nonmedical service members must rely heavily on their own skills and knowledge of life-sustaining methods to survive on the integrated battlefield. This publication outlines both self-aid and aid to other service members (buddy aid). More importantly, it emphasizes prompt and effective action in sustaining life and preventing or minimizing further suffering and disability. First aid is the emergency care given to the sick, injured, or wounded before being treated by medical personnel. The term first aid can be defined as “urgent and immediate lifesaving and other measures, which can be performed for casualties by nonmedical personnel when medical personnel are not immediately available.” Nonmedical service members have received basic first aid training and should remain skilled in the correct procedures for giving first aid. This manual is directed to all service members. The procedures discussed apply to all types of casualties and the measures described are for use by both male and female service members."'),
  ('ca767490-7f0b-4373-9431-99b3eff6eb78', -- The Story of Air Evacuation, 1942-1989
   '"On Feb. 18, 1943 the first formal graduation of nurses of the 349th Air Evac Group was held at the base chapel at Bowman Field, Ky. The 30 members of this group had completed a program of instruction that was definitely in the experimental stage. The 4-week course included class work in air evac nursing, air evac tactics, survival, aeromedical physiology, mental hygiene in relation to flying, training in plane loading procedures, military indoctrination and a one-day bivouac. In his address to the first class, Brig. Gen. David N. Grant said, "Your graduation in the first class of nurses from the first organized course in air evacuation, marks the beginning of a new chapter in the history of nursing. Air Evacuation of the sick and wounded is already an accomplished feat, requiring only trained personnel for rapid and extensive expansion." At the end of his address, on the spur of the moment, realizing no one had thought of an insignia for the flight nurse, he unpinned his own miniature flight surgeon''s wings and pinned them on the honor graduate, 2nd Lt. Geraldine Dishroon, remarking that the insignia of the flight nurse would be similar to that of the flight surgeon, with the addition of a small "N" superimposed on it. Having created this insignia without authority, difficulty was encountered in having it manufactured as no insignia manufacturer would make the wings without the War Dept.''s approval."'),
  ('cba24cbc-e1d8-4b0a-86e1-fe6e8c68b325', -- Dutch War Crimes Trials
   'Records of war crimes trials conducted by the Netherlands primarily against Japanese war crimes committed in Indonesia.'),
  ('cec5ab0a-a9ea-404a-968d-7e611b66bc41', -- FM 5-36 Route Reconnaissance and Classification 1965
   'FM 5-36 Route Reconnaissance and Classification 1965-05-14 "This manual describes the influence of the operational environment in reconnaissance operations, the intelligence aspects and fundamentals of route reconnaissance, and methods of reconnoitering and classifying routes for military use. Emphasis is placed on natural and manmade characteristics of routes which influence traffic flow. The interruption of movement by enemy action, an equally important consideration in route reconnaissance, is discussed in general terms only; specific details are not within the scope of this manual although thoroughly discussed in field manuals appropriate to the mission and organization of the reconnoitering force (see app. I). Route reconnaissance as presented by this manual is divided into two categories: hasty reconnaissance and deliberate reconnaissance. Hasty reconnaissance provides limited route information necessary for planning and executing normal military movement and is a prerequisite of tactical maneuver. Deliberate route reconnaissance, on the other hand, provides essential and additional engineer data which form the basis for technical classification and thorough analysis of routes throughout an area of operation. The remaining portion of the text discusses special types of terrain reconnaissance and route marking. Traffic control reconnaissance although a form of ground reconnaissance, is not considered in the text but discussed in detail in FM 19-25." "This manual supersedes FM 5-36, 15 August 1960"--Page i'),
  ('cf0eb5e2-c63b-4908-9662-a92877e21bd1', -- German Courts in the British Zone of Occupation
   'Selected documents from German civilian courts pursuing war crimes cases in the British Zone.'),
  ('d342aede-c1de-4c6e-a68a-37808ef4b831', -- PAM 750-31 The M561/M792 Gama Goat - Operation And Preventiv
   'Department of the Army pamphlet (in comic book form) DA PAM 750-31 The M561/M792 Gama Goat - Operation And Preventive Maintenance . "To be distributed in accordance with DA Form 12-38, Operator''s requirements for Truck, Cargo, 1-1/4 Ton, 6x6, M561 and Truck, Ambulance: 1-1/4 Ton, 6x6, M792." According to this newspaper article, Will Eisner did the illustration: " Professor pens a book on government-issued comics " December 5, 2011.'),
  ('da59c53b-3fd2-4e5d-a0dd-75b85dbd8f48', -- FM 21-10 Field Hygiene and Sanitation
   'FM 21-10 Field Hygiene and Sanitation 1970-07-24 "This manual provides information and instruction in the use of established, practical measures designed to preserve health and prevent disease in the Army and Air Force. It explains the fundamentals of sanitation and their application under field conditions. It points out the responsibilities of command and of the individual soldier for knowing and observing the rules of sanitation and hygiene, especially as they apply to living conditions and to circumstances peculiar to the military service. This manual is to be used in conjunction with other manuals listed in appendix A. The material contained in this manual is applicable to both nuclear and nonnuclear warfare except as otherwise noted. The hygiene and sanitation provisions of STANAG No. 2002 and of CENTO STANAG and SEASTAG No. 2122 have been implemented in this manual except that the hygiene implications of bacteriological warfare in No. 2122 are covered in principle, not as a separate topic."'),
  ('daf5e5e9-ec03-4622-ba11-65a3daa68907', -- Pilot Training Manual for the B-17 Flying Fortress
   'From the Russell B. Witte, Jr. Collection at the Tri-State Warbird Museum.'),
  ('dffc5402-e768-4836-b96b-47dff1444de8', -- Charity Hospital Report 1860
   'Includes morbidity and mortality data recorded by Charity Hospital in New Orleans. Information on resident students and hospital administrators and surgeons. Early Medical Journalism of Louisiana, A pilot project for the preservation and sharing of Nineteenth Century Medical Publications of Louisiana [National Library of Medicine (NLM) Prime Contract No. N01-LM-6-3505; HHSN276200663505C]. Scanned in tiff format with creation of readable.pdf format. Title varies slightly. Available via the Rudolph Matas Library website: http://matas.tulane.edu/collections/charityreports'),
  ('e847718c-61a0-46ca-9ee6-6bfedbc0fb1f', -- FM 17-1 Armor Operations, Small Units 1957
   'FM 17-1 Armor Operations, Small Units 1957-08-23 "This manual provides information and guidance on doctrine, tactics, and techniques for the employment of platoon-, company-, and battalion-size armor units (here after referred to as small armor units). It should be used in conjunction with appropriate field manuals of the 17 and other series. It provides the basic doctrine, tactics, techniques, and procedures common to two or more types of small armor units. Other publications provide the specific doctrine, tactics, techniques, and procedures for specific units. In addition, this manual supplements the doctrine stated in FM 100-5 and the staff procedures contained in FM 101-5."'),
  ('e9411434-1084-4c02-a93b-4cc3794fa38f', -- 1923 American Type Founders Specimen Book & Catalogue
   'A high-quality digitization of the complete 1923 edition of the American Type Founders (ATF) Specimen Book. Considered by many to be the culmination of specimen printing, it is an important, and massive volume, documenting the culture of printing, advertising, and typography in the early 20th century. This issue is optimized for mobile devices. This work is in the public domain.'),
  ('f417896a-ac38-4697-af97-e6f06f1604cb', -- The Birds of Southern India
   'Baker HR and CM Inglis (1930) The Birds of Southern India. Government Press, Madras. As Indian government work done before 1947, it is public domain under the Indian Copyright Act 1957 Transferred from Digital Library of India to the Internet Archive by L. Shyamal'),
  ('f4f533da-6a1d-4b76-9a4a-1c77cb554abe', -- Gimbels_Letter_26_November_1958_
   'Gimbels, letter dated 26 November, 1958. Dimensions: 11" height by 8 1/2" width. TIFF hi-resolution image is located in directory where it has been uploaded.'),
  ('fc221469-4799-4c56-821c-763d623b5477', -- FM 23-9 Rifle Marksmanship: M16A1, M16A2/3, M16A4 and M4 Car
   'FM 23-9 Rifle Marksmanship: M16A1, M16A2/3, M16A4 and M4 Carbine 2003-04 Edition has changes 2006-09-13. "This manual provides guidance for planning and executing training on the 5.56-mm M16-series rifle (M16A1/A2/A3/A4) and M4 carbine. It is a guide for commanders, leaders, and instructors to develop training programs, plans, and lessons that meet the objectives or intent of the United States Army rifle marksmanship program and FM 7-0 (Training the Force). This manual is organized to lead the trainer through the material needed to conduct training during initial entry training (IET) and unit sustainment training. Preliminary subjects include discussion on the weapons'' capabilities, mechanical training, and the fundamentals and principles of rifle marksmanship. Live-fire applications are scheduled after the soldier has demonstrated preliminary skills." Cover title "April 2003." "Distribution restriction: Approved for public release; distribution is unlimited." "This publication supercedes FM 23-9, 3 July 1989"--Page i "PIN: 080759-000"--Back cover Includes bibliographical references (References-1-References-4) and index')
), hashed as (
  select k.id, k.body, btrim(left(k.body, 600)) as summary, a.title,
         encode(sha256(convert_to(a.title || E'\n' || btrim(left(k.body, 600)) || E'\n' || k.body, 'UTF8')), 'hex') as new_hash
  from kept k join public.olo_atoms a on a.id = k.id::uuid join public.olo_sources s on s.id = a.source_id
  where s.slug = 'archive_org'
    and a.content ~* '(created and uploaded|digiti[sz]ed( from (the )?(original|microfilm|microfiche|print)s?( copy| edition)?)?|scanned|uploaded|contributed|archived)\s+by'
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
-- 4. Check: neither of the two left, and no trimmed atom still carrying a
--    credit. Expect 0 and 0.
-- ---------------------------------------------------------------------------
select count(*) as credit_stubs_left
from public.olo_atoms a
where a.id in ('98211fcf-d677-46c2-b6d1-b9c578206085', '1cc4d1da-3dab-4d2d-8eda-57e8e805a157');

select count(*) as credits_left
from public.olo_atoms a
where a.id in ('f4f533da-6a1d-4b76-9a4a-1c77cb554abe', 'b4905460-c758-47b3-b5ec-42131895ccab', 'adebece0-6d1a-4b2d-bf54-815df68ef69a',
               '6fe83631-ab20-46e5-98d9-56ff05555b30', '979db000-d165-4e1a-8840-4158e1a69a8a', 'e9411434-1084-4c02-a93b-4cc3794fa38f',
               'cf0eb5e2-c63b-4908-9662-a92877e21bd1', '2aeb4bcf-4d00-4706-990e-34115811c47d', '7ab40258-d7c9-419d-aef9-c9c4118b0c16',
               'a6245cae-c50d-4b42-934b-6b8f49b3953d', 'c29a28e1-be12-4dab-bcbc-ad14beabbbae', 'ca516499-95ee-446c-94f1-fe69c1452e5e',
               '02d9b7ba-18da-4caa-aa57-3fc60b1b753f', '577987e5-b038-46d6-84b8-a8f284e80067', 'cec5ab0a-a9ea-404a-968d-7e611b66bc41',
               '45edfb4f-f672-416c-908c-99fe486fbee5', 'da59c53b-3fd2-4e5d-a0dd-75b85dbd8f48', '58e75979-a233-4279-9687-85f3ac6ff591',
               '7357faff-871d-4ac5-9167-095254164d3f', '506daf0b-09b1-4376-9221-e3adaeb00ee3', 'fc221469-4799-4c56-821c-763d623b5477',
               '07dcc8f0-f884-4010-8a88-59008de5fe76', '30a258fa-2731-450d-9ed1-2d60c2676e12', '1203b2c6-df17-4ced-a415-83c50b32a32f',
               '9778dd12-e17e-49cf-a11a-d6e198a5e413', '87261386-563d-454e-bb32-72c3995acb9d', '59c380ad-9e7e-4827-ab39-4e294902cc43',
               '7f573b4e-c7f0-4ade-bc82-1e77e54b1814', '8a8510d9-9ecd-482c-8e42-001763c42383', '223ed4e1-f516-4e49-98cf-fb211c8abbd8',
               '4f606c3c-eae1-489f-bd80-992ef6fb3c10', 'c797e872-92f3-4c99-99cc-f4849b10d3af', '7b9e2418-ecc2-48db-a11a-47649519b3f6',
               '28b0d740-39db-4e80-87bd-ef77eb1cec7f', '563dbea6-c9bb-4331-94ae-27ea42f426fd', 'cba24cbc-e1d8-4b0a-86e1-fe6e8c68b325',
               'daf5e5e9-ec03-4622-ba11-65a3daa68907', 'd342aede-c1de-4c6e-a68a-37808ef4b831', '87bae8c9-fc82-44e4-b6da-b9824431a79f',
               '368c7b5d-a645-48ea-ad38-060e0c2fb4d9', '6c8f1118-ad78-449a-aae9-fa195ccf475a', '0d7c3386-4740-42f3-afd7-055953d025aa',
               '45174daf-a857-4a11-86ff-b8d4ad73ead1', '3b8a7bdf-20e1-4f3c-a81a-c6afbc2dd706', 'f417896a-ac38-4697-af97-e6f06f1604cb',
               'e847718c-61a0-46ca-9ee6-6bfedbc0fb1f', 'dffc5402-e768-4836-b96b-47dff1444de8', 'b9655118-34d8-4a07-aa1f-960d6d51cd3c',
               '78526c6f-36b9-44e3-a57d-cb1f0f3af38b', 'ca767490-7f0b-4373-9431-99b3eff6eb78', '45aa6f30-8676-4a91-9035-bbd075c84901',
               '02d56743-9133-4276-970d-b8a0bf8e38b5', 'ac3ff20c-13c2-4800-8ba9-2daf36126d91', '017dc2c4-4ac7-4b97-ac08-b175df0ebd11',
               '65971bee-38ba-4c81-9a93-9c1181533305')
  and a.content ~* '(created and uploaded|digiti[sz]ed( from (the )?(original|microfilm|microfiche|print)s?( copy| edition)?)?|scanned|uploaded|contributed|archived)\s+by';

commit;
