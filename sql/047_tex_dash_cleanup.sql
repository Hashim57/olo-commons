-- Olo Commons: the dashes TeX writes as hyphen pairs in stored paper abstracts.
--
-- Run in the Supabase SQL editor (project bfldflbkebyapfagsxnr) after sql/046.
-- Safe to run again: a text without a double hyphen no longer matches, so the
-- second run changes nothing. Nothing here weakens SECURITY.md: no table,
-- policy or grant changes, RLS stays on; the helper function lives in pg_temp
-- and is gone when the session ends.
--
-- Why (30 December 2026, whole live Commons, 32,053 atoms): TeX has no dash
-- keys, so an author writes "--" for the en dash and "---" for the em dash, and
-- the arXiv, OpenAlex and DOAJ abstracts keep them as written: "a
-- Karush--Kuhn--Tucker (KKT) point", "the primal--dual gap", "the Myers--Briggs
-- Type Indicator", "the Life Span Study (1950--2003)", "both existing
-- baselines---symmetric LFHT and closeness testing---require more samples".
-- 448 of the 6,359 atoms of the three sources carry one (1,225 places, 711
-- fields, every one read). The ingester now reads them as it reads these
-- sources (withoutTexDashes in delatex, functions/olo-ingest/text.ts); this
-- file does the same to what is stored, with the same rules: "---" is the em
-- dash of prose, a spaced hyphen in plain text; "--" between two numbers is a
-- range and reads "to"; "--" between two words is the en dash of a pair of
-- names or sides, a hyphen, unless a function word stands on either side of it
-- or a space on one, where the writer meant the em dash ("the model--and no
-- knowledge of secret keys or model weights--to produce text", "symmetries --in
-- terms of its automorphism group-- make"). Only these three sources: in a
-- Gutenberg subject line ("Birds -- Juvenile literature") or an Internet Archive
-- table of contents ("v. 1. A-Hezekiah -- v. 2. Hi-Rossini") the same pair is a
-- separator and is read by other rules.
--
-- content_hash is computed again as the ingester does (sha256 of title, summary
-- and content joined by newlines); an atom whose new text another atom already
-- holds is left alone, as in sql/034 to sql/046. norm_hash (sql/009), quality
-- and the embedding are left as they are: the words do not change.

begin;

create or replace function pg_temp.olo_undashed(t text) returns text language plpgsql immutable as $f$
declare
  words constant text[] := array['a', 'an', 'the', 'and', 'or', 'but', 'nor', 'so', 'yet', 'to', 'of', 'in', 'on', 'at', 'by', 'for',
    'from', 'with', 'into', 'onto', 'as', 'is', 'are', 'was', 'were', 'be', 'been', 'it', 'its', 'we', 'our', 'they', 'their', 'this',
    'that', 'these', 'those', 'which', 'who', 'whose', 'where', 'when', 'while', 'if', 'then', 'than', 'not', 'no', 'even', 'such',
    'all', 'each', 'both', 'only', 'also', 'via', 'per', 'one', 'two', 'over', 'under', 'about', 'after', 'before', 'without',
    'within', 'here', 'there', 'thus', 'hence', 'often', 'rather', 'especially', 'including', 'namely', 'among', 'between', 'like',
    'unlike', 'up', 'out', 'can', 'may', 'will', 'do', 'does', 'did', 'has', 'have', 'had', 'should', 'would', 'could', 'what', 'how',
    'whether', 'because', 'since', 'until', 'though', 'although', 'despite', 'instead', 'indeed', 'finally', 'specifically', 'e.g', 'i.e'];
  m text[];
  lw text;
  rw text;
  done text := '';
  rest text;
begin
  if t is null or position('--' in t) = 0 then return t; end if;
  -- the em dash, then a range of numbers ("1950--2003", "5.5M--1.01B", "94--98%")
  rest := regexp_replace(t, '\s*---+\s*', ' - ', 'g');
  rest := regexp_replace(rest, '(\d[A-Za-z%]{0,2})--(?=\d)', '\1 to ', 'g');
  -- a pair: the left token, the pair, and the right token (which stays in rest, since it may open the next pair)
  loop
    m := regexp_match(rest, '^(.*?)([^\s-]+)--([^\s-]+)(.*)$');
    exit when m is null;
    lw := lower(rtrim((regexp_match(m[2], '([[:alpha:]][[:alpha:].]*)$'))[1], '.'));
    rw := lower(rtrim((regexp_match(m[3], '^([[:alpha:]][[:alpha:].]*)'))[1], '.'));
    done := done || m[1] || m[2] || case when lw = any (words) or rw = any (words) then ' - ' else '-' end;
    rest := m[3] || m[4];
  end loop;
  -- what is left has a space on at least one side: the em dash of prose again
  return btrim(regexp_replace(regexp_replace(done || rest, '\s*--+\s*', ' - ', 'g'), ' {2,}', ' ', 'g'));
end
$f$;

-- ---------------------------------------------------------------------------
-- 1. Look before changing. Expect arxiv 436, openalex 9 and doaj 3 the first
--    time (more if such atoms were stored before the ingester was deployed),
--    and no rows after.
-- ---------------------------------------------------------------------------
select s.slug, count(*) as dashed
from public.olo_atoms a join public.olo_sources s on s.id = a.source_id
where s.slug in ('arxiv', 'openalex', 'doaj')
  and (pg_temp.olo_undashed(a.title) <> a.title or pg_temp.olo_undashed(a.summary) <> a.summary or pg_temp.olo_undashed(a.content) <> a.content)
group by s.slug
order by s.slug;

-- ---------------------------------------------------------------------------
-- 2. Read the dashes.
-- ---------------------------------------------------------------------------
with fixed as (
  select a.id, pg_temp.olo_undashed(a.title) as title, pg_temp.olo_undashed(a.summary) as summary, pg_temp.olo_undashed(a.content) as content
  from public.olo_atoms a join public.olo_sources s on s.id = a.source_id
  where s.slug in ('arxiv', 'openalex', 'doaj')
    and (pg_temp.olo_undashed(a.title) <> a.title or pg_temp.olo_undashed(a.summary) <> a.summary or pg_temp.olo_undashed(a.content) <> a.content)
), hashed as (
  select f.*, encode(sha256(convert_to(f.title || E'\n' || coalesce(f.summary, '') || E'\n' || coalesce(f.content, ''), 'UTF8')), 'hex') as new_hash
  from fixed f
)
update public.olo_atoms a
set title = h.title,
    summary = h.summary,
    content = h.content,
    content_hash = h.new_hash
from hashed h
where a.id = h.id
  and not exists (select 1 from public.olo_atoms o where o.id <> a.id and o.content_hash = h.new_hash);

-- ---------------------------------------------------------------------------
-- 3. Check: no TeX dash left. Expect 0.
-- ---------------------------------------------------------------------------
select count(*) as dashed_left
from public.olo_atoms a join public.olo_sources s on s.id = a.source_id
where s.slug in ('arxiv', 'openalex', 'doaj')
  and (pg_temp.olo_undashed(a.title) <> a.title or pg_temp.olo_undashed(a.summary) <> a.summary or pg_temp.olo_undashed(a.content) <> a.content);

commit;
