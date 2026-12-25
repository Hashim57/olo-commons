-- Olo Commons: titles and contents the ingester cut in the middle of a word, cut again at a sentence end.
--
-- Run in the Supabase SQL editor (project bfldflbkebyapfagsxnr) after sql/038.
-- Safe to run again: every update is guarded by the atom's content_hash as it
-- was when this file was written, so the second run changes nothing, and an
-- atom that has changed since is left alone. Nothing here weakens
-- SECURITY.md: no table changes, RLS stays on, nothing is deleted.
--
-- Why: until 25 December 2026 the ingester cut title (300 characters) and
-- content (8,000) with a bare slice, so a long Wikinews article, Internet
-- Archive description or Data.gov record stopped wherever the count ran out,
-- often inside a word ("... by RT-PCR. Journa"). capText
-- (functions/olo-ingest/text.ts) now ends a long text after its last
-- sentence end, or at a word boundary. Written by scripts/cap_rewrite.ts from
-- the atoms of the live Commons of 2026-12-25 at the cap: 44 rewritten
-- (wikinews 18, archive_org 14, data_gov 5, openalex 4, doaj 3; 42 contents, 2 titles). The new text is always the
-- start of the stored one, so each row keeps only how many characters of
-- the title and the content stay.
--
-- content_hash is sha256 of title, summary and content joined by newlines,
-- computed again the same way; an atom whose new text another atom already
-- holds is left alone, as in sql/034 to sql/038. norm_hash (sql/009), the
-- embedding and tsv (title and summary; titles change only where cut) are
-- left as they are.

begin;
create temporary table olo_capped_rewrite (id uuid primary key, old_hash text not null, title_chars int not null, content_chars int) on commit drop;

