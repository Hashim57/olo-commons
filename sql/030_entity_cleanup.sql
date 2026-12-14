-- Olo Commons: decode the HTML entities still written in stored atoms.
--
-- Run in the Supabase SQL editor (project bfldflbkebyapfagsxnr) after sql/029.
-- Safe to run again: "create or replace" and an update that finds nothing the
-- second time. Nothing here weakens SECURITY.md: no table changes, RLS stays
-- on, the new function is server-only with explicit grants and revokes, and
-- nothing is deleted.
--
-- Why: the ingester's clean() decodes numeric entities and, until 14 December
-- 2026, thirteen named ones. Two sets of atoms were stored with entities still
-- in their text. 23 PubMed atoms from 20 and 21 October 2026 carry hexadecimal
-- entities ("aged &#x2265;&#x2009;18&#x2009;years", "HIF-1&#x3b1;",
-- "Guillain-Barr&#xe9;", and one Chinese abstract written entirely as
-- "&#x5c3a;&#x5ea6;...") from before clean() read them. 7 DOAJ atoms from
-- 27 November to 1 December carry the publisher's named entities the table
-- did not know ("&minus;2.41&plusmn;3.08", "0.5 &micro;g/(mL&middot;h)",
-- "2.3&deg;C", "2&times;2", "factor &alpha;", "&Omega; = 8.6", "An&eacute;l").
-- Readers see them on the page and in every answer that cites the atom, the
-- search index holds "x2009" as a word, and Zeus learns them as text. The
-- ingester now decodes all of these (ENTITIES in functions/olo-ingest/text.ts,
-- 240 names: Latin-1 letters, Greek letters, maths, typography, spaces); this
-- file applies the same decoding to what is already stored, for those two
-- sources only. Checked on the whole live Commons of 14 December 2026 (24,068
-- atoms): exactly 30 atoms change, 23 pubmed and 7 doaj, and no atom of any
-- other source holds an entity the table knows.

