// deno test --allow-read tests/   (every olo-ingest connector against recorded API responses; no network)
//
// The fixtures in tests/fixtures/ingest/ are real API responses, trimmed, or
// reconstructed from each API's documentation where the live API could not be
// reached; tests/fixtures/ingest/README.md says which is which.
import { assert, assertEquals } from './_assert.ts';
import { ARCHIVE_DEEP_PAGING_LIMIT, ARCHIVE_EXCLUDED_COLLECTIONS, ARCHIVE_PAGES, ARCHIVE_QUERY, ARCHIVE_ROWS, archiveCandidates, archivePage, archiveSearchUrl, arxivCandidates, arxivFeedCandidates, arxivFeedUrl, ARXIV_OAI_DAYS, ARXIV_OAI_SETS, arxivOaiCandidates, arxivOaiFrom, arxivOaiSet, arxivOaiUrl, bareDoi, gutenbergCandidates, gutenbergRdfCandidate, gutenbergRdfDiscover, openalexAbstract, openalexCandidates, pubmedAbstract, pubmedCandidates, pubmedSearchIds, searchUrl, wikiCandidate, wikidataCandidates, wikidataClaimsUrl, wikidataEntitiesUrl, wikidataFacts, wikidataLabels, wikidataLabelsUrl, wikidataRandomUrl, wikidataSearchIds, wikidataValueIds, WIKIDATA_BATCH, WIKIDATA_FACT_MAX, WIKIDATA_FACT_VALUES, WIKINEWS_NOT_AN_ARTICLE_RE, wikinewsCandidates, wikinewsDate, wikiSearchTitles } from '../functions/olo-ingest/sources.ts';
import { dataGovCandidates } from '../functions/olo-ingest/datagov.ts';
import { isCatalogueRecord, isStub } from '../functions/olo-ingest/text.ts';

const text = (name: string) => Deno.readTextFile(new URL(`./fixtures/ingest/${name}`, import.meta.url));
const json = async (name: string) => JSON.parse(await text(name));
const noHtml = (s: string | undefined) => !/<[a-z/][^>]*>|&[a-z]+;|&#\d+;/i.test(s || '');

/* ---------- wikipedia, wikipedia_es ---------- */

Deno.test('wikipedia: a live REST summary maps to a candidate with its revision', async () => {
  const c = wikiCandidate(await json('wikipedia.summary.json'), 'en')!;
  assertEquals(c.external_id, '23301');
  assertEquals(c.url, 'https://en.wikipedia.org/wiki/Project_Gutenberg');
  assertEquals(c.title, 'Project Gutenberg');
  assert(c.summary!.startsWith('Online digital book library. Project Gutenberg (PG) is a volunteer effort'));
  assert(c.content!.includes('"encourage the creation and distribution of eBooks."'), 'quotes kept as plain text');
  assertEquals(c.published_at, '2026-10-12');
  assertEquals(c.source_revision, '1379930713');
  assertEquals(c.licence, 'CC BY-SA 4.0');
  assert(noHtml(c.summary) && noHtml(c.content));
});

Deno.test('wikipedia: a live disambiguation page is rejected', async () => {
  assertEquals(wikiCandidate(await json('wikipedia.disambiguation.json'), 'en'), null);
});

Deno.test('wikipedia: a live list=search response gives titles; snippets with HTML are ignored', async () => {
  assertEquals(wikiSearchTitles(await json('wikipedia.search.json')), ['Coral reef', 'Coral bleaching', 'Great Barrier Reef']);
});

Deno.test('wikipedia_es: a Spanish summary keeps lang es, accents and the es URL', async () => {
  const c = wikiCandidate(await json('wikipedia_es.summary.json'), 'es')!;
  assertEquals(c.lang, 'es');
  assertEquals(c.url, 'https://es.wikipedia.org/wiki/Proyecto_Gutenberg');
  assert(c.summary!.startsWith('biblioteca digital de libros electrónicos gratuitos. El Proyecto Gutenberg'));
  assert(c.content!.includes('más antigua'));
  assertEquals(c.source_revision, '170123456');
});

Deno.test('wikipedia: a summary just under 200 characters is a stub and is rejected', async () => {
  const p = await json('wikipedia.summary.json');
  assertEquals(wikiCandidate({ ...p, extract: p.extract.slice(0, 199) }, 'en'), null);
  assert(wikiCandidate({ ...p, extract: p.extract.slice(0, 200) }, 'en') !== null);
  assertEquals(wikiCandidate({ ...p, extract: undefined }, 'en'), null);
});

/* ---------- wikidata ---------- */

Deno.test('wikidata: live wbgetentities; an item named only by its "mul" label is kept (Q42)', async () => {
  const e = await json('wikidata.entities.json');
  // Recorded with the old request (languages=en): Q42 came back with no label at all, so it was dropped.
  assertEquals(e.entities.Q42.labels.en, undefined, 'the live record really has no English label');
  assertEquals(wikidataCandidates(e, ['Q42', 'Q1'], 5).map(c => c.external_id), ['Q1']);
  // index.ts now asks for languages=en|mul, which adds the language-independent label.
  e.entities.Q42.labels.mul = { language: 'mul', value: 'Douglas Adams' };
  const out = wikidataCandidates(e, ['Q42', 'Q1'], 5);
  assertEquals(out.map(c => c.external_id), ['Q42', 'Q1']);
  assertEquals(out[0].title, 'Douglas Adams');
  assertEquals(out[0].summary, 'Douglas Adams: British science fiction writer and humorist (1952-2001).');
  assertEquals(out[0].url, 'https://www.wikidata.org/wiki/Q42');
  assertEquals(out[0].source_revision, '2560674217');
  assertEquals(out[1].title, 'universe');
  assertEquals(out[1].content, 'universe. totality consisting of space, time, matter and energy. Described in 5 Wikimedia projects.');
});

Deno.test('wikidata: no description, fewer than 3 sitelinks, or a missing entity are skipped', async () => {
  const e = await json('wikidata.edge.json');
  const out = wikidataCandidates(e, ['Q11292', 'Q130000001', 'Q999999999', 'Q7343', 'Q404'], 5);
  assertEquals(out.map(c => c.external_id), ['Q7343']);
  assertEquals(out[0].title, 'Great Barrier Reef');
  assertEquals(wikidataCandidates(e, ['Q7343'], 0).length, 1, 'n is checked after a push, so at least one is returned');
});

