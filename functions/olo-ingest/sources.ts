// Pure mappers from each source's API shape to Commons candidates, plus the
// search URLs the gap filler uses. No I/O here, so `deno test tests/` covers
// them without the network. index.ts does the fetching.

import { clean, delatex, joinParts, isAccessNotice, withoutAbstractLabel, withoutBrokenWikiLinks, withoutContentsList, withoutEscapedNewlines, withoutUploadCredit, withoutFileNames, withoutFootnoteMarks, withoutMaintenanceTags, withoutSpacedPunctuation, withSentenceSpaces } from './text.ts';
import { openLicence } from './licence.ts';

export type Candidate = {
  external_id?: string; url: string; title: string; summary?: string; content?: string; authors?: string[]; published_at?: string; licence?: string; lang?: string;
  /** Which revision of the source this text came from (Wikipedia revision id, Wikidata lastrevid, DOI version), for re-checks. */
  source_revision?: string;
  /** Identifiers the retraction check matches on. */
  doi?: string; pmid?: string;
};

/** A DOI in its bare form (10.xxxx/...), lower case, from a URL or a plain string; undefined when it is not one. */
export function bareDoi(s: unknown): string | undefined {
  const m = String(s ?? '').trim().match(/10\.\d{4,9}\/[^\s"<>]+/i);
  return m ? m[0].replace(/[.,;)]+$/, '').toLowerCase() : undefined;
}

/**
 * A Wikipedia REST page summary (random or by title) -> candidate, or null when it is not a real article.
 * The extract loses the maintenance tags editors leave inside a sentence ("[cita requerida]"; text.ts) first.
 */
export function wikiCandidate(p: any, lang: string): Candidate | null {
  if (!p || p.type !== 'standard' || !p.extract || p.extract.length < 200) return null;
  const extract = withoutSpacedPunctuation(withoutMaintenanceTags(p.extract));
  return { external_id: String(p.pageid), url: p.content_urls?.desktop?.page || `https://${lang}.wikipedia.org/wiki/${encodeURIComponent(p.title)}`, title: p.title, summary: clean(p.description ? p.description + '. ' + extract : extract).slice(0, 600), content: clean(extract), published_at: p.timestamp ? p.timestamp.slice(0, 10) : undefined, licence: 'CC BY-SA 4.0', lang,
    source_revision: p.revision ? String(p.revision) : undefined };
}

/** Titles from a Wikipedia list=search response. */
export function wikiSearchTitles(r: any): string[] {
  return ((r?.query?.search || []) as any[]).map(x => String(x.title || '')).filter(Boolean);
}

/**
 * Wikidata wbgetentities response -> candidates for the given ids (entities with a label, a description and some notability).
 * Since 2024 many items keep their name only as the language-independent "mul" label (Q42 has no "en" label any more),
 * so "mul" is the fallback when there is no English label.
 */
export function wikidataCandidates(e: any, ids: string[], n: number, facts: Record<string, string[]> = {}): Candidate[] {
  const out: Candidate[] = [];
  for (const id of ids) {
    const ent = e?.entities?.[id]; const label = ent?.labels?.en?.value || ent?.labels?.mul?.value;
    // a description that ends in a full stop ("a subsidiary of Alphabet Inc.") would otherwise be written with two
    const desc = String(ent?.descriptions?.en?.value || '').replace(/\.$/, '');
    if (!label || !desc || wikidataHousekeeping(label, desc)) continue;
    const links = Object.keys(ent.sitelinks || {}).length;
    if (links < 3) continue;
    const f = wikidataFactsSentence(facts[id] || []);
    out.push({ external_id: id, url: `https://www.wikidata.org/wiki/${id}`, title: label, summary: `${label}: ${desc}.${f ? ' ' + f : ''}`, content: `${label}. ${desc}.${f ? ' ' + f : ''} Described in ${links} Wikimedia projects.`, licence: 'CC0 1.0', source_revision: ent.lastrevid ? String(ent.lastrevid) : undefined });
    if (out.length >= n) break;
  }
  return out;
}

// ---------------------------------------------------------------------------
// Wikidata facts. Until 23 November 2026 a Wikidata atom was its label and its
// one-line description ("Yuri Zheleznov: Russian footballer."), which is what
// the search index and the embedding saw, and the claims an answer could be
// checked against (born when, where, citizen of what) stayed on Wikidata. The
// item's statements are CC0 like the rest, so the connector now reads a fixed
// set of them (WIKIDATA_FACT_PROPERTIES, the properties a claim about a
// person, a place, a work, an organisation, an event or a taxon is most often
// about) and writes them into the summary and the content as one sentence of
// "property value" clauses joined by semicolons: "Instance of human; country
// of citizenship Russia; date of birth 15 November 2002; occupation
// association football player." Semicolons, not "Label: value" fields, so the
// catalogue rule in text.ts never reads the atom as a record. Two more calls
// per batch (the claims of the kept items, then the labels of the items their
// values point at), both bounded by WIKIDATA_BATCH. Deprecated statements are
// skipped, preferred ones win over normal ones (the current population, not
// every census), at most WIKIDATA_FACT_VALUES values per property and
// WIKIDATA_FACT_MAX properties per item. A re-check compares revision ids
// first (recheck.ts), so items whose revision has not moved are not rewritten
// in the new shape; an item that did change gets its facts when the new text
// is stored.
// ---------------------------------------------------------------------------

/** Properties read into the facts sentence, in the order they are written, with the English property label. */
export const WIKIDATA_FACT_PROPERTIES: [string, string][] = [
  ['P31', 'instance of'], ['P279', 'subclass of'], ['P225', 'taxon name'], ['P105', 'taxon rank'], ['P171', 'parent taxon'],
  ['P17', 'country'], ['P30', 'continent'], ['P131', 'located in'], ['P36', 'capital'], ['P1376', 'capital of'], ['P206', 'on body of water'],
  ['P1082', 'population'], ['P2046', 'area'], ['P2044', 'elevation above sea level'], ['P625', 'coordinates'],
  ['P27', 'country of citizenship'], ['P569', 'date of birth'], ['P19', 'place of birth'], ['P570', 'date of death'], ['P20', 'place of death'],
  ['P106', 'occupation'], ['P39', 'position held'], ['P69', 'educated at'], ['P108', 'employer'], ['P54', 'member of sports team'], ['P166', 'award received'], ['P800', 'notable work'],
  ['P571', 'inception'], ['P576', 'dissolved'], ['P112', 'founded by'], ['P159', 'headquarters'], ['P463', 'member of'], ['P749', 'parent organization'],
  ['P50', 'author'], ['P57', 'director'], ['P86', 'composer'], ['P170', 'creator'], ['P577', 'publication date'], ['P495', 'country of origin'], ['P136', 'genre'], ['P407', 'language of work'], ['P123', 'publisher'],
  ['P580', 'start time'], ['P582', 'end time'], ['P585', 'point in time'], ['P276', 'location'], ['P710', 'participant'], ['P1120', 'number of deaths'],
];
/** At most this many values are written for one property ("member of sports team" can have thirty). */
export const WIKIDATA_FACT_VALUES = 3;
/** At most this many properties are written for one item. */
export const WIKIDATA_FACT_MAX = 12;

/** wbgetentities for the claims of up to WIKIDATA_BATCH items. */
export function wikidataClaimsUrl(ids: string[]): string {
  const q = ids.filter(id => /^Q\d+$/.test(id)).slice(0, WIKIDATA_BATCH);
  return `https://www.wikidata.org/w/api.php?action=wbgetentities&ids=${q.join('|')}&props=claims&format=json`;
}

/** wbgetentities for the labels of up to WIKIDATA_BATCH items (the values the facts point at). */
export function wikidataLabelsUrl(ids: string[]): string {
  const q = ids.filter(id => /^Q\d+$/.test(id)).slice(0, WIKIDATA_BATCH);
  return `https://www.wikidata.org/w/api.php?action=wbgetentities&ids=${q.join('|')}&props=labels&languages=en|mul&format=json`;
}

/** The labels in a wbgetentities response, by id: English first, else the language-independent "mul" label. */
export function wikidataLabels(e: any): Record<string, string> {
  const out: Record<string, string> = {};
  for (const [id, ent] of Object.entries((e?.entities || {}) as Record<string, any>)) {
    const v = ent?.labels?.en?.value || ent?.labels?.mul?.value;
    if (typeof v === 'string' && v.trim()) out[id] = v.trim();
  }
  return out;
}

/** The statements of one property worth reading: preferred ones when there are any, else the normal ones; never deprecated. */
function liveStatements(claims: any, prop: string): any[] {
  const all = (Array.isArray(claims?.[prop]) ? claims[prop] : []).filter((s: any) => s?.mainsnak?.snaktype === 'value' && s.rank !== 'deprecated');
  const preferred = all.filter((s: any) => s.rank === 'preferred');
  return preferred.length ? preferred : all;
}

/** The item ids a fact sentence for these items would need labels for (values and units of the chosen statements), in order, without repeats. */
export function wikidataValueIds(e: any, ids: string[]): string[] {
  const out: string[] = [], seen = new Set<string>();
  for (const id of ids) {
    const claims = e?.entities?.[id]?.claims;
    if (!claims) continue;
    for (const [prop] of WIKIDATA_FACT_PROPERTIES) {
      for (const s of liveStatements(claims, prop).slice(0, WIKIDATA_FACT_VALUES)) {
        const dv = s.mainsnak.datavalue;
        const want: string[] = [];
        if (dv?.type === 'wikibase-entityid' && typeof dv.value?.id === 'string') want.push(dv.value.id);
        if (dv?.type === 'quantity' && typeof dv.value?.unit === 'string') { const m = dv.value.unit.match(/\/(Q\d+)$/); if (m) want.push(m[1]); }
        for (const w of want) if (/^Q\d+$/.test(w) && !seen.has(w)) { seen.add(w); out.push(w); }
      }
    }
  }
  return out;
}

const MONTH_NAMES = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
const ordinal = (n: number) => n + (n % 100 >= 11 && n % 100 <= 13 ? 'th' : ['th', 'st', 'nd', 'rd'][n % 10] || 'th');

/**
 * A Wikidata time value as a reader writes it, at the precision the statement
 * claims and no finer: "15 November 2002" (day), "November 2002" (month),
 * "2002" (year), "2000s" (decade), "19th century"; years before the common era
 * end in "BCE". Coarser precisions, and anything unreadable, give ''.
 */
export function wikidataTime(v: any): string {
  const m = String(v?.time || '').match(/^([+-])(\d{1,16})-(\d\d)-(\d\d)T/);
  if (!m) return '';
  const p = Number(v?.precision), bce = m[1] === '-', y = Number(m[2]), mo = Number(m[3]), d = Number(m[4]);
  if (!y && p >= 8) return '';
  const year = bce ? `${y} BCE` : String(y);
  if (p >= 11 && d >= 1 && mo >= 1 && mo <= 12) return `${d} ${MONTH_NAMES[mo - 1]} ${year}`;
  if (p === 10 && mo >= 1 && mo <= 12) return `${MONTH_NAMES[mo - 1]} ${year}`;
  if (p === 9 || p === 11 || p === 10) return year;
  if (p === 8) return `${Math.floor(y / 10) * 10}s${bce ? ' BCE' : ''}`;
  if (p === 7) return `${ordinal(Math.ceil(y / 100))} century${bce ? ' BCE' : ''}`;
  return '';
}

/**
 * A Wikidata quantity as a reader writes it: "12,345" (a count, unit "1"),
 * "1,234.57 square kilometre" (the unit's label). A quantity whose unit has no
 * known label gives '', since "elevation above sea level 8,848.86" without its
 * metre would mislead.
 */
export function wikidataQuantity(v: any, labels: Record<string, string>): string {
  const n = Number(String(v?.amount ?? '').replace(/^\+/, ''));
  if (!isFinite(n)) return '';
  const text = Number.isInteger(n) ? n.toLocaleString('en-US') : n.toLocaleString('en-US', { maximumFractionDigits: 2 });
  const unit = String(v?.unit || '1');
  if (unit === '1') return text;
  const m = unit.match(/\/(Q\d+)$/);
  const label = m ? labels[m[1]] : '';
  return label ? `${text} ${label}` : '';
}

/** A coordinate as "66.2709 N, 47.1710 E". */
export function wikidataCoordinate(v: any): string {
  const lat = Number(v?.latitude), lon = Number(v?.longitude);
  if (!isFinite(lat) || !isFinite(lon)) return '';
  return `${Math.abs(lat).toFixed(4)} ${lat < 0 ? 'S' : 'N'}, ${Math.abs(lon).toFixed(4)} ${lon < 0 ? 'W' : 'E'}`;
}

/**
 * The facts of one item as "property value" clauses, in WIKIDATA_FACT_PROPERTIES
 * order, from its claims and the labels of the items they point at. A value
 * whose label is unknown is left out (never a bare Q id); a quantity carries
 * its "point in time" qualifier as "in 2021" when it has one, so "population
 * 12,345 in 2021" says which count it is. Strings are read only for the taxon
 * name. Empty when the item has no claim worth writing.
 */
export function wikidataFacts(ent: any, labels: Record<string, string>): string[] {
  const claims = ent?.claims;
  if (!claims) return [];
  const facts: string[] = [];
  for (const [prop, name] of WIKIDATA_FACT_PROPERTIES) {
    if (facts.length >= WIKIDATA_FACT_MAX) break;
    const values: string[] = [];
    for (const s of liveStatements(claims, prop)) {
      if (values.length >= WIKIDATA_FACT_VALUES) break;
      const dv = s.mainsnak.datavalue; let text = '';
      if (dv?.type === 'wikibase-entityid') text = labels[dv.value?.id] || '';
      else if (dv?.type === 'time') text = wikidataTime(dv.value);
      else if (dv?.type === 'quantity') {
        text = wikidataQuantity(dv.value, labels);
        const when = ((Array.isArray(s.qualifiers?.P585) ? s.qualifiers.P585 : []) as any[]).filter(q => q?.snaktype === 'value').map(q => wikidataTime(q.datavalue?.value)).filter(Boolean)[0];
        if (text && when) text += ` in ${when}`;
      }
      else if (dv?.type === 'globecoordinate') text = wikidataCoordinate(dv.value);
      else if (dv?.type === 'string' && prop === 'P225') text = clean(dv.value);
      if (text && !values.includes(text)) values.push(text);
    }
    if (values.length) facts.push(`${name} ${values.length > 1 ? values.slice(0, -1).join(', ') + ' and ' + values[values.length - 1] : values[0]}`);
  }
  return facts;
}

/** The facts as one sentence, the first letter capitalised, clauses joined by semicolons: '' when there are none. */
export function wikidataFactsSentence(facts: string[]): string {
  const f = facts.map(x => clean(x)).filter(Boolean);
  if (!f.length) return '';
  const s = f.join('; ');
  return s[0].toUpperCase() + s.slice(1) + '.';
}

/**
 * True for a Wikidata item that describes a Wikimedia page rather than a thing
 * in the world: a category, a template, a disambiguation page, a list article,
 * a project or help page. They sit in the main namespace, so the random walk
 * returns them freely (39 of the 174 wikidata atoms in the 2026-11-03 snapshot
 * were categories, taxonomy templates and disambiguation pages), and they have
 * enough sitelinks to pass the notability check. Nothing about them is a fact
 * to verify a claim against, so they are not atoms.
 */
export function wikidataHousekeeping(label: string, desc: string): boolean {
  if (/^(Category|Template|Module|Wikipedia|Portal|Help|MediaWiki|File|Draft|Book|Wikidata|Property|Lexeme):/i.test(label)) return true;
  return /^Wikimedia (category|disambiguation page|list article|template|project page|internal item|module|navigational template|KML file|set index article|permanent duplicate item|human name disambiguation page)\b|^(taxonomy|navigational|infobox|stub|citation) template$/i.test(desc.trim());
}

/**
 * How many items one wikidata run looks at. wbgetentities takes at most 50 ids per
 * call, and the random walk used to ask for only 20. Most random items fail the
 * notability check (fewer than 3 sitelinks: scholarly articles, taxa, streets), and
 * since the housekeeping filter also drops categories and templates, a batch of 20
 * often kept nothing: 99 wikidata atoms on 2 Nov, 19 on 3 Nov in the snapshot.
 * Asking for the full 50 costs no extra request and keeps the source fed.
 */
export const WIKIDATA_BATCH = 50;

/** list=random over the main namespace, a full batch of ids whatever n is (n only caps what is kept). */
export function wikidataRandomUrl(): string {
  return `https://www.wikidata.org/w/api.php?action=query&list=random&rnnamespace=0&rnlimit=${WIKIDATA_BATCH}&format=json`;
}

/** wbgetentities for up to WIKIDATA_BATCH ids (labels, descriptions, sitelinks, revision). Only Q ids are passed on. */
export function wikidataEntitiesUrl(ids: string[]): string {
  const q = ids.filter(id => /^Q\d+$/.test(id)).slice(0, WIKIDATA_BATCH);
  return `https://www.wikidata.org/w/api.php?action=wbgetentities&ids=${q.join('|')}&props=info|labels|descriptions|sitelinks&languages=en|mul&format=json`;
}

/** Ids from a wbsearchentities response. */
export function wikidataSearchIds(r: any): string[] {
  return ((r?.search || []) as any[]).map(x => String(x.id || '')).filter(id => /^Q\d+$/.test(id));
}

/**
 * The search the Internet Archive connector runs: texts with a description and
 * an open licence URL, outside the uploader shelves (ARCHIVE_EXCLUDED_COLLECTIONS),
 * most downloaded first.
 * Until 2026-11-10 the query asked for any text with a description and the
 * mapper stored "Public domain / as stated by the Archive" for the 88 percent
 * of items that carry no licence URL at all, which was a guess: the Archive
 * also lends in-copyright library scans, and 83 percent of what the source gave
 * the Commons was uploader junk that the quality gate in text.ts later had to
 * learn to refuse (issue #50). The Archive's own CC and public domain marks
 * live in `licenseurl`, so asking for it up front gives the atom its real
 * licence. The mapper still refuses every item whose licence is not open
 * (licence.ts), whatever the query says.
 *
 * Measured on the live search on 2026-11-25 (issue #50, proposal 2), each
 * query sampled over 320 to 480 docs from random pages, run through
 * archiveCandidates and the ingest gate (isStub, hasEmailAddress,
 * isCourtRecord): `licenseurl:*` alone kept 17 percent of the docs fetched,
 * and of what it kept, 13 of 81 came from the Community Texts buckets
 * (`opensource`, `community`, `opensource_media`), where the last day's stored
 * atoms were a tender-portal advert, a fan-fiction collection and a journal
 * article an uploader had marked public domain. Three things change:
 * - the licence is asked for in the query (`*publicdomain*`, `*zero*`, `*by*`
 *   and not `*nc*` or `*nd*`; the Archive's search refuses wildcards with a
 *   slash in them, so this is the closest the query can come to licence.ts,
 *   which keeps the exact reading);
 * - the Community Texts buckets are left out, and so is `publicsafetycode`,
 *   whose descriptions say the document is "made available on a noncommercial
 *   basis" whatever the licence URL says;
 * - the results are sorted by downloads, descending. The connector reads a
 *   random page out of 200, so it only ever sees the first 8,000 results, and
 *   without a sort that window is whatever order the index happens to hold:
 *   with the collections left out and no sort, 5 of 400 docs passed the
 *   licence gate (US federal court dockets and an arXiv mirror, neither under
 *   an open licence); newest first kept 5 percent (one library's bulk
 *   uploads); most downloaded first kept 45 to 52 percent across three
 *   samples, from americana, the CIA reading room, national libraries,
 *   folkscanomy and books by language.
 *
 * Measured again on 2026-11-26, the day after that query went live: the source
 * stored 70 atoms in 25 hours (6 the day before), and 49 of them sat on the
 * Archive's other uploader shelves. `booksbylanguage` and `folkscanomy` are the
 * Community Texts uploads re-shelved by language and by subject (the item keeps
 * only the derived shelf, so leaving out `opensource` did not touch them), with
 * the licence the uploader typed: a 2007 novel and a 2020 bestseller under CC0,
 * a 2016 dictionary under CC BY, a 1996 grammar, a pirate "PDF GRATIS" page,
 * two antisemitic tracts and a 1940 propaganda film, a state payroll list of
 * 84,000 named employees. `newsstand` and `magazine_rack` are the same shelves
 * for periodicals; `fringe` and `deemphasize` are the Archive's own marks for
 * items it keeps out of its own search; `reclaimtherecords` and `genealogy`
 * hold birth, death and marriage indexes of named private people, and
 * `yearbooks` school yearbooks (the Commons stores no personal data). With
 * all of them left out, four pages of the live search kept 63 of 160 docs (39
 * percent) against 67 of 160 (42 percent) before, and what is kept comes from
 * americana and university library scans, government documents, the National
 * Security Archive, NASA technical reports, dictionaries and manuals.
 *
 * The window, measured on 2026-12-04: the cron budget is 8 candidates a run
 * over 11 sources, so each source is asked for one, and until today the search
 * asked for `n * 4` rows, four, from a random page in 1 to 200. That is a pool
 * of 800 items, the most downloaded, and the source had stored 563 of them:
 * ten random pages of four gave 40 docs, 19 candidates, 10 already stored, 6
 * stubs and 3 new, and the source added 7 atoms in the day (96 runs). The
 * search's deep paging limit is 10,000 results (page times rows; beyond it the
 * Archive answers 507 DEEP_PAGING), so the window is now ARCHIVE_ROWS rows,
 * 50, from a random page in 1 to ARCHIVE_PAGES, 200, whatever the budget: the
 * whole 10,000 the search will page. The same ten pages at 50 rows gave 500
 * docs, 207 candidates, 23 stored, 43 stubs, 1 with an email address and 140
 * new, so a run that asks for one candidate has about 14 to choose from
 * instead of a 7 percent chance of one.
 */
export const ARCHIVE_ROWS = 50;
export const ARCHIVE_PAGES = 200;
export const ARCHIVE_DEEP_PAGING_LIMIT = 10000;
/** The random page one run reads, in 1 to ARCHIVE_PAGES. */
export function archivePage(random: () => number = Math.random, pages = ARCHIVE_PAGES): number {
  return 1 + Math.floor(Math.min(0.999999, Math.max(0, random())) * pages);
}
export const ARCHIVE_EXCLUDED_COLLECTIONS = [
  'opensource', 'community', 'opensource_media', // Community Texts, as uploaded
  'booksbylanguage', 'folkscanomy',              // Community Texts, re-shelved by language and by subject
  'newsstand', 'magazine_rack',                  // the same shelves for periodicals
  'fringe', 'deemphasize',                       // the Archive's own marks for items it keeps out of its search
  'reclaimtherecords', 'genealogy', 'yearbooks', // indexes of named private people, school yearbooks
  'publicsafetycode',                            // "made available on a noncommercial basis"
];
export const ARCHIVE_QUERY = `mediatype:texts AND description:* AND licenseurl:(*publicdomain* OR *zero* OR *by*) AND NOT licenseurl:(*nc* OR *nd*) AND NOT collection:(${ARCHIVE_EXCLUDED_COLLECTIONS.join(' OR ')})`;

export function archiveSearchUrl(page: number, rows = ARCHIVE_ROWS): string {
  const p = new URLSearchParams();
  p.set('q', ARCHIVE_QUERY);
  for (const f of ['identifier', 'title', 'description', 'creator', 'date', 'licenseurl']) p.append('fl[]', f);
  p.append('sort[]', 'downloads desc');
  p.set('rows', String(rows));
  p.set('page', String(page));
  p.set('output', 'json');
  return `https://archive.org/advancedsearch.php?${p.toString()}`;
}

/**
 * Internet Archive advancedsearch docs -> candidates: an identifier, a title, a
 * description of at least 100 characters and a licence URL that is PDM, CC0,
 * the retired CC public domain dedication, CC BY or CC BY-SA (licence.ts). An
 * item without a licence URL, or under any other licence, is not an atom.
 * Items of the Indian High Court judgments mirror (COURT_MIRROR_RE) are not
 * either: they are scanned court orders naming private people (text.ts,
 * isCourtRecord, which also refuses the ones whose identifier is different),
 * uploaded under CC BY 4.0, so the licence gate lets them through. A table
 * of contents pasted into the description is cut off (withoutContentsList,
 * 31 December 2026), and so is the credit to whoever scanned the item
 * (withoutUploadCredit, 1 January 2027: 'Digitized by AHEC (U.S. Army
 * Heritage Collections) http://www.carlisle.army.mil/ahec/'), so what is
 * stored is what the description says about the book, and an item whose
 * description was only its contents page or its credit falls to the stub
 * rule; the 100-character floor is read on the description as the Archive
 * gives it.
 */
export const COURT_MIRROR_RE = /^india\.highcourt\.judgement\./;

export function archiveCandidates(docs: any[]): Candidate[] {
  const desc = (d: any) => joinParts(d.description);
  const out: Candidate[] = [];
  for (const d of docs || []) {
    if (!d || typeof d.identifier !== 'string' || !d.identifier || !d.title || desc(d).length < 100) continue;
    if (COURT_MIRROR_RE.test(d.identifier)) continue;
    const licence = openLicence(d.licenseurl);
    if (!licence) continue;
    const body = withoutUploadCredit(withoutContentsList(desc(d)));
    out.push({ external_id: d.identifier, url: `https://archive.org/details/${d.identifier}`, title: clean(d.title).slice(0, 200), summary: body.slice(0, 600), content: body, authors: d.creator ? [].concat(d.creator).map(clean) : undefined, published_at: /^\d{4}-\d{2}-\d{2}/.test(String(d.date || '')) ? String(d.date).slice(0, 10) : undefined, licence });
  }
  return out;
}

/** arXiv Atom feed -> candidates (titles and abstracts run through delatex). */
export function arxivCandidates(xml: string): Candidate[] {
  const out: Candidate[] = [];
  for (const m of String(xml || '').matchAll(/<entry>([\s\S]*?)<\/entry>/g)) {
    const e = m[1]; const id = (e.match(/<id>(.*?)<\/id>/) || [])[1]; const title = clean(delatex((e.match(/<title>([\s\S]*?)<\/title>/) || [])[1])); const abs = withSentenceSpaces(clean(delatex((e.match(/<summary>([\s\S]*?)<\/summary>/) || [])[1])));
    const authors = Array.from(e.matchAll(/<name>(.*?)<\/name>/g)).map(x => clean(x[1])); const pub = (e.match(/<published>(.*?)<\/published>/) || [])[1];
    const doi = bareDoi((e.match(/<arxiv:doi[^>]*>(.*?)<\/arxiv:doi>/) || [])[1]);
    if (!id || !title || abs.length < 100) continue;
    const ver = (id.match(/v(\d+)$/) || [])[1];
    out.push({ external_id: id.replace('http://arxiv.org/abs/', ''), url: id.replace('http://', 'https://'), title, summary: abs.slice(0, 600), content: abs, authors, published_at: pub ? pub.slice(0, 10) : undefined, licence: 'arXiv.org perpetual non-exclusive licence (abstract)', source_revision: ver ? `v${ver}` : undefined, doi });
  }
  return out;
}

/** arXiv's own listing feed for one category: the day's announcements as Atom, about 100 entries, from a host
 *  apart from the export API. Served by a feed reader rather than the API's search, so it is outside the API's
 *  robot block (403 on every export.arxiv.org/api/query call from the shared egress IPs since 1 December 2026
 *  21:33 UTC, arxiv.org/denied.html) and answers in under half a second. */
export function arxivFeedUrl(cat: string): string {
  return `https://rss.arxiv.org/atom/${encodeURIComponent(cat)}`;
}

const ARXIV_FEED_PREFIX_RE = /^\s*arXiv:\S+\s+Announce Type:\s*[\w-]+\s*Abstract:\s*/;

/**
 * rss.arxiv.org Atom entries -> candidates, the same shape as `arxivCandidates` gives for the export API, so a
 * paper found by either route has the same external_id, url, hash and revision and the unique index keeps one atom.
 * The feed differs from the API in four ways, all handled here: the id is `oai:arXiv.org:2612.00061v1`; the summary
 * opens with "arXiv:2612.00061v1 Announce Type: new Abstract:", which is cut; the authors come as one
 * `<dc:creator>` line, comma separated, sometimes with an affiliation in brackets after a name, which is dropped
 * before the split; and the DOI tag is `<arxiv:DOI>` in capitals. Announce type is kept on the candidate for the
 * caller (new, cross, replace, replace-cross); a replacement is a paper whose earlier version may already be stored,
 * which the re-check and the duplicate rules handle as they do for the API route.
 */
export function arxivFeedCandidates(xml: string): (Candidate & { announce?: string })[] {
  const out: (Candidate & { announce?: string })[] = [];
  for (const m of String(xml || '').matchAll(/<entry>([\s\S]*?)<\/entry>/g)) {
    const e = m[1];
    const rawId = (e.match(/<id>(.*?)<\/id>/) || [])[1] || '';
    const id = rawId.replace(/^oai:arXiv\.org:/i, '').replace(/^https?:\/\/arxiv\.org\/abs\//, '').trim();
    const title = clean(delatex((e.match(/<title>([\s\S]*?)<\/title>/) || [])[1]));
    const abs = withSentenceSpaces(clean(delatex(((e.match(/<summary>([\s\S]*?)<\/summary>/) || [])[1] || '').replace(ARXIV_FEED_PREFIX_RE, ''))));
    const creators = (e.match(/<dc:creator>([\s\S]*?)<\/dc:creator>/) || [])[1] || '';
    const authors = clean(creators).replace(/\s*\([^()]*(?:\([^()]*\)[^()]*)*\)/g, '').split(/\s*,\s*/).map(a => a.trim()).filter(Boolean);
    const pub = (e.match(/<published>(.*?)<\/published>/) || [])[1];
    const doi = bareDoi((e.match(/<arxiv:doi[^>]*>(.*?)<\/arxiv:doi>/i) || [])[1]);
    const announce = (e.match(/<arxiv:announce_type>(.*?)<\/arxiv:announce_type>/) || [])[1];
    if (!id || !/^(?:[a-z-]+(?:\.[A-Z]{2})?\/)?\d{4}\.?\d{3,5}(?:v\d+)?$/.test(id) || !title || abs.length < 100) continue;
    const ver = (id.match(/v(\d+)$/) || [])[1];
    out.push({ external_id: id, url: `https://arxiv.org/abs/${id}`, title, summary: abs.slice(0, 600), content: abs, authors: authors.length ? authors : undefined, published_at: pub ? pub.slice(0, 10) : undefined, licence: 'arXiv.org perpetual non-exclusive licence (abstract)', source_revision: ver ? `v${ver}` : undefined, doi, announce: announce || undefined });
  }
  return out;
}

/**
 * arXiv's OAI-PMH interface (oaipmh.arxiv.org, a third host beside the listing feed and the export API): the
 * records of one archive updated since a date, in the arXivRaw format, which carries every version with its date,
 * the licence URL, the DOI and the abstract. The listing feed is empty from Saturday 05:00 UTC until Monday's
 * announcement (arXiv announces Sunday to Thursday nights; measured 5 December 2026: `<feed>` with no entry for
 * cs.AI, econ, q-bio and math.OC, and every run from 05:48 UTC fell to the export API, which the shared egress IP
 * gets 429 from). The OAI route fills the weekend from the last announcement days. Only the small archives are
 * asked: the ARXIV_OAI_DAYS-day window measured on Saturday 5 December 2026 at 300 to 360 KB in 0.6 to 2.1 s for
 * econ, q-bio and q-fin (116 to 150 records, every one a candidate) and 1.1 to 1.3 MB in 2.5 to 3.4 s for eess and
 * stat (418 and 475); `cs` is 1,300 records and 4.2 MB for a single day, too heavy for a 15-minute run, `math` 2 MB.
 */
export const ARXIV_OAI_SETS = ['econ', 'q-bio', 'q-fin', 'stat', 'eess'];
export const ARXIV_OAI_DAYS = 3;

export function arxivOaiUrl(set: string, from: string): string {
  return `https://oaipmh.arxiv.org/oai?verb=ListRecords&metadataPrefix=arXivRaw&set=${encodeURIComponent(set)}&from=${encodeURIComponent(from)}`;
}

/** The `from` date for the OAI route: ARXIV_OAI_DAYS days before `now`, as YYYY-MM-DD (UTC), so the window always
 *  holds at least one announcement day (Thursday night's from a Sunday run). */
export function arxivOaiFrom(now: Date = new Date()): string {
  return new Date(now.getTime() - ARXIV_OAI_DAYS * 86400e3).toISOString().slice(0, 10);
}

/** One of ARXIV_OAI_SETS at random. */
export function arxivOaiSet(random: () => number = Math.random): string {
  return ARXIV_OAI_SETS[Math.min(ARXIV_OAI_SETS.length - 1, Math.floor(random() * ARXIV_OAI_SETS.length))];
}

/**
 * arXivRaw OAI records -> candidates, the same shape as `arxivCandidates` gives for the export API and
 * `arxivFeedCandidates` for the listing feed, so a paper found by any route is one atom: external_id `2612.05905v1`
 * from the record's `<id>` and its last `<version>`, the same url, revision and licence line, published_at from the
 * first version's date (the API's `<published>`), authors from the one `<authors>` line split on commas and "and"
 * (affiliations in brackets dropped first, as in the feed), the DOI from `<doi>`. A record whose abstract is under
 * 100 characters is a stub and is dropped, as on the other routes.
 */
export function arxivOaiCandidates(xml: string): Candidate[] {
  const out: Candidate[] = [];
  for (const m of String(xml || '').matchAll(/<record>([\s\S]*?)<\/record>/g)) {
    const e = m[1];
    const id = ((e.match(/<id>(.*?)<\/id>/) || [])[1] || '').trim();
    const versions = Array.from(e.matchAll(/<version version="(v\d+)">([\s\S]*?)<\/version>/g));
    const ver = versions.length ? versions[versions.length - 1][1] : '';
    const firstDate = versions.length ? (versions[0][2].match(/<date>(.*?)<\/date>/) || [])[1] : undefined;
    const title = clean(delatex((e.match(/<title>([\s\S]*?)<\/title>/) || [])[1]));
    const abs = withSentenceSpaces(clean(delatex((e.match(/<abstract>([\s\S]*?)<\/abstract>/) || [])[1])));
    const line = clean(delatex((e.match(/<authors>([\s\S]*?)<\/authors>/) || [])[1]));
    const authors = line.replace(/\s*\([^()]*(?:\([^()]*\)[^()]*)*\)/g, '').split(/\s*,\s*|\s+and\s+/).map(a => a.trim()).filter(Boolean);
    const doi = bareDoi((e.match(/<doi>(.*?)<\/doi>/) || [])[1]);
    if (!id || !ver || !/^(?:[a-z-]+(?:\.[A-Z]{2})?\/)?\d{4}\.?\d{3,5}$/.test(id) || !title || abs.length < 100) continue;
    const pub = firstDate && !isNaN(Date.parse(firstDate)) ? new Date(firstDate).toISOString().slice(0, 10) : undefined;
    out.push({ external_id: `${id}${ver}`, url: `https://arxiv.org/abs/${id}${ver}`, title, summary: abs.slice(0, 600), content: abs, authors: authors.length ? authors : undefined, published_at: pub, licence: 'arXiv.org perpetual non-exclusive licence (abstract)', source_revision: ver, doi });
  }
  return out;
}

/**
 * A Gutenberg title as a reader would write it. gutendex copies the catalogue's MARC 245 field, and for about
 * one book in fourteen the subtitle marker comes with it: "The unknown seven : $b A detective story",
 * "Peter Pan : $b [Peter and Wendy]", "Liebe ist ewig : $b Roman" (49 of 665 stored titles on 17 November 2026).
 * The marker becomes a colon; any other subfield code left in the title ($a, $c, $n, $p) goes. Gutenberg only:
 * an arXiv title's "$p$" is mathematics.
 */
export function marcTitle(title: unknown): string {
  return clean(title).replace(/\s*:\s*\$b\s+/g, ': ').replace(/\s*\$[a-z]\s+/g, ' ').replace(/\s+/g, ' ').trim();
}

/**
 * One Gutenberg book as a candidate, the same shape whichever route found it (gutendex or the RDF record), so the
 * content hash of a book is the same from both and the unique index keeps one atom. Needs a summary or a subject.
 */
export function gutenbergBook(id: string | number, rawTitle: unknown, authors: string[], summary: string, subjects: string[], lang?: string): Candidate | null {
  const title = marcTitle(rawTitle);
  if (!title || (!summary && !subjects.length)) return null;
  return { external_id: String(id), url: `https://www.gutenberg.org/ebooks/${id}`, title: title.slice(0, 200), summary: clean(summary || `${title}. Subjects: ${subjects.slice(0, 6).join('; ')}`).slice(0, 600), content: clean(summary) + ' Subjects: ' + subjects.join('; '), authors, published_at: undefined, licence: 'Public domain', ...(lang ? { lang } : {}) };
}

/** Project Gutenberg (gutendex) books -> candidates. */
export function gutenbergCandidates(books: any[]): Candidate[] {
  const out: Candidate[] = [];
  for (const b of books || []) {
    if (!b || !b.title) continue;
    const c = gutenbergBook(b.id, b.title, (b.authors || []).map((a: any) => a.name), b.summaries?.[0] || '', b.subjects || []);
    if (c) out.push(c);
  }
  return out;
}

/**
 * Project Gutenberg's own catalogue record for one book: `https://www.gutenberg.org/cache/epub/{id}/pg{id}.rdf`,
 * one small XML file per ebook number, the same feed their catalog CSV is made from (issue #113). Read from the
 * primary source instead of a volunteer mirror's page cache, and reachable for every book, not the 3,200 most
 * downloaded that gutendex's cached pages hold.
 */
export const GUTENBERG_RDF_BASE = 'https://www.gutenberg.org';
/**
 * Where the records are read from, in order. www.gutenberg.org answers 503 "Temporarily Down for Maintenance"
 * (Retry-After six hours, in under half a second) to the Edge egress address and to the sandbox for days at a
 * time (28 November to 1 December 2026, and again from 2 December), and then every record fails at once.
 * gutenberg.pglaf.org is the Project Gutenberg Literary Archive Foundation's own master mirror, listed first on
 * gutenberg.org/MIRRORS.ALL: the same `/cache/epub/{id}/pg{id}.rdf` files, 1.0 to 1.9 s each and 14 in
 * parallel in 1.4 s on 3 December 2026 while www answered 503. The other public mirrors carry the ebook files
 * but not the cache/epub records (xmission, csclub, mirrorservice, nexcess all 404). A base is tried only when
 * no record answered from the one before, so a healthy www costs nothing extra.
 */
export const GUTENBERG_RDF_BASES = [GUTENBERG_RDF_BASE, 'https://gutenberg.pglaf.org'];
export function gutenbergRdfUrl(id: number, base = GUTENBERG_RDF_BASE): string {
  return `${base.replace(/\/+$/, '')}/cache/epub/${id}/pg${id}.rdf`;
}
/**
 * Ebook numbers to draw from. Numbers are given in order and nearly all exist: on 1 December 2026, of 15 numbers
 * tried between 12 and 77,000 (12, 345, 5000, 10000, ..., 77000) only 2001 and 70001 were 404, and 77000 was a
 * book released in 2025. On 3 December 2026 the newest record on the mirror was 80004 (80005 and up 404), so
 * the range ends at 80000. A number past the newest release is a 404 in about a second and is simply skipped.
 */
export const GUTENBERG_MAX_ID = 80000;
/** Records read for each candidate wanted: a few are 404, sound recordings or without a summary or subject. */
export const GUTENBERG_RDF_DRAWS = 3;
/** One RDF record is about 20 KB and answered in 0.2 to 0.6 s from the sandbox; they are read in parallel. */
export const GUTENBERG_RDF_TIMEOUT_MS = 5000;

/** Distinct random ebook numbers in 1 to `maxId`, `draws` for each of the `n` candidates wanted, bounded. */
export function gutenbergRdfIds(n: number, random: () => number = Math.random, maxId = GUTENBERG_MAX_ID, draws = GUTENBERG_RDF_DRAWS): number[] {
  const out: number[] = [];
  const want = Math.max(0, Math.min(n * draws, maxId));
  for (let tries = 0; out.length < want && tries < want * 10; tries++) {
    const id = Math.min(maxId, Math.max(1, 1 + Math.floor(random() * maxId)));
    if (!out.includes(id)) out.push(id);
  }
  return out;
}

const rdfInner = (block: string, tag: string): string[] => Array.from(block.matchAll(new RegExp(`<${tag}(?:\\s[^>]*)?>([\\s\\S]*?)</${tag}>`, 'g'))).map((m) => m[1]);
const rdfValue = (block: string) => clean((block.match(/<rdf:value(?:\s[^>]*)?>([\s\S]*?)<\/rdf:value>/) || [])[1]);

/**
 * A Gutenberg RDF record -> candidate, or null when the book is not for the Commons: not "Public domain in the
 * USA." (a few hundred items are copyrighted and carry a different rights line), not a text (audio books are
 * `dcterms:type` Sound), or with neither a summary (`pgterms:marc520`, the same text gutendex serves as
 * `summaries`) nor a Library of Congress subject heading. Authors are the `dcterms:creator` agents (editors,
 * translators and illustrators are `marcrel:*` and are left out, as gutendex's `authors` leaves them out), in the
 * catalogue's "Surname, Given" form. The language is the RFC 4646 tag.
 */
export function gutenbergRdfCandidate(xml: string, id: number): Candidate | null {
  const ebook = (String(xml || '').match(/<pgterms:ebook\b[\s\S]*?<\/pgterms:ebook>/) || [])[0];
  if (!ebook) return null;
  const about = (ebook.match(/<pgterms:ebook[^>]*rdf:about="(?:[^"]*\/)?ebooks\/(\d+)"/) || [])[1];
  const rights = clean(rdfInner(ebook, 'dcterms:rights')[0]);
  if (!/^public domain in the usa\.?$/i.test(rights)) return null;
  const type = rdfValue(rdfInner(ebook, 'dcterms:type')[0] || '');
  if (type && type !== 'Text') return null;
  const authors = rdfInner(ebook, 'dcterms:creator').map((c) => clean(rdfInner(c, 'pgterms:name')[0])).filter(Boolean);
  const summary = clean(rdfInner(ebook, 'pgterms:marc520')[0]);
  const subjects = rdfInner(ebook, 'dcterms:subject').filter((s) => /dcam:memberOf[^>]*\/LCSH"/.test(s)).map(rdfValue).filter(Boolean);
  const lang = rdfValue(rdfInner(ebook, 'dcterms:language')[0] || '');
  return gutenbergBook(about || id, rdfInner(ebook, 'dcterms:title')[0] || '', authors, summary, subjects, /^[a-z]{2,3}$/i.test(lang) ? lang.toLowerCase() : undefined);
}

/**
 * The RDF route as a pure function, so the fallback order is testable: read every id from the first base in
 * parallel; when at least one record answered, that base's candidates are the result (records that answered but
 * gave none, 404s and recordings, are not the route's failure); when none answered (503, timeouts, a moved cache
 * path) the next base is asked. `null` when no base answered, so the caller can fall back to gutendex.
 * `read(url)` resolves to the record body or rejects; its own timeout is the caller's.
 */
export async function gutenbergRdfDiscover(ids: number[], read: (url: string) => Promise<string>, bases: readonly string[] = GUTENBERG_RDF_BASES): Promise<{ base: string; answered: number; candidates: Candidate[] } | null> {
  for (const base of bases) {
    const records = await Promise.allSettled(ids.map((id) => read(gutenbergRdfUrl(id, base))));
    let answered = 0;
    const candidates: Candidate[] = [];
    records.forEach((r, i) => {
      if (r.status !== 'fulfilled') return;
      answered++;
      const c = gutenbergRdfCandidate(String(r.value), ids[i]);
      if (c) candidates.push(c);
    });
    if (answered > 0) return { base, answered, candidates };
  }
  return null;
}

/**
 * The abstract of a PubMed record: the text of its <Abstract> element, or, when the record has none, of its first
 * <OtherAbstract> (the publisher's abstract in the article's own language, for a paper PubMed has not translated).
 * Never both. Why: a record can carry, after <Abstract>, an <OtherAbstract Type="Publisher" Language="spa"> with the
 * publisher's translation, or an <OtherAbstract Type="plain-language-summary"> with the same findings told again
 * in plain words; reading every <AbstractText> wherever it stood joined them to the abstract, so 151 of the 2,971
 * PubMed atoms on the live Commons of 2 January 2027 (106 translations in German, Spanish, Portuguese, Chinese,
 * French, Russian, Polish and Welsh, 59 plain-language summaries) carried a second abstract after the first, and
 * three records that have only the publisher's abstract carried it twice over in two languages. The abstract is
 * the passage; a translation or a retelling of it is not a second passage. Structured abstracts keep every
 * <AbstractText Label="METHODS"> part of the one element they are in.
 */
export function pubmedAbstract(article: string): string {
  const a = String(article || '');
  const texts = (block: string) => Array.from(block.matchAll(/<AbstractText[^>]*>([\s\S]*?)<\/AbstractText>/g)).map(x => x[1]).join(' ');
  const own = (a.match(/<Abstract>([\s\S]*?)<\/Abstract>/) || [])[1];
  const other = (a.match(/<OtherAbstract\b[^>]*>([\s\S]*?)<\/OtherAbstract>/) || [])[1];
  return withSentenceSpaces(clean(texts(own || other || '')));
}

/** PubMed efetch XML -> candidates (abstract of at least 150 characters). */
export function pubmedCandidates(xml: string): Candidate[] {
  const out: Candidate[] = [];
  for (const m of String(xml || '').matchAll(/<PubmedArticle>([\s\S]*?)<\/PubmedArticle>/g)) {
    const a = m[1]; const pmid = (a.match(/<PMID[^>]*>(\d+)<\/PMID>/) || [])[1]; const title = clean((a.match(/<ArticleTitle>([\s\S]*?)<\/ArticleTitle>/) || [])[1]);
    const abs = pubmedAbstract(a); const year = (a.match(/<PubDate>[\s\S]*?<Year>(\d{4})<\/Year>/) || [])[1];
    // One <Author> element at a time, so an author without a ForeName (or a CollectiveName) is not paired with the next author's ForeName.
    const authors = Array.from(a.matchAll(/<Author\b[^>]*>([\s\S]*?)<\/Author>/g)).map(x => {
      const last = (x[1].match(/<LastName>(.*?)<\/LastName>/) || [])[1]; const fore = (x[1].match(/<ForeName>(.*?)<\/ForeName>/) || [])[1];
      return last ? clean(fore ? fore + ' ' + last : last) : '';
    }).filter(Boolean).slice(0, 8);
    // The article's own ArticleIdList (the first one in PubmedData), never the DOI of a paper in its ReferenceList.
    const ownIds = (a.match(/<PubmedData>[\s\S]*?<ArticleIdList>([\s\S]*?)<\/ArticleIdList>/) || [])[1] || '';
    const doi = bareDoi((ownIds.match(/<ArticleId IdType="doi">(.*?)<\/ArticleId>/) || [])[1]);
    if (!pmid || !title || abs.length < 150) continue;
    out.push({ external_id: pmid, url: `https://pubmed.ncbi.nlm.nih.gov/${pmid}/`, title, summary: abs.slice(0, 600), content: abs, authors, published_at: year ? `${year}-01-01` : undefined, licence: 'Abstract as published; citation data public domain (NLM)', pmid, doi });
  }
  return out;
}

/** Ids from a PubMed esearch JSON response. */
export function pubmedSearchIds(s: any): string[] {
  return ((s?.esearchresult?.idlist || []) as any[]).map(String).filter(id => /^\d+$/.test(id));
}

/** Month names Wikinews uses in its dateline ("Sunday, October 25, 2026"). */
const MONTHS = ['january', 'february', 'march', 'april', 'may', 'june', 'july', 'august', 'september', 'october', 'november', 'december'];

/** The dateline at the start of a Wikinews article -> YYYY-MM-DD, or undefined. */
export function wikinewsDate(text: string): string | undefined {
  const m = String(text || '').slice(0, 120).match(/(?:[A-Z][a-z]+day,\s*)?([A-Z][a-z]+)\s+(\d{1,2}),\s+(\d{4})/);
  if (!m) return undefined;
  const mon = MONTHS.indexOf(m[1].toLowerCase());
  if (mon < 0) return undefined;
  return `${m[3]}-${String(mon + 1).padStart(2, '0')}-${m[2].padStart(2, '0')}`;
}

/**
 * Wikinews pages in the article namespace that are not news: the daily crossword ("Crosswords/2005/February/22",
 * whose text is the same invitation to print it out every day), the digests of 2004 (an index of articles, not
 * one), and a writer's working notes kept as a subpage of an article ("... speech on Hurricane Wilma/Notes").
 * generator=random hands them out like any other page; nine crosswords, a digest and a notes page were stored
 * between 27 October and 24 November 2026. A brief ("... crashes in Venezuela/Brief") is a real short article
 * and stays.
 */
export const WIKINEWS_NOT_AN_ARTICLE_RE = /^(Crosswords|Digest)\/|\/Notes$/;

/**
 * Wikinews (MediaWiki API, prop=extracts|info|revisions) pages -> candidates. The dateline is the fact's date.
 * The extract loses the footnote marks of its inline references ("found here[1] (warning") and the wiki links an
 * editor left broken ("{{w|Hakimullah Mehsud]]" becomes "Hakimullah Mehsud"; both in text.ts) first.
 */
export function wikinewsCandidates(r: any, n: number): Candidate[] {
  const out: Candidate[] = [];
  for (const p of Object.values((r?.query?.pages || {}) as Record<string, any>)) {
    const text = withoutSpacedPunctuation(withoutBrokenWikiLinks(withoutFootnoteMarks(withoutFileNames(clean(p?.extract || '')))));
    if (!p?.title || text.length < 200 || /^(Wikinews|Category|Template|Portal):/.test(p.title) || WIKINEWS_NOT_AN_ARTICLE_RE.test(String(p.title))) continue;
    const date = wikinewsDate(text) || (p.touched ? String(p.touched).slice(0, 10) : undefined);
    const body = text.replace(/^(?:[A-Z][a-z]+day,\s*)?[A-Z][a-z]+\s+\d{1,2},\s+\d{4}\s*/, '');
    out.push({ external_id: String(p.pageid), url: p.fullurl || `https://en.wikinews.org/wiki/${encodeURIComponent(String(p.title).replace(/ /g, '_'))}`, title: clean(p.title).slice(0, 200), summary: body.slice(0, 600), content: body, published_at: date, licence: 'CC BY 2.5', lang: 'en',
      source_revision: p.lastrevid ? String(p.lastrevid) : undefined });
    if (out.length >= n) break;
  }
  return out;
}

/** OpenAlex stores abstracts as an inverted index {word: [positions]}; put the words back in order. */
export function openalexAbstract(inv: any): string {
  if (!inv || typeof inv !== 'object') return '';
  const words: string[] = [];
  for (const [w, positions] of Object.entries(inv as Record<string, number[]>)) for (const i of positions || []) words[i] = w;
  // Physics abstracts come with their LaTeX ("$\\ensuremath{\\pi}\\ensuremath{\\pi}$ scattering", "$\\mathrm{HgTe}$"), 10 of the
  // 1,258 openalex atoms on the Commons of 18 December 2026, so they go through delatex as arXiv abstracts do.
  // The abstract's own heading ("Abstract The ...") goes too, 47 of the 1,441 openalex atoms on the Commons of 25 December 2026.
  return withoutAbstractLabel(withSentenceSpaces(clean(delatex(withoutEscapedNewlines(words.filter(Boolean).join(' '))))));
}

/** OpenAlex works -> candidates: open-access, not retracted, with an abstract; DOI kept for the retraction check. */
export function openalexCandidates(works: any[], n: number): Candidate[] {
  const out: Candidate[] = [];
  for (const w of works || []) {
    if (!w || !w.title || w.is_retracted) continue;
    const abs = openalexAbstract(w.abstract_inverted_index);
    // A library's access notice in place of an abstract (isAccessNotice) is refused here, before "Published in ..." is added to the content: with
    // that sentence the body no longer reads as a notice, so isStub in the ingester would let it through.
    if (abs.length < 150 || isAccessNotice(abs)) continue;
    const id = String(w.id || '').replace('https://openalex.org/', '');
    const doi = bareDoi(w.doi);
    // An http:// landing page falls through to the DOI or the OpenAlex page instead of dropping the work.
    const landing = String(w.primary_location?.landing_page_url || '');
    const url = /^https:\/\//.test(landing) ? landing : (doi ? `https://doi.org/${doi}` : (id ? `https://openalex.org/${id}` : ''));
    if (!/^https:\/\//.test(url)) continue;
    const venue = w.primary_location?.source?.display_name;
    const lic = w.primary_location?.license || w.open_access?.oa_status;
    out.push({ external_id: id || undefined, url, title: clean(delatex(w.title)).slice(0, 300), summary: abs.slice(0, 600), content: abs + (venue ? ` Published in ${clean(venue)}.` : ''),
      authors: (w.authorships || []).slice(0, 8).map((a: any) => clean(a?.author?.display_name)).filter(Boolean), published_at: /^\d{4}-\d{2}-\d{2}$/.test(String(w.publication_date || '')) ? w.publication_date : undefined,
      licence: 'CC0 1.0 (metadata); abstract as published' + (lic && /^cc-/i.test(String(lic)) ? ` (${String(lic).toUpperCase()})` : ''), doi });
    if (out.length >= n) break;
  }
  return out;
}

/**
 * Search URLs for a gap topic (a few lower-case words). One per source that
 * has a public search API; sources without one (gutenberg, archive_org, CKAN)
 * are skipped by the gap filler. The words are joined the way each API likes.
 * `key` is sent only where the API takes one in the query (OpenAlex `api_key`).
 */
export function searchUrl(slug: string, topic: string, n: number, key = ''): string | null {
  const words = topic.split(/\s+/).filter(Boolean);
  if (!words.length) return null;
  const q = encodeURIComponent(words.join(' '));
  switch (slug) {
    case 'wikipedia': return `https://en.wikipedia.org/w/api.php?action=query&list=search&srsearch=${q}&srlimit=${n}&format=json`;
    case 'wikipedia_es': return `https://es.wikipedia.org/w/api.php?action=query&list=search&srsearch=${q}&srlimit=${n}&format=json`;
    case 'wikidata': return `https://www.wikidata.org/w/api.php?action=wbsearchentities&search=${q}&language=en&limit=${n}&format=json`;
    case 'wikinews': return `https://en.wikinews.org/w/api.php?action=query&generator=search&gsrsearch=${q}&gsrnamespace=0&gsrlimit=${n}&prop=extracts|info&exintro=1&explaintext=1&exlimit=${n}&inprop=url&format=json`;
    case 'openalex': return `https://api.openalex.org/works?search=${q}&filter=has_abstract:true,is_retracted:false&per-page=${n}&select=id,doi,title,abstract_inverted_index,authorships,publication_date,primary_location,is_retracted,open_access&mailto=hello@heliusnetwork.com${key ? `&api_key=${encodeURIComponent(key)}` : ''}`;
    case 'arxiv': return `https://export.arxiv.org/api/query?search_query=${words.map(w => 'all:' + encodeURIComponent(w)).join('+AND+')}&max_results=${n}`;
    case 'pubmed': return `https://eutils.ncbi.nlm.nih.gov/entrez/eutils/esearch.fcgi?db=pubmed&term=${words.map(w => encodeURIComponent(w)).join('+AND+')}&retmax=${n}&sort=relevance&retmode=json`;
    default: return null;
  }
}

/* ---------- how fast a source answers, and how often it may be asked ---------- */

/** The time a connector call gets by default, and the longer one for the two APIs that answer slowly. */
export const DEFAULT_TIMEOUT_MS = 8000;
export const SLOW_TIMEOUT_MS = 20000;

/**
 * gutendex pages: 32 books a page in popularity order, so `GUTENDEX_PAGES` pages hold the 3,200 most downloaded
 * books. Timed from the sandbox on 29 and 30 November 2026 (issue #113): a page gutendex has cached answers in
 * under half a second whatever its depth (pages 1, 3, 12, 25, 30, 31, 40, 50, 60, 80 and 100 all did), and an
 * uncached one takes 15 s or does not answer at all (pages 7, 18 and 35), then is usually cached by the next ask.
 * So one long call bought nothing: the connector asks up to `GUTENDEX_TRIES` distinct random pages for
 * `GUTENDEX_TRY_TIMEOUT_MS` each and keeps the first that answers. The old walk, pages 1 to 30 at 20 s, had
 * stored 820 of its 960 books by 30 November and timed out in a third of the runs.
 */
export const GUTENDEX_PAGES = 100;
export const GUTENDEX_TRIES = 3;
export const GUTENDEX_TRY_TIMEOUT_MS = 6000;

/** The distinct random gutendex pages one run tries, in order, each in 1 to `pages`. */
export function gutendexPages(random: () => number = Math.random, tries = GUTENDEX_TRIES, pages = GUTENDEX_PAGES): number[] {
  const out: number[] = [];
  const want = Math.max(0, Math.min(tries, pages));
  for (let draws = 0; out.length < want && draws < want * 10; draws++) {
    const p = Math.min(pages, Math.max(1, 1 + Math.floor(random() * pages)));
    if (!out.includes(p)) out.push(p);
  }
  return out;
}

/**
 * How long a call to this source may take. arXiv's export API often takes longer than 8 s to answer a sorted
 * query: on 13 November 2026 it timed out in 5 of 12 runs while every other source answered, so it gets 20 s.
 * gutendex gets `GUTENDEX_TRY_TIMEOUT_MS` a page, three pages at most, which is under the 20 s it had before
 * (see `gutendexPages`). The rest keep 8 s so a dead source cannot eat the run.
 */
export function fetchTimeoutMs(slug: string): number {
  if (slug === 'arxiv') return SLOW_TIMEOUT_MS;
  if (slug === 'gutenberg') return GUTENDEX_TRY_TIMEOUT_MS;
  return DEFAULT_TIMEOUT_MS;
}

/** arXiv's terms of use ask for at least three seconds between calls to its API. */
export const ARXIV_GAP_MS = 3000;

/**
 * Milliseconds to wait before calling a paced API again, given when it was last called (undefined: never) and the
 * time now. A run can reach arXiv twice (the gap search, then the random walk) within a second, which its API answers
 * with 429 (seen 13 November 2026); waiting out the gap costs at most three seconds of a forty-second run.
 */
export function waitBefore(lastCallAt: number | undefined, now: number, gapMs = ARXIV_GAP_MS): number {
  if (lastCallAt === undefined || !Number.isFinite(lastCallAt)) return 0;
  return Math.max(0, Math.min(gapMs, gapMs - (now - lastCallAt)));
}