-- ---------------------------------------------------------------------------
-- 1. The same decoding as clean(): "&#NNN;" and "&#xHHH;" become the
--    character (codes above 31 only, as in the ingester), "&name;" becomes
--    its character by exact name first, then by the lower-case name, and a
--    name the table does not know stays as it came. Invisible joiners
--    (&zwnj; &zwj; &shy;) become nothing; the space entities become a space.
-- ---------------------------------------------------------------------------
create or replace function public.olo_entity_value(p_name text)
returns text language sql immutable as $$
  with t(name, value) as (values
    ('amp', '&'),
    ('lt', '<'),
    ('gt', '>'),
    ('quot', '"'),
    ('apos', ''''),
    ('nbsp', ' '),
    ('ndash', '-'),
    ('mdash', '-'),
    ('hellip', '...'),
    ('rsquo', ''''),
    ('lsquo', ''''),
    ('rdquo', '"'),
    ('ldquo', '"'),
    ('sbquo', ''''),
    ('bdquo', '"'),
    ('laquo', '«'),
    ('raquo', '»'),
    ('lsaquo', '‹'),
    ('rsaquo', '›'),
    ('prime', '′'),
    ('Prime', '″'),
    ('bull', '•'),
    ('middot', '·'),
    ('ensp', ' '),
    ('emsp', ' '),
    ('thinsp', ' '),
    ('zwnj', ''),
    ('zwj', ''),
    ('shy', ''),
    ('copy', '©'),
    ('reg', '®'),
    ('trade', '™'),
    ('sect', '§'),
    ('para', '¶'),
    ('dagger', '†'),
    ('Dagger', '‡'),
    ('permil', '‰'),
    ('euro', '€'),
    ('pound', '£'),
    ('yen', '¥'),
    ('cent', '¢'),
    ('curren', '¤'),
    ('iexcl', '¡'),
    ('iquest', '¿'),
    ('ordf', 'ª'),
    ('ordm', 'º'),
    ('brvbar', '¦'),
    ('uml', '¨'),
    ('macr', '¯'),
    ('acute', '´'),
    ('cedil', '¸'),
    ('tilde', '˜'),
    ('circ', 'ˆ'),
    ('deg', '°'),
    ('plusmn', '±'),
    ('minus', '−'),
    ('times', '×'),
    ('divide', '÷'),
    ('micro', 'µ'),
    ('sup1', '¹'),
    ('sup2', '²'),
    ('sup3', '³'),
    ('frac14', '¼'),
    ('frac12', '½'),
    ('frac34', '¾'),
    ('not', '¬'),
    ('le', '≤'),
    ('ge', '≥'),
    ('ne', '≠'),
    ('equiv', '≡'),
    ('asymp', '≈'),
    ('sim', '∼'),
    ('prop', '∝'),
    ('infin', '∞'),
    ('part', '∂'),
    ('nabla', '∇'),
    ('sum', '∑'),
    ('prod', '∏'),
    ('radic', '√'),
    ('int', '∫'),
    ('isin', '∈'),
    ('notin', '∉'),
    ('sub', '⊂'),
    ('sup', '⊃'),
    ('sube', '⊆'),
    ('supe', '⊇'),
    ('cap', '∩'),
    ('cup', '∪'),
    ('and', '∧'),
    ('or', '∨'),
    ('forall', '∀'),
    ('exist', '∃'),
    ('empty', '∅'),
    ('ang', '∠'),
    ('perp', '⊥'),
    ('sdot', '⋅'),
    ('lowast', '∗'),
    ('oplus', '⊕'),
    ('otimes', '⊗'),
    ('larr', '←'),
    ('rarr', '→'),
    ('uarr', '↑'),
    ('darr', '↓'),
    ('harr', '↔'),
    ('lArr', '⇐'),
    ('rArr', '⇒'),
    ('hArr', '⇔'),
    ('loz', '◊'),
    ('lceil', '⌈'),
    ('rceil', '⌉'),
    ('lfloor', '⌊'),
    ('rfloor', '⌋'),
    ('lang', '〈'),
    ('rang', '〉'),
    ('weierp', '℘'),
    ('image', 'ℑ'),
    ('real', 'ℜ'),
    ('alefsym', 'ℵ'),
    ('fnof', 'ƒ'),
    ('oline', '‾'),
    ('frasl', '⁄'),
    ('Alpha', 'Α'),
    ('Beta', 'Β'),
    ('Gamma', 'Γ'),
    ('Delta', 'Δ'),
    ('Epsilon', 'Ε'),
    ('Zeta', 'Ζ'),
    ('Eta', 'Η'),
    ('Theta', 'Θ'),
    ('Iota', 'Ι'),
    ('Kappa', 'Κ'),
    ('Lambda', 'Λ'),
    ('Mu', 'Μ'),
    ('Nu', 'Ν'),
    ('Xi', 'Ξ'),
    ('Omicron', 'Ο'),
    ('Pi', 'Π'),
    ('Rho', 'Ρ'),
    ('Sigma', 'Σ'),
    ('Tau', 'Τ'),
    ('Upsilon', 'Υ'),
    ('Phi', 'Φ'),
    ('Chi', 'Χ'),
    ('Psi', 'Ψ'),
    ('Omega', 'Ω'),
    ('alpha', 'α'),
    ('beta', 'β'),
    ('gamma', 'γ'),
    ('delta', 'δ'),
    ('epsilon', 'ε'),
    ('zeta', 'ζ'),
    ('eta', 'η'),
    ('theta', 'θ'),
    ('iota', 'ι'),
    ('kappa', 'κ'),
    ('lambda', 'λ'),
    ('mu', 'μ'),
    ('nu', 'ν'),
    ('xi', 'ξ'),
    ('omicron', 'ο'),
    ('pi', 'π'),
    ('rho', 'ρ'),
    ('sigmaf', 'ς'),
    ('sigma', 'σ'),
    ('tau', 'τ'),
    ('upsilon', 'υ'),
    ('phi', 'φ'),
    ('chi', 'χ'),
    ('psi', 'ψ'),
    ('omega', 'ω'),
    ('thetasym', 'ϑ'),
    ('upsih', 'ϒ'),
    ('piv', 'ϖ'),
    ('Agrave', 'À'),
    ('Aacute', 'Á'),
    ('Acirc', 'Â'),
    ('Atilde', 'Ã'),
    ('Auml', 'Ä'),
    ('Aring', 'Å'),
    ('AElig', 'Æ'),
    ('Ccedil', 'Ç'),
    ('Egrave', 'È'),
    ('Eacute', 'É'),
    ('Ecirc', 'Ê'),
    ('Euml', 'Ë'),
    ('Igrave', 'Ì'),
    ('Iacute', 'Í'),
    ('Icirc', 'Î'),
    ('Iuml', 'Ï'),
    ('ETH', 'Ð'),
    ('Ntilde', 'Ñ'),
    ('Ograve', 'Ò'),
    ('Oacute', 'Ó'),
    ('Ocirc', 'Ô'),
    ('Otilde', 'Õ'),
    ('Ouml', 'Ö'),
    ('Oslash', 'Ø'),
    ('Ugrave', 'Ù'),
    ('Uacute', 'Ú'),
    ('Ucirc', 'Û'),
    ('Uuml', 'Ü'),
    ('Yacute', 'Ý'),
    ('THORN', 'Þ'),
    ('szlig', 'ß'),
    ('agrave', 'à'),
    ('aacute', 'á'),
    ('acirc', 'â'),
    ('atilde', 'ã'),
    ('auml', 'ä'),
    ('aring', 'å'),
    ('aelig', 'æ'),
    ('ccedil', 'ç'),
    ('egrave', 'è'),
    ('eacute', 'é'),
    ('ecirc', 'ê'),
    ('euml', 'ë'),
    ('igrave', 'ì'),
    ('iacute', 'í'),
    ('icirc', 'î'),
    ('iuml', 'ï'),
    ('eth', 'ð'),
    ('ntilde', 'ñ'),
    ('ograve', 'ò'),
    ('oacute', 'ó'),
    ('ocirc', 'ô'),
    ('otilde', 'õ'),
    ('ouml', 'ö'),
    ('oslash', 'ø'),
    ('ugrave', 'ù'),
    ('uacute', 'ú'),
    ('ucirc', 'û'),
    ('uuml', 'ü'),
    ('yacute', 'ý'),
    ('thorn', 'þ'),
    ('yuml', 'ÿ'),
    ('Yuml', 'Ÿ'),
    ('OElig', 'Œ'),
    ('oelig', 'œ'),
    ('Scaron', 'Š'),
    ('scaron', 'š')
  )
  select coalesce(
    (select value from t where name = p_name),
    (select value from t where name = lower(p_name)),
    '&' || p_name || ';')
$$;

revoke execute on function public.olo_entity_value(text) from public, anon, authenticated;
grant execute on function public.olo_entity_value(text) to service_role;

create or replace function public.olo_decode_entities(p_text text)
returns text language plpgsql immutable as $$
declare
  s text := coalesce(p_text, '');
  m text[];
  code int;
begin
  if s !~ '&(#x[0-9a-fA-F]+|#[0-9]+|[a-zA-Z]+[0-9]*);' then
    return p_text;
  end if;
  for m in select regexp_matches(s, '&#x([0-9a-fA-F]{1,6});', 'g') loop
    code := ('x' || lpad(m[1], 8, '0'))::bit(32)::int;
    s := replace(s, '&#x' || m[1] || ';', case when code > 31 and code < 1114111 then chr(code) else ' ' end);
  end loop;
  for m in select regexp_matches(s, '&#([0-9]{1,7});', 'g') loop
    code := m[1]::int;
    s := replace(s, '&#' || m[1] || ';', case when code > 31 and code < 1114111 then chr(code) else ' ' end);
  end loop;
  for m in select regexp_matches(s, '&([a-zA-Z]+[0-9]*);', 'g') loop
    s := replace(s, '&' || m[1] || ';', public.olo_entity_value(m[1]));
  end loop;
  return btrim(regexp_replace(s, '\s+', ' ', 'g'));
end
$$;

revoke execute on function public.olo_decode_entities(text) from public, anon, authenticated;
grant execute on function public.olo_decode_entities(text) to service_role;

-- ---------------------------------------------------------------------------
-- 2. Look before changing: how many atoms decode to something different, per
--    source. Expect 23 pubmed and 7 doaj on the Commons of 14 December 2026
--    and no other source; the second run finds none.
-- ---------------------------------------------------------------------------
select s.slug, count(*) as atoms_with_entities
from public.olo_atoms a join public.olo_sources s on s.id = a.source_id
where (a.title ~ '&(#x[0-9a-fA-F]+|#[0-9]+|[a-zA-Z]+[0-9]*);' and public.olo_decode_entities(a.title) <> a.title)
   or (a.summary ~ '&(#x[0-9a-fA-F]+|#[0-9]+|[a-zA-Z]+[0-9]*);' and public.olo_decode_entities(a.summary) <> a.summary)
   or (a.content ~ '&(#x[0-9a-fA-F]+|#[0-9]+|[a-zA-Z]+[0-9]*);' and public.olo_decode_entities(a.content) <> a.content)
group by s.slug
order by s.slug;

-- ---------------------------------------------------------------------------
-- 3. Decode them, for the two sources the rule was written for. content_hash
--    is sha256 of title, summary and content joined by newlines (the
--    ingester's store(), summary and content as '' when null), so it is
--    computed again the same way and the duplicate check keeps matching; an
--    atom whose decoded text another atom already holds is left alone.
--    norm_hash (sql/009) is left as it is, as in sql/021.
-- ---------------------------------------------------------------------------
with fixed as (
  select a.id,
         public.olo_decode_entities(a.title) as title,
         case when a.summary is null then null else public.olo_decode_entities(a.summary) end as summary,
         case when a.content is null then null else public.olo_decode_entities(a.content) end as content
  from public.olo_atoms a join public.olo_sources s on s.id = a.source_id
  where s.slug in ('pubmed', 'doaj')
    and (a.title ~ '&(#x[0-9a-fA-F]+|#[0-9]+|[a-zA-Z]+[0-9]*);'
      or a.summary ~ '&(#x[0-9a-fA-F]+|#[0-9]+|[a-zA-Z]+[0-9]*);'
      or a.content ~ '&(#x[0-9a-fA-F]+|#[0-9]+|[a-zA-Z]+[0-9]*);')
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
-- 4. Check: no pubmed or doaj atom holds a known entity any more.
-- ---------------------------------------------------------------------------
select count(*) as still_encoded
from public.olo_atoms a join public.olo_sources s on s.id = a.source_id
where s.slug in ('pubmed', 'doaj')
  and (public.olo_decode_entities(a.title) <> a.title
    or public.olo_decode_entities(coalesce(a.summary, '')) <> coalesce(a.summary, '')
    or public.olo_decode_entities(coalesce(a.content, '')) <> coalesce(a.content, ''));