Deno.test('wikidata: live claims and labels become a facts sentence in the summary and the content', async () => {
  // wikidata.claims.json: the fact properties of three items read on 23 November 2026 (a footballer, a river, an insect);
  // wikidata.labels.json: the labels of the ten items their values point at, from the same day.
  const claims = await json('wikidata.claims.json'), labels = wikidataLabels(await json('wikidata.labels.json'));
  const ids = ['Q107642388', 'Q6751402', 'Q14844096'];
  assertEquals(wikidataValueIds(claims, ids), ['Q5', 'Q159', 'Q5343', 'Q937857', 'Q889348', 'Q4022', 'Q2164', 'Q16521', 'Q7432', 'Q14844109']);
  assertEquals(labels.Q5, 'human');
  assertEquals(wikidataFacts(claims.entities.Q107642388, labels), ['instance of human', 'country of citizenship Russia', 'date of birth 15 November 2002', 'place of birth Saransk', 'occupation association football player', 'member of sports team FC Ural Yekaterinburg']);
  assertEquals(wikidataFacts(claims.entities.Q6751402, labels), ['instance of river', 'country Russia', 'located in Nenets Autonomous Okrug', 'coordinates 66.2709 N, 47.1710 E']);
  assertEquals(wikidataFacts(claims.entities.Q14844096, labels), ['instance of taxon', 'taxon name Artimpaza quadrimaculata', 'taxon rank species', 'parent taxon Artimpaza']);
  const e = { entities: { Q107642388: { lastrevid: 2300000001, labels: { en: { value: 'Yuri Zheleznov' } }, descriptions: { en: { value: 'Russian footballer' } }, sitelinks: { a: 1, b: 1, c: 1, d: 1 } } } };
  const facts = { Q107642388: wikidataFacts(claims.entities.Q107642388, labels) };
  const [c] = wikidataCandidates(e, ['Q107642388'], 1, facts);
  assertEquals(c.summary, 'Yuri Zheleznov: Russian footballer. Instance of human; country of citizenship Russia; date of birth 15 November 2002; place of birth Saransk; occupation association football player; member of sports team FC Ural Yekaterinburg.');
  assertEquals(c.content, 'Yuri Zheleznov. Russian footballer. Instance of human; country of citizenship Russia; date of birth 15 November 2002; place of birth Saransk; occupation association football player; member of sports team FC Ural Yekaterinburg. Described in 4 Wikimedia projects.');
  // without facts the shape is the one the Commons has always stored; a description ending in a full stop is not given two
  assertEquals(wikidataCandidates(e, ['Q107642388'], 1)[0].summary, 'Yuri Zheleznov: Russian footballer.');
  const e2 = { entities: { Q95: { labels: { en: { value: 'Google' } }, descriptions: { en: { value: 'a subsidiary of Alphabet Inc.' } }, sitelinks: { a: 1, b: 1, c: 1 } } } };
  assertEquals(wikidataCandidates(e2, ['Q95'], 1)[0].summary, 'Google: a subsidiary of Alphabet Inc.');
  // the facts sentence is prose to the quality gate: not a catalogue record, not a stub
  assertEquals(isCatalogueRecord(c.summary), false);
  assertEquals(isStub(c.title, c.summary, c.content), false);
  // the two extra calls are bounded like the first
  assert(wikidataClaimsUrl(['Q1', 'P31', 'Q2']).endsWith('ids=Q1|Q2&props=claims&format=json'));
  assert(wikidataLabelsUrl(['Q1']).includes('props=labels&languages=en|mul'));
  assertEquals(wikidataLabelsUrl(Array.from({ length: 80 }, (_, i) => `Q${i + 1}`)).split('|').length - 1, WIKIDATA_BATCH, '49 bars between 50 ids and one in en|mul');
});

Deno.test('wikidata: ranks, caps, times, quantities and unknown labels in the facts', () => {
  const item = (id: string) => ({ mainsnak: { snaktype: 'value', datavalue: { type: 'wikibase-entityid', value: { id } } }, rank: 'normal' });
  const labels = { Q1: 'one', Q2: 'two', Q3: 'three', Q4: 'four', Q5: 'five', Q11573: 'metre', Q712226: 'square kilometre' };
  // preferred statements win over normal ones; deprecated ones are never read; an unknown label is left out, never a bare id
  const claims = {
    P31: [item('Q1'), { ...item('Q2'), rank: 'preferred' }, { ...item('Q3'), rank: 'deprecated' }],
    P106: [item('Q1'), item('Q2'), item('Q3'), item('Q4'), item('Q5')],
    P17: [item('Q99999')],
    P1082: [{ mainsnak: { snaktype: 'value', datavalue: { type: 'quantity', value: { amount: '+12345', unit: '1' } } }, rank: 'normal', qualifiers: { P585: [{ snaktype: 'value', datavalue: { type: 'time', value: { time: '+2021-00-00T00:00:00Z', precision: 9 } } }] } }],
    P2046: [{ mainsnak: { snaktype: 'value', datavalue: { type: 'quantity', value: { amount: '+1234.5678', unit: 'http://www.wikidata.org/entity/Q712226' } } }, rank: 'normal' }],
    // a quantity whose unit label is unknown is left out (a bare "8,848.86" would mislead), and a somevalue snak is skipped
    P2044: [{ mainsnak: { snaktype: 'value', datavalue: { type: 'quantity', value: { amount: '+8848.86', unit: 'http://www.wikidata.org/entity/Q999001' } } }, rank: 'normal' }, { mainsnak: { snaktype: 'somevalue' }, rank: 'normal' }],
    P571: [{ mainsnak: { snaktype: 'value', datavalue: { type: 'time', value: { time: '-0044-03-15T00:00:00Z', precision: 11 } } }, rank: 'normal' }],
    P576: [{ mainsnak: { snaktype: 'value', datavalue: { type: 'time', value: { time: '+1800-00-00T00:00:00Z', precision: 7 } } }, rank: 'normal' }],
    P577: [{ mainsnak: { snaktype: 'value', datavalue: { type: 'time', value: { time: '+1990-00-00T00:00:00Z', precision: 8 } } }, rank: 'normal' }],
    P580: [{ mainsnak: { snaktype: 'value', datavalue: { type: 'time', value: { time: '+2015-06-00T00:00:00Z', precision: 10 } } }, rank: 'normal' }],
    P225: [{ mainsnak: { snaktype: 'value', datavalue: { type: 'string', value: 'Panthera leo' } }, rank: 'normal' }],
    P1448: [{ mainsnak: { snaktype: 'value', datavalue: { type: 'monolingualtext', value: { text: 'x', language: 'en' } } }, rank: 'normal' }],
  };
  assertEquals(wikidataFacts({ claims }, labels), [
    'instance of two',
    'taxon name Panthera leo',
    'population 12,345 in 2021',
    'area 1,234.57 square kilometre',
    `occupation ${['one', 'two', 'three'].slice(0, WIKIDATA_FACT_VALUES - 1).join(', ')} and ${['one', 'two', 'three'][WIKIDATA_FACT_VALUES - 1]}`,
    'inception 15 March 44 BCE',
    'dissolved 18th century',
    'publication date 1990s',
    'start time June 2015',
  ]);
  // the value ids follow the property order, include the unit, skip the deprecated statement and what is not an item
  assertEquals(wikidataValueIds({ entities: { Q9: { claims } } }, ['Q9']), ['Q2', 'Q99999', 'Q712226', 'Q999001', 'Q1', 'Q3']);
  // at most WIKIDATA_FACT_MAX properties
  const many: any = {};
  for (const [p] of [['P31'], ['P279'], ['P17'], ['P30'], ['P131'], ['P36'], ['P1376'], ['P206'], ['P27'], ['P19'], ['P20'], ['P106'], ['P39'], ['P69']]) many[p] = [item('Q1')];
  assertEquals(wikidataFacts({ claims: many }, labels).length, WIKIDATA_FACT_MAX);
  // no claims, no facts
  assertEquals(wikidataFacts({}, labels), []);
  assertEquals(wikidataFacts(undefined, labels), []);
});

Deno.test('wikidata: wbsearchentities ids keep items only (no lexemes or properties)', async () => {
  assertEquals(wikidataSearchIds(await json('wikidata.search.json')), ['Q11292', 'Q7343']);
});

Deno.test('wikidata: the random walk asks for a full batch of 50 and wbgetentities is capped at 50 Q ids', () => {
  assertEquals(WIKIDATA_BATCH, 50);
  assert(wikidataRandomUrl().includes('rnlimit=50'));
  assert(wikidataRandomUrl().includes('rnnamespace=0'));
  const ids = Array.from({ length: 70 }, (_, i) => `Q${i + 1}`);
  const u = new URL(wikidataEntitiesUrl(['L5', 'P31', ...ids]));
  const sent = u.searchParams.get('ids')!.split('|');
  assertEquals(sent.length, 50);
  assertEquals(sent[0], 'Q1', 'lexemes and properties are not sent');
  assertEquals(u.searchParams.get('props'), 'info|labels|descriptions|sitelinks');
});

/* ---------- archive_org ---------- */