insert into olo_capped_rewrite values
  ('029a588b-e93b-4fe9-91fe-223a9a4274bc', 'f0ded13cdc9b151c4c4ab75b39acefefdd9f76fd5ffe2400603c34e1a9f20113', 75, 7199),
  ('186c9511-bb57-460a-a478-de1a23db48d5', '16ddd134a1f958a3038e074b10064825b942fd1461f9a7d4dcb025ad65943e77', 76, 7866),
  ('275f984a-7777-4c5a-a845-e3d7e11f5981', 'cc047b66725dc9b9266de5b564b9c00080e9c3cb8f2bf6289fd3e2217dc7e421', 296, 444),
  ('276bf7bf-6fa7-4258-9dfe-ae8dd4ca1f5b', 'b762b43fbb02a2d9efca8427440676b4ac757fbc8108f9e83b40bb6abe33da56', 93, 7820),
  ('278947ea-e29b-4c07-8ee3-bb6eeda415d7', 'b3ade4ed87f5853407bcfb196f23ed662426392431b1391bf410e8f0235f04f7', 70, 7970),
  ('2904f727-9a43-4273-9eed-a6792cbc1213', 'cfb2910b0c7ba777e4fe40ec6871978e6a1449d151ccaeb08f9f4923782faf3e', 59, 7999),
  ('3619f994-8f5c-48aa-a493-3db75642b892', '4962dedc52897622c51c0894f0040fceaeae945f9d1da01043d68defe2d59051', 57, 7957),
  ('38628d67-9bf8-49af-9f72-e269204d3f6a', '42372c54d284720f02a96721dd56d04cea2cf46d0cec797f1cc552fe0311cbe8', 50, 6683),
  ('3c3beeee-a865-410e-acf8-575768f1bda9', 'df8ad3422c9d3808d42466cffc65eb1d596c23ba70631d3484310959a0aaeff0', 52, 7975),
  ('3dc7eb3f-8b17-4c8b-8c43-6f8bba3995f8', '369acb72d28cb824517a5389020f554510a140ce3ee5ed55eae2ce1913e4ddb2', 31, 7881),
  ('41930cee-ac1d-4762-9c2c-29beba0f283a', '7399710f0766febb7c4a53cf7ab5c932fe6a2b160b821cee54956c15d8c3092a', 291, 1178),
  ('45aa0c22-1cb9-4b5b-a24d-336fce49dad5', '043ace1269bcf955e67bc9d4acb009ef6eabba60c486dd9a96912d0bdd6ff705', 41, 7692),
  ('495cd1c6-8150-4c84-9e96-cd17e76994fd', 'f17be607ba60666cbb8b1c721c88e743857c113a3daea1f27260cbbe00e20dd9', 36, 7992),
  ('5048964a-502b-48dd-ab17-34f00ab137f2', 'fab240d398ba42863e9fb0cb1fac2708f3166fbe77c0701fcdc29dfded4344bf', 80, 7976),
  ('5603ea48-38af-4c98-b115-0e91e0450054', '23d677c4c49690a7e3b8138056a1efcaa8a86b68f4fea501e9e9aa23a25df482', 74, 5047),
  ('57e707b9-4cf9-42f3-9139-b301cd69ab3a', '0445314eae04936faa52995d97e36d80a7b021559ed3321e10616378fe01dddb', 89, 7951),
  ('5ee639b8-48f5-4a3b-9a01-ea5d9bcd6034', 'e24d34d3748edbfe090d11d84f8a5aa5b964937ff72774dcd2368088c75bc660', 72, 7889),
  ('5f4b5a7f-5abe-492e-b9ef-ce64af453d33', 'b509ff4a2d21099cea4afd365acb7a84c22642f7daa30bf86c7bbd9113027ff5', 97, 7970),
  ('6019f310-8653-49b8-89da-0b604f336fcc', '9039851120e38c0f5f57d50374e924227d203e4d83a5465dcd003d7c8832ee19', 139, 7853),
  ('6b8d2752-49cc-4660-b681-3b0fb7854e50', 'd4fcf2b2563d21cdbfdd40c872354c897cb18934ca0368778df1f226ec9b724b', 76, 7938),
  ('74f82c89-7db6-404b-86f7-315490a0ef29', '827646190c70980a36b2f2b03768ce30634393c7cabb4f7a798cbb936372bb9d', 12, 7968),
  ('75b09701-9f74-4dd0-9dcc-b761f190262c', '8c1f24970f59bb61944b13b4d9724bb955e94b0bdfbe999cffd5f87256f2cbb0', 64, 7929),
  ('78ffd4a6-e90b-43fa-b3c0-35e6827ad03c', '8e6bada01cac829e364db7fca6a4e1e7f66aa235c1229029356a603b04ac7b8d', 66, 7977),
  ('841c6224-dcbc-4204-ab8d-86bfabce730c', 'e4b0e6042dadb607a36aab07be4d211052392e0b68eb23c4f646f8973248bdc5', 41, 7979),
  ('96191400-afc0-441c-ae9d-88e5cf5e4863', 'b35ff466d4e84b26af6d0e0fae1c7b9419c6a19050d86a4bb8145293b2a15253', 70, 7957),
  ('98296a2e-6f50-475c-97a6-461d87040062', '180d4bb7084f838e0bc131c792e9bc8f26db171ba0f87492b4eb2b03efb4d3c9', 65, 7820),
  ('9a481229-4465-4ab8-af58-8ab2c1341e1d', 'bae2978ce3b196fee23d89db87266498b77cf77ddf2c4d62f8f1adaa8163139b', 48, 7954),
  ('b71a262c-24d0-4218-a068-9d44da58ec86', 'b072cd3f87971f856543452ceebadddf847c6dfaac25f75b95c2520e0ce75e89', 64, 7985),
  ('b87aaf08-538f-46f9-b376-948a0bdb4c94', '7df305a4c8c17bb3390bc7662df5d34b93f10b7ac97209cc18c0b87c75d5717f', 155, 7993),
  ('c4ee1f91-88a8-4b1e-a0d7-63bd53f7718e', '2a8531b0edc01a02a434fa65faa45c1eaad613950786779d095e35cf824ceeca', 17, 7926),
  ('c7deac90-baef-43a0-802b-21fa36e7bbb6', '21f224fc0533739d14e8bd9ac229dbf286888e2c11e21abe67c7b227d8711971', 107, 7964),
  ('c8ed0efa-6cba-4449-bc5c-da4f7b41fba7', 'ad9a5019b79e7092ad39b7d3673ff17405b596ea2901c604512f4c8fa0ee3754', 15, 7975),
  ('cc2e8c52-171f-46b6-b982-725604997318', '342f69acd0cfc0bc5b61f79993d11d0bb5a94d7b7b5afc7819da1af79e06c729', 22, 7708),
  ('cf53afd4-49f2-43b1-a4f7-14e83132fd1d', '01048a84a21ca6a1ccd1a8ff7a80be13c1d05f6f426d598e278a4798079372b8', 79, 7985),
  ('e0fb2d23-8aa0-47de-a547-4efe9f66f66c', 'c67e19d8558ea3957329ca18effd5c69201fafc5b09b38fc478c4b7bbd0a4d93', 197, 7701),
  ('e14c56fe-f34c-4616-9e5e-fd3248f99a04', '5db0c4961670f1c8b11a29680dbdaa9069ac3f0ab2db70f1d63c542f5d5bafb4', 30, 7923),
  ('e8130105-0cb0-42e1-b827-1d0f73a5b6b2', 'd4a71e676e536319cf899100c6572c6c0527ed13741cf67e2bcb7536dbf16cf5', 81, 7844),
  ('ef06974f-a117-4020-84f8-267dc6920e7b', '33b52ee7cde955a5ebfaa7d946ce267592ee55d9fde740766b8bf1ec45638a56', 122, 7909),
  ('f341ac1f-54ba-4a7b-bb18-5728e0fcc755', '98b6fb1fe1f94ea434cfac55ced7024ecccc2cf1c1897957405d05a66dbd293e', 21, 7988),
  ('f5f2e8a9-c165-4f2c-a7e5-ce1069222da6', '7bb4a4cc960ffcbe7f62da68a7ac7141e266f3f910ea591f387001bb6360ba87', 56, 7879),
  ('f8a540b7-faaf-484a-83a4-a6e0f446cd14', 'a510c0de59aca2f9a2c0e1cf88c4eb4c1c68002a76686e04986f94bc03e5657a', 22, 5328),
  ('fdc393b6-81b6-481c-a8e7-f7e3c747d39e', 'a519d455975bd5aaac1d5dc430583b6b2d2c2e6db1184b68bc0a5855ca5adb8c', 44, 7958),
  ('fe4fc47d-5da1-4ff8-a955-60eb32d0903b', 'c8c7f230766fb84f5498a916dfeddd0413382a8d7266d64895c3e2088eaba3b1', 33, 7943),
  ('fefb9bcb-d542-44ef-82e1-8967e8c44512', '54772a3cda6630d660611d68cd42c98e63fed8a3a15ea2d56b0d6301cf969f8b', 94, 7275);

-- Look before changing: how many stored atoms still carry the hash this file was written against. Expect 44 the first time and 0 after.
select count(*) as to_rewrite from public.olo_atoms a join olo_capped_rewrite r on r.id = a.id and r.old_hash = a.content_hash;

with n as (
  select a.id, left(a.title, r.title_chars) as title, a.summary,
         case when a.content is null then null else left(a.content, r.content_chars) end as content
  from public.olo_atoms a join olo_capped_rewrite r on r.id = a.id and r.old_hash = a.content_hash
), h as (
  select n.*, encode(sha256(convert_to(n.title || E'\n' || coalesce(n.summary, '') || E'\n' || coalesce(n.content, ''), 'UTF8')), 'hex') as hash from n
)
update public.olo_atoms a
set title = h.title, content = h.content, content_hash = h.hash
from h
where a.id = h.id
  and not exists (select 1 from public.olo_atoms o where o.id <> a.id and o.content_hash = h.hash);

-- Check: none of them still carries the old hash. Expect 0.
select count(*) as still_old from public.olo_atoms a join olo_capped_rewrite r on r.id = a.id and r.old_hash = a.content_hash;
commit;