Deno.test('archive_org: the search asks for texts with a description and an open licence URL outside the uploader shelves, most downloaded first, 50 rows a page whatever the budget', () => {
  const u = new URL(archiveSearchUrl(17));
  assertEquals(u.origin + u.pathname, 'https://archive.org/advancedsearch.php');
  const q = u.searchParams.get('q')!;
  assertEquals(q, ARCHIVE_QUERY);
  assert(q.startsWith('mediatype:texts AND description:* AND '), 'texts with a description, as before');
  assert(q.includes('licenseurl:(*publicdomain* OR *zero* OR *by*) AND NOT licenseurl:(*nc* OR *nd*)'), 'the open licences are asked for in the query (issue #50)');
  assert(!/licenseurl:\*[^ ]*\//.test(q), 'no wildcard with a slash in it: the Archive search answers those with a backend error');
  assert(q.includes('NOT collection:(opensource OR community OR opensource_media OR booksbylanguage OR folkscanomy OR newsstand OR magazine_rack OR fringe OR deemphasize OR reclaimtherecords OR genealogy OR yearbooks OR publicsafetycode)'), 'the uploader shelves, the Archive\'s own deemphasis marks, the genealogy indexes and the noncommercial standards mirror are left out');
  for (const c of ['booksbylanguage', 'folkscanomy', 'newsstand', 'magazine_rack', 'fringe', 'deemphasize', 'reclaimtherecords', 'genealogy', 'yearbooks']) assert(ARCHIVE_EXCLUDED_COLLECTIONS.includes(c), `${c}: 49 of the 70 atoms stored in the day after 2026-11-25 came from these shelves`);
  assertEquals(new Set(ARCHIVE_EXCLUDED_COLLECTIONS).size, ARCHIVE_EXCLUDED_COLLECTIONS.length, 'no shelf listed twice');
  assert(ARCHIVE_EXCLUDED_COLLECTIONS.every(c => /^[a-z_]+$/.test(c)), 'bare collection ids, nothing the query parser could read as syntax');
  assertEquals(u.searchParams.getAll('fl[]'), ['identifier', 'title', 'description', 'creator', 'date', 'licenseurl']);
  assertEquals(u.searchParams.getAll('sort[]'), ['downloads desc'], 'a random page out of 200 only ever sees the first 10,000 results, so they are the most downloaded');
  assertEquals(u.searchParams.get('rows'), '50', 'the window no longer follows the budget: n * 4 rows was 4 rows a run, a pool of 800 items the source had mostly stored (2026-12-04)');
  assertEquals(u.searchParams.get('page'), '17');
  assertEquals(u.searchParams.get('output'), 'json');
  assertEquals(new URL(archiveSearchUrl(3, 8)).searchParams.get('rows'), '8', 'a caller may ask for fewer rows');
});

Deno.test('archive_org: the random page stays inside the deep paging limit (page times rows at most 10,000, else the Archive answers 507 DEEP_PAGING)', () => {
  assertEquals(ARCHIVE_ROWS * ARCHIVE_PAGES, ARCHIVE_DEEP_PAGING_LIMIT, 'the whole window the search will page, and not a page more');
  assertEquals(archivePage(() => 0), 1);
  assertEquals(archivePage(() => 0.5), 101);
  assertEquals(archivePage(() => 0.999999), 200);
  assertEquals(archivePage(() => 1), 200, 'a random() of exactly 1 (impossible, but a fake can give it) is the last page, not 201');
  const seen = new Set<number>();
  let r = 0.0137;
  for (let i = 0; i < 2000; i++) { r = (r * 9301 + 49297) % 233280; const p = archivePage(() => r / 233280); assert(p >= 1 && p <= ARCHIVE_PAGES, `page ${p}`); seen.add(p); }
  assert(seen.size > 150, `the draw covers the window (${seen.size} distinct pages of 200)`);
});

Deno.test('archive_org: live advancedsearch docs without a licence URL are no longer atoms (the licence was a guess)', async () => {
  const r = await json('archive_org.json');
  assertEquals(archiveCandidates(r.response.docs), [], 'the 2026-10-26 page: two books under no stated licence and three one-word stubs');
});

Deno.test('archive_org: items are kept only under PDM, CC0, the old CC public domain dedication, CC BY or CC BY-SA, with the canonical licence name stored', async () => {
  const r = await json('archive_org.licensed.json');
  const out = archiveCandidates(r.response.docs);
  assertEquals(out.map(c => c.external_id), ['cu31924014580066', 'osf-io-registration-5xk2q', 'frenchcountrycoo00anon', 'open-textbook-intro-stats-2e', 'zine-local-history-walks']);
  assertEquals(out.map(c => c.licence), ['Public Domain Mark 1.0', 'CC0 1.0', 'Public domain (CC Public Domain Dedication)', 'CC BY 4.0', 'CC BY-SA 3.0']);
  assert(!out.some(c => /^See |as stated by the Archive/.test(c.licence!)), 'no licence line is a URL or a guess any more');
  const book = out[0];
  assertEquals(book.url, 'https://archive.org/details/cu31924014580066');
  assertEquals(book.title, 'The natural history of selborne');
  assertEquals(book.authors, ['White, Gilbert, 1720-1793']);
  assertEquals(book.published_at, '1900-01-01');
  assert(out[1].summary!.startsWith('Preregistration of a direct replication'), 'description array joined');
  assert(out[1].content!.endsWith('alongside the registration.'));
});

Deno.test('archive_org: HTML and entities cleaned, creator arrays kept, rows without identifier, title or licence dropped', async () => {
  const r = await json('archive_org.edge.json');
  const out = archiveCandidates(r.response.docs);
  assertEquals(out.length, 1);
  const c = out[0];
  assertEquals(c.url, 'https://archive.org/details/origintheoryofli00darw');
  assert(c.summary!.startsWith("First edition, London: John Murray, 1859. Darwin's account of descent with modification & natural selection"));
  assert(noHtml(c.summary));
  assertEquals(c.authors, ['Darwin, Charles, 1809-1882', 'Murray, John, 1808-1892, publisher']);
  assertEquals(c.published_at, undefined, 'a bare year is not a date');
  assertEquals(c.licence, 'Public Domain Mark 1.0');
  assert(!out.some(x => x.url.endsWith('/undefined')));
  assertEquals(archiveCandidates(null as unknown as any[]), []);
});

Deno.test('archive_org: the Indian High Court judgments mirror is skipped whatever its licence (scanned orders naming private people)', () => {
  const docs = [
    { identifier: 'india.highcourt.judgement.brhc010028812008', title: 'Patna High Court - BRHC010028812008 (2008-08-28)', licenseurl: 'http://creativecommons.org/licenses/by/4.0/',
      description: 'HIGH COURT OF JUDICATURE AT PATNA Cr.Misc. No.25012 of 2008 A. P. SINHA Versus THE STATE OF BIHAR ----------- 2 28.08.2008 Heard learned counsel for the petitioner and State. Mirrored from https://github.com/vanga/indian-high-court-judgments' },
    { identifier: 'open-textbook-intro-stats-2e', title: 'Introductory Statistics, 2nd edition', licenseurl: 'https://creativecommons.org/licenses/by/4.0/',
      description: 'An open textbook covering descriptive statistics, probability, sampling distributions, confidence intervals and hypothesis tests, with worked examples and exercises for a first course.' },
  ];
  assertEquals(archiveCandidates(docs).map(c => c.external_id), ['open-textbook-intro-stats-2e']);
});

/* ---------- arxiv ---------- */

Deno.test('arxiv feed: rss.arxiv.org entries give the same shape as the export API (id, url, revision, authors, DOI)', async () => {
  const out = arxivFeedCandidates(await text('arxiv.feed.xml'));
  assertEquals(out.map(c => c.external_id), ['2612.00061v1', '2612.00086v1', '2612.00291v1', '2612.00377v1', 'hep-th/9711200v3']);
  const [prov, names, cross, doi, old] = out;
  assertEquals(prov.url, 'https://arxiv.org/abs/2612.00061v1');
  assertEquals(prov.title, 'Provenance Laundering in AI-to-AI Information Circulation');
  assertEquals(prov.authors, ['Kazumasa Omote']);
  assertEquals(prov.published_at, '2026-12-02');
  assertEquals(prov.source_revision, 'v1');
  assertEquals(prov.announce, 'new');
  assertEquals(prov.licence, 'arXiv.org perpetual non-exclusive licence (abstract)');
  assert(prov.content!.startsWith('With the spread of generative AI'), 'the announce line is cut: ' + prov.content!.slice(0, 60));
  assert(!/Announce Type|^Abstract:/.test(prov.summary!), prov.summary!.slice(0, 60));
  assertEquals(names.authors, ['ZhiHong Liu', 'Shanhao Cao', 'Xiuli Ma', 'Minghao Huang', 'Shuyao Gao'], 'affiliations in brackets dropped before the comma split');
  assertEquals(cross.announce, 'cross');
  assertEquals(cross.authors, ['Mingsheng Cai', 'Joanna Cecilia da Silva Santos', 'Adriana Sejfia']);
  assertEquals(doi.doi, '10.1145/3861043.3861052', 'the capitalised arxiv:DOI tag is read');
  assertEquals(old.url, 'https://arxiv.org/abs/hep-th/9711200v3');
  assertEquals(old.source_revision, 'v3');
  assertEquals(old.announce, 'replace');
  assertEquals(old.authors, ['Juan M. Maldacena']);
  assert(old.content!.startsWith('We show that the large N limit'), 'delatex ran');
  assert(out.every(c => !/<|>/.test(c.title + c.content)), 'no markup');
});

Deno.test('arxiv feed: the stub entry is dropped and the feed URL encodes the category', async () => {
  const out = arxivFeedCandidates(await text('arxiv.feed.xml'));
  assert(!out.some(c => c.external_id === '2612.00999v1'), 'an abstract under 100 characters is a stub');
  assertEquals(arxivFeedUrl('cs.CR'), 'https://rss.arxiv.org/atom/cs.CR');
  assertEquals(arxivFeedUrl('physics.soc-ph'), 'https://rss.arxiv.org/atom/physics.soc-ph');
  assertEquals(arxivFeedCandidates(''), []);
  assertEquals(arxivFeedCandidates('<feed></feed>'), []);
});

Deno.test('arxiv oai: oaipmh.arxiv.org arXivRaw records give the same shape as the export API (id with the last version, url, revision, authors, DOI)', async () => {
  const out = arxivOaiCandidates(await text('arxiv.oai.xml'));
  assertEquals(out.map(c => c.external_id), ['1906.00573v10', '2103.11047v1', '2607.01705v2', '2612.05905v1', '2410.02075v1']);
  const [pav, michler, eccles, backhoff, mccann] = out;
  assertEquals(pav.url, 'https://arxiv.org/abs/1906.00573v10');
  assertEquals(pav.source_revision, 'v10', 'the last <version> is the revision, not the first');
  assertEquals(pav.published_at, '2019-06-03', 'the first version\'s date, as the API\'s <published>');
  assertEquals(pav.title, 'Conditional inference on the asset with maximum Sharpe ratio');
  assertEquals(pav.authors, ['Steven E. Pav']);
  assertEquals(pav.licence, 'arXiv.org perpetual non-exclusive licence (abstract)');
  assert(pav.content!.startsWith('We apply the procedure of Lee et al.'), pav.content!.slice(0, 60));
  assertEquals(pav.summary!.length <= 600, true);
  assertEquals(michler.doi, '10.1002/jaa2.9', 'the <doi> tag is read');
  assertEquals(michler.authors, ['Jeffrey D. Michler', 'Frederi G. Viens', 'Gerald E. Shively'], 'a comma-separated author line');
  assertEquals(eccles.authors, ['Dannin J. Eccles', 'Roger Lee'], 'an "A and B" author line');
  assertEquals(backhoff.authors, ['Julio Backhoff', 'Armand Ley', 'Clara Unterberger']);
  assertEquals(mccann.authors, ['Laura E. McCann', 'Jeffrey D. Michler', 'Maybin Mwangala', 'Osaretin Olurotimi', 'Natalia Estrada Carmona'], 'an author line joined with "and" throughout');
  assertEquals(mccann.doi, '10.1111/ajae.70026');
  assert(!out.some(c => c.external_id === '2612.99999v1'), 'an abstract under 100 characters is a stub');
  assert(out.every(c => !/<|>/.test(c.title + c.content)), 'no markup');
  assertEquals(arxivOaiCandidates(''), []);
  assertEquals(arxivOaiCandidates('<OAI-PMH><ListRecords></ListRecords></OAI-PMH>'), []);
});

Deno.test('arxiv oai: the URL names a small archive and a date three days back, so a weekend run still has an announcement day', () => {
  assertEquals(arxivOaiUrl('q-fin', '2026-12-02'), 'https://oaipmh.arxiv.org/oai?verb=ListRecords&metadataPrefix=arXivRaw&set=q-fin&from=2026-12-02');
  assertEquals(ARXIV_OAI_DAYS, 3);
  assertEquals(arxivOaiFrom(new Date('2026-12-05T10:03:00Z')), '2026-12-02', 'Saturday asks from Wednesday, so Thursday night\'s announcement is inside the window');
  assertEquals(arxivOaiFrom(new Date('2026-12-06T23:59:00Z')), '2026-12-03', 'Sunday night still reaches it');
  assertEquals(arxivOaiFrom(new Date('2026-01-01T00:30:00Z')), '2025-12-29', 'the subtraction crosses a year');
  assert(!ARXIV_OAI_SETS.includes('cs') && !ARXIV_OAI_SETS.includes('math') && !ARXIV_OAI_SETS.includes('physics'), 'the big archives (1,300 records and 4 MB a day for cs) stay out');
  assertEquals(arxivOaiSet(() => 0), ARXIV_OAI_SETS[0]);
  assertEquals(arxivOaiSet(() => 0.999999), ARXIV_OAI_SETS[ARXIV_OAI_SETS.length - 1]);
  assertEquals(arxivOaiSet(() => 1), ARXIV_OAI_SETS[ARXIV_OAI_SETS.length - 1], 'a draw of exactly 1 stays inside the list');
  for (const set of ARXIV_OAI_SETS) assert(/^[a-z-]+$/.test(set), set);
});

Deno.test('arxiv feed: a paper has the same external_id, url and revision from either route', async () => {
  const api = arxivCandidates(await text('arxiv.edge.xml')).find(c => c.external_id === 'hep-th/9711200v3')!;
  const feed = arxivFeedCandidates(await text('arxiv.feed.xml')).find(c => c.external_id === 'hep-th/9711200v3')!;
  assertEquals(feed.url, api.url);
  assertEquals(feed.source_revision, api.source_revision);
  assertEquals(feed.title, api.title);
  assertEquals(feed.licence, api.licence);
});

Deno.test('arxiv: live Atom entries keep version, DOI, all listed authors and decoded entities', async () => {
  const out = arxivCandidates(await text('arxiv.xml'));
  assertEquals(out.map(c => c.external_id), ['1706.03762v7', '1207.7214v2']);
  const [attn, higgs] = out;
  assertEquals(attn.url, 'https://arxiv.org/abs/1706.03762v7');
  assertEquals(attn.title, 'Attention Is All You Need');
  assertEquals(attn.authors, ['Ashish Vaswani', 'Noam Shazeer', 'Niki Parmar']);
  assertEquals(attn.published_at, '2017-06-12');
  assertEquals(attn.source_revision, 'v7');
  assertEquals(attn.doi, undefined);
  assertEquals(higgs.doi, '10.1016/j.physletb.2012.08.020');
  assertEquals(higgs.source_revision, 'v2');
  assert(higgs.content!.includes('H->ZZ^(*)->llll'), '&gt; decoded');
  assert(noHtml(higgs.content));
});

Deno.test('arxiv: live LaTeX in titles and abstracts becomes readable text', async () => {
  const out = arxivCandidates(await text('arxiv.latex.xml'));
  assertEquals(out.length, 3);
  const [tail, kl, stack] = out;
  // \ll spelt and spaced since 18 December 2026; it fused with its neighbours before ("n^-1/2ll pll1").
  assert(tail.content!.startsWith('Let T_n be the number of triangles in the Erdős-Rényi random graph G(n,p) with n^-1/2 << p << 1 and fix η in(0,1)'), tail.content!.slice(0, 120));
  assert(tail.content!.includes('η_*=0.009217...'));
  assertEquals(kl.title, 'Kazhdan-Lusztig Polynomials for permutations with P_id,w(1)=3 and Irreducible Singular Locus');
  assert(kl.content!.includes('positions a<b<c<d'), '&lt; decoded after delatex');
  assert(!/[$\\]/.test(kl.title + kl.content), 'no dollar signs or backslashes left');
  assert(stack.content!.includes('length n + 1'));
});

Deno.test('arxiv: old-style ids, multi-line titles, stubs, missing ids and missing versions', async () => {
  const out = arxivCandidates(await text('arxiv.edge.xml'));
  assertEquals(out.map(c => c.external_id), ['hep-th/9711200v3', '2601.00077']);
  const [old, nov] = out;
  assertEquals(old.url, 'https://arxiv.org/abs/hep-th/9711200v3');
  assertEquals(old.title, 'The Large N Limit of Superconformal Field Theories and Supergravity');
  assertEquals(old.doi, '10.4310/atmp.1998.v2.n2.a1');
  assertEquals(old.source_revision, 'v3');
  assert(old.content!.startsWith('We show that the large N limit'));
  assertEquals(nov.source_revision, undefined);
  assertEquals(nov.doi, undefined);
  assertEquals(nov.title, 'A O(sqrt(n)) bound with no version suffix');
  assertEquals(nov.content, 'We prove that the error is at most 10^-3 when alpha <= 1/2, improving the previous O(n) bound; the constant is explicit and the proof is short & elementary.');
  assertEquals(nov.authors, ['B. Author', 'C. Author']);
});

/* ---------- gutenberg ---------- */

Deno.test('gutenberg: gutendex books with a summary or subjects are kept, others dropped', async () => {
  const r = await json('gutenberg.json');
  const out = gutenbergCandidates(r.results);
  assertEquals(out.map(c => c.external_id), ['84', '2701']);
  const [frank, moby] = out;
  assertEquals(frank.url, 'https://www.gutenberg.org/ebooks/84');
  assertEquals(frank.authors, ['Shelley, Mary Wollstonecraft']);
  assert(frank.summary!.includes('dead matter & then abandons it'), 'entity decoded');
  assertEquals(frank.licence, 'Public domain');
  assertEquals(frank.published_at, undefined);
  assertEquals(moby.summary, 'Moby Dick; Or, The Whale. Subjects: Adventure stories; Ahab, Captain (Fictitious character) -- Fiction; Mentally ill -- Fiction; Sea stories; Whales -- Fiction; Whaling -- Fiction');
  assert(moby.content!.endsWith('Whaling ships -- Fiction'), 'content lists every subject');
  assertEquals(gutenbergCandidates(undefined as unknown as any[]), []);
});

Deno.test('gutenberg: the RDF route moves to the next base only when no record answered from the one before', async () => {
  const record = await text('gutenberg.rdf.xml');
  const asked: string[] = [];
  const fail = (why: string) => (url: string) => { asked.push(url); return Promise.reject(new Error(why)); };
  const serve = (url: string) => { asked.push(url); return Promise.resolve(/pg1342\.rdf$/.test(url) ? record : '<html><head><title>404 Not Found</title></head></html>'); };
  const bases = ['https://www.gutenberg.org', 'https://gutenberg.pglaf.org'];
  // Both bases dead (503 maintenance page, timeouts): null, every id asked of every base, so gutendex takes over.
  assertEquals(await gutenbergRdfDiscover([1342, 2001], fail('503 https://www.gutenberg.org/cache/epub/1342/pg1342.rdf'), bases), null);
  assertEquals(asked.length, 4);
  assertEquals(asked.slice(0, 2).every((u) => u.startsWith('https://www.gutenberg.org/')), true, 'the primary is asked first');
  assertEquals(asked.slice(2).every((u) => u.startsWith('https://gutenberg.pglaf.org/')), true, 'then the mirror');
  // Primary down, mirror up: the mirror's candidates, and the mirror is named.
  asked.length = 0;
  const viaMirror = await gutenbergRdfDiscover([1342, 2001], (url) => (url.includes('pglaf') ? serve(url) : fail('503')(url)), bases);
  assertEquals(viaMirror?.base, 'https://gutenberg.pglaf.org');
  assertEquals(viaMirror?.answered, 2, 'the 404 page answered too; it is a record that gives no candidate, not a failed read');
  assertEquals(viaMirror?.candidates.map((c) => c.external_id), ['1342']);
  assertEquals(asked.length, 4);
  // Primary up but every record a 404 (numbers past the newest release): that still counts as answered, the mirror is not asked.
  asked.length = 0;
  const onlyMisses = await gutenbergRdfDiscover([80005, 80006], serve, bases);
  assertEquals(onlyMisses, { base: 'https://www.gutenberg.org', answered: 2, candidates: [] });
  assertEquals(asked.length, 2, 'no second base asked');
  // Primary up: the mirror is never touched.
  asked.length = 0;
  const viaPrimary = await gutenbergRdfDiscover([1342], serve, bases);
  assertEquals(viaPrimary?.base, 'https://www.gutenberg.org');
  assertEquals(viaPrimary?.candidates[0].url, 'https://www.gutenberg.org/ebooks/1342', 'the atom URL is the catalogue page whichever base served the record');
  assertEquals(asked, ['https://www.gutenberg.org/cache/epub/1342/pg1342.rdf']);
  assertEquals(await gutenbergRdfDiscover([], serve, bases), null, 'nothing asked for, nothing answered');
});

Deno.test('gutenberg: a live RDF record maps to the same candidate shape as gutendex, with its language', async () => {
  const c = gutenbergRdfCandidate(await text('gutenberg.rdf.xml'), 1342)!;
  assert(c, 'Pride and Prejudice is public domain text');
  assertEquals(c.external_id, '1342');
  assertEquals(c.url, 'https://www.gutenberg.org/ebooks/1342');
  assertEquals(c.title, 'Pride and Prejudice');
  assertEquals(c.authors, ['Austen, Jane']);
  assert(c.summary!.startsWith('"Pride and Prejudice" by Jane Austen is a novel published in 1813.'), 'marc520 is the summary');
  assert(c.content!.includes(' Subjects: England -- Fiction; Young women -- Fiction; Love stories;'), 'LCSH headings, in order, as content');
  assert(!c.content!.includes('PR'), 'the LCC class code is not a subject');
  assertEquals(c.licence, 'Public domain');
  assertEquals(c.lang, 'en');
  assertEquals(c.published_at, undefined);
  assert(noHtml(c.summary) && noHtml(c.content) && noHtml(c.title));
  // The same book through gutendex hashes the same: title, summary and content are built by one function.
  const viaGutendex = gutenbergCandidates([{ id: 1342, title: 'Pride and Prejudice', authors: [{ name: 'Austen, Jane' }], summaries: [c.summary], subjects: ['England -- Fiction', 'Young women -- Fiction', 'Love stories', 'Sisters -- Fiction', 'Domestic fiction', 'Courtship -- Fiction', 'Social classes -- Fiction'] }])[0];
  assertEquals(viaGutendex.title + viaGutendex.summary + viaGutendex.content, c.title + c.summary + c.content);
});

Deno.test('gutenberg: a live RDF title with a carriage return and a subtitle reads as one line', async () => {
  const c = gutenbergRdfCandidate(await text('gutenberg.rdf.title.xml'), 30000)!;
  assertEquals(c.title, 'The Bird Book Illustrating in natural colors more than seven hundred North American birds; also several hundred photographs of their nests and eggs.');
  assertEquals(c.authors, ['Reed, Chester A. (Chester Albert)']);
  assert(c.content!.endsWith(' Subjects: Birds -- North America'));
});

Deno.test('gutenberg: an RDF record for a sound recording, a copyrighted item, a missing record or no record gives nothing', async () => {
  assertEquals(gutenbergRdfCandidate(await text('gutenberg.rdf.sound.xml'), 20000), null, 'dcterms:type Sound');
  assertEquals(gutenbergRdfCandidate(await text('gutenberg.rdf.edge.xml'), 90001), null, 'rights line is not "Public domain in the USA."');
  assertEquals(gutenbergRdfCandidate('<html><head><title>404 Not Found</title></head></html>', 70001), null);
  assertEquals(gutenbergRdfCandidate('', 1), null);
  // Public domain, a text, but with neither a summary nor a Library of Congress heading: nothing to store.
  const bare = (await text('gutenberg.rdf.xml')).replace(/<pgterms:marc520>[\s\S]*?<\/pgterms:marc520>/, '').replace(/http:\/\/purl.org\/dc\/terms\/LCSH/g, 'http://purl.org/dc/terms/LCC');
  assertEquals(gutenbergRdfCandidate(bare, 1342), null);
  // Without a summary the subjects stand in for it, as with gutendex.
  const subjectsOnly = (await text('gutenberg.rdf.xml')).replace(/<pgterms:marc520>[\s\S]*?<\/pgterms:marc520>/, '');
  assertEquals(gutenbergRdfCandidate(subjectsOnly, 1342)!.summary, 'Pride and Prejudice. Subjects: England -- Fiction; Young women -- Fiction; Love stories; Sisters -- Fiction; Domestic fiction; Courtship -- Fiction');
});

/* ---------- pubmed ---------- */

Deno.test('pubmed: live efetch records keep PMID, own DOI, structured abstracts and inline markup removed', async () => {
  const out = pubmedCandidates(await text('pubmed.efetch.xml'));
  assertEquals(out.map(c => c.pmid), ['31452104', '32015507', '33301246']);
  const [docking, bat, vaccine] = out;
  assertEquals(docking.url, 'https://pubmed.ncbi.nlm.nih.gov/31452104/');
  assertEquals(docking.doi, '10.1007/978-1-4939-9752-7_10');
  assertEquals(docking.authors, ['Gabriela Bitencourt-Ferreira', 'Walter Filgueira de Azevedo']);
  assertEquals(docking.published_at, '2019-01-01');
  assertEquals(bat.doi, '10.1038/s41586-020-2012-7', 'own DOI, not the bioRxiv DOI in the references');
  assert(noHtml(bat.content), 'the <sup> tags in the abstract are gone');
  assertEquals(vaccine.doi, '10.1056/nejmoa2034577', 'own DOI, not the cited NEJMoa2027906');
  assertEquals(vaccine.authors, ['Fernando P Polack', 'Stephen J Thomas', 'Nicholas Kitchin'], 'the collective author is not a person');
  assert(vaccine.content!.startsWith('Severe acute respiratory syndrome coronavirus 2'), vaccine.content!.slice(0, 80));
  assert(vaccine.content!.length > 1000, 'all four labelled sections joined');
});

Deno.test('pubmed: no own DOI means none (not a reference DOI); an author without ForeName keeps their name', async () => {
  const out = pubmedCandidates(await text('pubmed.edge.xml'));
  assertEquals(out.length, 1, 'the letter without an abstract is dropped');
  const c = out[0];
  assertEquals(c.doi, undefined);
  assertEquals(c.authors, ['Tran', 'Ada Okafor']);
  assertEquals(c.title, 'Handwashing and diarrhoeal disease in day-care centres: a cluster randomised trial.');
  assert(c.content!.includes('0.60 to 0.94; p<0.05'), c.content);
  assertEquals(c.published_at, '1998-01-01');
});

Deno.test('pubmed: a translation or a plain-language summary after the abstract is not part of it; a record with only the publisher\'s abstract keeps one', () => {
  const abs = 'Pertussis, caused by Bordetella pertussis, remains a global public health problem despite the development and availability of vaccination programs widely implemented in childhood populations. In recent decades, a shift in the epidemiological pattern of the disease has been observed.';
  const spa = 'La tos ferina, causada por Bordetella pertussis, sigue siendo un problema de salud p\u00fablica mundial a pesar del desarrollo y la disponibilidad de programas de vacunaci\u00f3n ampliamente implementados en la poblaci\u00f3n infantil.';
  const record = (body: string) => `<PubmedArticleSet><PubmedArticle><MedlineCitation><PMID Version="1">43147844</PMID><Article><ArticleTitle>[Whooping cough: the importance of adults and prevention].</ArticleTitle>${body}<Language>spa</Language></Article></MedlineCitation></PubmedArticle></PubmedArticleSet>`;
  // the publisher's Spanish translation stood after </Abstract> (PMID 43147844, stored 1 January 2027 with both)
  const translated = record(`<Abstract><AbstractText>${abs}</AbstractText></Abstract><OtherAbstract Type="Publisher" Language="spa"><AbstractText>${spa}</AbstractText></OtherAbstract>`);
  assertEquals(pubmedCandidates(translated)[0].content, abs);
  assertEquals(pubmedCandidates(translated)[0].summary, abs);
  // a plain-language summary in English is the same findings told again
  const plain = record(`<Abstract><AbstractText Label="BACKGROUND">${abs}</AbstractText><AbstractText Label="METHODS">We searched three databases for trials of adult vaccination.</AbstractText></Abstract><OtherAbstract Type="plain-language-summary" Language="eng"><AbstractText>Whooping cough is still common, and adults now catch it more often than they used to.</AbstractText></OtherAbstract>`);
  assertEquals(pubmedCandidates(plain)[0].content, abs + ' We searched three databases for trials of adult vaccination.', 'the labelled parts of the one <Abstract> are joined');
  // a record PubMed has not translated has no <Abstract>, only the publisher's: that one is the abstract, once
  const publisherOnly = record(`<OtherAbstract Type="Publisher" Language="por"><AbstractText Label="OBJETIVO:">${spa}</AbstractText></OtherAbstract><OtherAbstract Type="Publisher" Language="spa"><AbstractText Label="OBJETIVO">${spa} Segunda.</AbstractText></OtherAbstract>`);
  assertEquals(pubmedCandidates(publisherOnly)[0].content, spa);
  assertEquals(pubmedAbstract('<Article><ArticleTitle>Letter</ArticleTitle></Article>'), '');
});

Deno.test('pubmed: live esearch JSON gives the id list', async () => {
  assertEquals(pubmedSearchIds(await json('pubmed.esearch.json')), ['42927558', '42926947', '42923753']);
});

/* ---------- wikinews ---------- */

Deno.test('wikinews: a live random page keeps the dateline as its date and drops it from the body', async () => {
  const out = wikinewsCandidates(await json('wikinews.json'), 5);
  assertEquals(out.length, 1);
  const c = out[0];
  assertEquals(c.external_id, '126663');
  assertEquals(c.url, 'https://en.wikinews.org/wiki/Malawian_president_inaugurated_after_reelection');
  assertEquals(c.published_at, '2009-05-23');
  assert(c.content!.startsWith('Bingu wa Mutharika, the president of the African country of Malawi'), c.content!.slice(0, 80));
  assertEquals(c.source_revision, '4821552');
  assertEquals(c.licence, 'CC BY 2.5');
});

Deno.test('wikinews: no dateline falls back to touched, no fullurl builds one, project pages and stubs are skipped', async () => {
  const r = await json('wikinews.edge.json');
  const out = wikinewsCandidates(r, 5);
  assertEquals(out.map(c => c.external_id), ['2001', '2004']);
  assertEquals(out[0].published_at, '2026-07-14');
  assertEquals(out[0].url, 'https://en.wikinews.org/wiki/Solar_eclipse_seen_across_the_Pacific');
  assertEquals(out[1].published_at, '2026-05-01', 'an unknown month is not a date');
  assertEquals(wikinewsCandidates(r, 1).length, 1);
  assertEquals(wikinewsCandidates({}, 5), []);
});

Deno.test('wikinews: crosswords, digests and notes subpages are not articles; a brief is', () => {
  const page = (pageid: number, title: string) => ({ pageid, ns: 0, title, extract: 'Monday, February 22, 2005 Feel free to use the Wikimedia sites to solve our Wikinews crossword. Please do not fill it out online as it would spoil it for other people; print it out and fill it in at your own leisure! It is long enough to pass the length rule, which is the point of this fixture.', touched: '2005-02-22T00:00:00Z', lastrevid: 1 });
  const r = { query: { pages: { 1: page(1, 'Crosswords/2005/February/22'), 2: page(2, 'Digest/22November2004'), 3: page(3, 'Florida Governor Jeb Bush gives speech on Hurricane Wilma/Notes'), 4: page(4, 'Plane carrying 160 crashes in Venezuela/Brief'), 5: page(5, 'Notes on a scandal reviewed') } } };
  assertEquals(wikinewsCandidates(r, 10).map(c => c.external_id), ['4', '5']);
  for (const t of ['Crosswords/2005/April/2', 'Digest/1December2004', 'Any article/Notes']) assert(WIKINEWS_NOT_AN_ARTICLE_RE.test(t), t);
  for (const t of ['Crosswords in the age of apps', 'Digest of the week', 'Notes/Any article', 'Plane carrying 160 crashes in Venezuela/Brief']) assert(!WIKINEWS_NOT_AN_ARTICLE_RE.test(t), t);
});

Deno.test('wikinewsDate: weekday optional, single-digit days padded, unknown months and late datelines ignored', () => {
  assertEquals(wikinewsDate('Saturday, May 23, 2009\n \nBingu wa Mutharika'), '2009-05-23');
  assertEquals(wikinewsDate('July 4, 1976 Celebrations'), '1976-07-04');
  assertEquals(wikinewsDate('Smarch 13, 2026 A month that does not exist.'), undefined);
  assertEquals(wikinewsDate('x'.repeat(130) + ' May 23, 2009'), undefined);
  assertEquals(wikinewsDate(''), undefined);
});

/* ---------- openalex ---------- */

Deno.test('openalex: works with abstracts kept; http landing pages fall back to the DOI; no DOI uses OpenAlex', async () => {
  const r = await json('openalex.json');
  const out = openalexCandidates(r.results, 10);
  assertEquals(out.map(c => c.external_id), ['W2741809807', 'W2100000002', 'W2100000003']);
  const [oa, http, nodoi] = out;
  assertEquals(oa.url, 'https://doi.org/10.7717/peerj.4375');
  assertEquals(oa.doi, '10.7717/peerj.4375');
  assertEquals(oa.authors, ['Heather Piwowar', 'Jason Priem'], 'an authorship with no name is dropped');
  assertEquals(oa.published_at, '2018-02-13');
  assertEquals(oa.licence, 'CC0 1.0 (metadata); abstract as published (CC-BY)');
  assert(oa.content!.startsWith('Despite growing interest in Open Access (OA) to scholarly literature,'));
  assert(oa.content!.endsWith('is OA & growing. Published in PeerJ.'));
  assertEquals(http.url, 'https://doi.org/10.1000/http.landing.42');
  assertEquals(http.title, 'A work whose landing page is plain http');
  assertEquals(http.published_at, undefined, 'a year-month date is not kept');
  assertEquals(http.licence, 'CC0 1.0 (metadata); abstract as published', 'oa_status green is not a licence');
  assertEquals(nodoi.url, 'https://openalex.org/W2100000003');
  assertEquals(nodoi.doi, undefined);
  assertEquals(openalexCandidates(r.results, 2).length, 2);
});

Deno.test('openalexAbstract: a physics abstract\'s LaTeX and a written-out line break become readable text', () => {
  // The shapes the live Commons held on 18 December 2026 (10 openalex atoms with LaTeX, 3 with "\\n" line breaks).
  const words = 'the high-energy $\\ensuremath{\\pi}\\ensuremath{\\pi}$ scattering amplitude of $p$-type $\\mathrm{HgTe}\\ensuremath{-}{\\mathrm{Hg}}_{1\\ensuremath{-}x}$ films, parts of \\nthe organisation, such as the British \\nGeological Survey, have a much longer history than the council that now runs them'.split(' ');
  const inv: Record<string, number[]> = {};
  words.forEach((w, i) => { (inv[w] ||= []).push(i); });
  assertEquals(openalexAbstract(inv), 'the high-energy pi pi scattering amplitude of p-type HgTe-Hg_1-x films, parts of the organisation, such as the British Geological Survey, have a much longer history than the council that now runs them');
  const [c] = openalexCandidates([{ id: 'https://openalex.org/W1', title: 'The $\\mathrm{HgTe}$ Hall mobility', abstract_inverted_index: inv, primary_location: { landing_page_url: 'https://example.org/p' } }], 1);
  assertEquals(c.title, 'The HgTe Hall mobility');
});

Deno.test('openalexCandidates: the abstract loses its heading, and a rights notice in place of an abstract is refused', () => {
  const inv = (text: string) => { const inv: Record<string, number[]> = {}; text.split(' ').forEach((w, i) => { (inv[w] ||= []).push(i); }); return inv; };
  const work = (id: string, text: string) => ({ id: `https://openalex.org/${id}`, title: 'A paper', abstract_inverted_index: inv(text), primary_location: { landing_page_url: 'https://example.org/p', source: { display_name: 'French digital mathematics library (Numdam)' } } });
  const out = openalexCandidates([
    work('W1', 'Abstract The focal ratio degradation of optical fibers is a major source of light loss in fibre-fed spectrographs, and it grows with the stress the fibre is under.'),
    work('W2', "L'accès aux archives de la revue « Rendiconti del Seminario Matematico della Università di Padova » (http://rendiconti.math.unipd.it/)implique l'accord avec les conditions générales d'utilisation (http://www.numdam.org/conditions).Toute utilisation commerciale ou impression systématique est constitutive d'une infraction pénale. Toute copie ou impression de ce fichier doit contenir la présente mention de copyright."),
  ], 10);
  assertEquals(out.length, 1);
  assertEquals(out[0].summary, 'The focal ratio degradation of optical fibers is a major source of light loss in fibre-fed spectrographs, and it grows with the stress the fibre is under.');
  assert(out[0].content!.startsWith('The focal ratio'));
});

Deno.test('openalexAbstract: gaps and empty input', () => {
  assertEquals(openalexAbstract({ b: [2], a: [0] }), 'a b');
  assertEquals(openalexAbstract({ a: [0], c: [] }), 'a');
  assertEquals(openalexAbstract(null), '');
  assertEquals(openalexAbstract('text'), '');
});

/* ---------- data_gov ---------- */

Deno.test('data_gov: a live v4 response; the CC BY state dataset is kept, the unlicensed state dataset dropped', async () => {
  const out = dataGovCandidates(await json('data_gov.json'), 5);
  assertEquals(out.length, 1);
  const c = out[0];
  assertEquals(c.url, 'https://catalog.data.gov/dataset/drinking-water-public-water-system-annually-reported-water-production-and-delive-2013-2022');
  assertEquals(c.licence, 'CC BY');
  assertEquals(c.external_id, 'f4d572d2-252b-4019-8820-e0782f132508');
  assertEquals(c.authors, ['California State Water Resources Control Board']);
  assertEquals(c.published_at, '2024-05-23');
  assert(c.content!.includes('Keywords: Drinking Water;'));
});

/* ---------- bareDoi and searchUrl ---------- */

Deno.test('bareDoi: prefixes, trailing punctuation, upper case and non-DOIs', () => {
  assertEquals(bareDoi('https://dx.doi.org/10.1016/J.PHYSLETB.2012.08.020'), '10.1016/j.physletb.2012.08.020');
  assertEquals(bareDoi('(doi: 10.1000/xyz123);'), '10.1000/xyz123');
  assertEquals(bareDoi('10.1101/2020.02.07.937862v1'), '10.1101/2020.02.07.937862v1');
  assertEquals(bareDoi('10.12/abc'), undefined, 'registrant code needs at least four digits');
  assertEquals(bareDoi(''), undefined);
  assertEquals(bareDoi(undefined), undefined);
});

Deno.test('searchUrl: the exact URL for every searchable source', () => {
  assertEquals(searchUrl('wikipedia_es', 'arrecife coral', 3), 'https://es.wikipedia.org/w/api.php?action=query&list=search&srsearch=arrecife%20coral&srlimit=3&format=json');
  assertEquals(searchUrl('wikidata', 'coral reef', 3), 'https://www.wikidata.org/w/api.php?action=wbsearchentities&search=coral%20reef&language=en&limit=3&format=json');
  assertEquals(searchUrl('wikinews', 'coral reef', 3), 'https://en.wikinews.org/w/api.php?action=query&generator=search&gsrsearch=coral%20reef&gsrnamespace=0&gsrlimit=3&prop=extracts|info&exintro=1&explaintext=1&exlimit=3&inprop=url&format=json');
  assertEquals(searchUrl('openalex', 'coral reef', 3), 'https://api.openalex.org/works?search=coral%20reef&filter=has_abstract:true,is_retracted:false&per-page=3&select=id,doi,title,abstract_inverted_index,authorships,publication_date,primary_location,is_retracted,open_access&mailto=hello@heliusnetwork.com');
  assertEquals(searchUrl('pubmed', 'coral reef', 4), 'https://eutils.ncbi.nlm.nih.gov/entrez/eutils/esearch.fcgi?db=pubmed&term=coral+AND+reef&retmax=4&sort=relevance&retmode=json');
});

Deno.test('searchUrl: words are encoded and collapsed; sources without search get null', () => {
  assertEquals(searchUrl('wikipedia', '  coral   reef  ', 2), 'https://en.wikipedia.org/w/api.php?action=query&list=search&srsearch=coral%20reef&srlimit=2&format=json');
  assertEquals(searchUrl('arxiv', 'c++ & rust', 1), 'https://export.arxiv.org/api/query?search_query=all:c%2B%2B+AND+all:%26+AND+all:rust&max_results=1');
  assertEquals(searchUrl('pubmed', 'covid#19', 1), 'https://eutils.ncbi.nlm.nih.gov/entrez/eutils/esearch.fcgi?db=pubmed&term=covid%2319&retmax=1&sort=relevance&retmode=json');
  for (const slug of ['archive_org', 'gutenberg', 'data_gov', 'crossref_retractions', 'unknown']) assertEquals(searchUrl(slug, 'coral reef', 3), null, slug);
  assertEquals(searchUrl('openalex', '', 3), null);
});

Deno.test('archive_org: the credit to whoever scanned the item is cut from the stored description, and the summary is taken from what is left', () => {
  const extract = '"Literally translated, the phrase Viet Cong (VC) means Vietnamese Communist, and those who are Viet Cong employ the whole Communist arsenal of deceit and violence."';
  const docs = [
    { identifier: 'PAM360-518', title: 'PAM 360-518 Know Your Enemy - The Viet Cong', licenseurl: 'http://creativecommons.org/publicdomain/mark/1.0/',
      description: 'PAM 360-518 Know Your Enemy - The Viet Cong 1966-03-08 ' + extract + ' Digitized by the Combined Arms Research Library Digital Library, US Army Combined Arms Center. http://cgsc.cdmhost.com/cdm/' },
    { identifier: 'ccr-vol-30', title: 'California Code of Regulations, (Vol. 30), Title 22, Social Security (Part 3)', licenseurl: 'http://creativecommons.org/publicdomain/zero/1.0/',
      description: 'California Code of Regulations, (Vol. 30), Title 22, Social Security (Part 3) Uploaded by Public.Resource.Org. Please see our page on the California Building Standards Commission for more information on these documents.' },
  ];
  const out = archiveCandidates(docs);
  assertEquals(out.length, 2);
  assertEquals(out[0].content, 'PAM 360-518 Know Your Enemy - The Viet Cong 1966-03-08 ' + extract);
  assertEquals(out[0].summary, out[0].content);
  assert(!isStub(out[0].title, out[0].summary, out[0].content), 'the extract is a description');
  assertEquals(out[1].content, 'California Code of Regulations, (Vol. 30), Title 22, Social Security (Part 3) Uploaded by Public.Resource.Org.', 'the pointer sentence goes; the credit after the title is mid-sentence and is read by the stub gate');
  assert(isStub(out[1].title, out[1].summary, out[1].content), 'only the title and the uploader are left, so the ingest gate refuses it');
});

Deno.test('archive_org: a table of contents pasted into the description is cut off, and the summary is taken from what is left', () => {
  const docs = [
    { identifier: 'Draftsman210473', title: 'Draftsman 2, NAVPERS 10473', licenseurl: 'http://creativecommons.org/publicdomain/mark/1.0/',
      description: 'This manual was written for men in the Navy and Naval Reserve who are studying for advancement to Draftsman 2. The qualifications for advancement are listed in appendix II. How you fit in 1 Instruments and equipment 9 Pictorial drawings 30 Mathematics 56 Machine parts 99 Development of surfaces 138 Aeronautical drafting 199 Index 573' },
    { identifier: 'FM30-102', title: 'FM 30-102 Opposing Forces: Europe', licenseurl: 'http://creativecommons.org/publicdomain/mark/1.0/',
      description: 'FM 30-102 Opposing Forces: Europe . 1977-11-18 Introduction i Chapter 1 Personnel and Weapons 1-1 Chapter 2 Basic Tactical Doctrine 2-1 Chapter 3 The Motorized Rifle Company 3-1 Chapter 4 The Tank Company 4-1 Chapter 5 The Motorized Rifle Battalion 5-1 Digitized by Google Books.' },
  ];
  const out = archiveCandidates(docs);
  assertEquals(out.length, 2, 'the 100-character floor is read on the description as given; the stub gate decides later');
  assertEquals(out[0].content, 'This manual was written for men in the Navy and Naval Reserve who are studying for advancement to Draftsman 2. The qualifications for advancement are listed in appendix II.');
  assertEquals(out[0].summary, out[0].content);
  assertEquals(out[1].content, 'FM 30-102 Opposing Forces: Europe . 1977-11-18');
  assert(isStub(out[1].title, out[1].summary, out[1].content), 'only the title and the date are left, so the ingest gate refuses it');
});
