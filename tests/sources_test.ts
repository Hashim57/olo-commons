// deno test tests/
import { assert, assertEquals } from './_assert.ts';
import { ARXIV_GAP_MS, DEFAULT_TIMEOUT_MS, GUTENBERG_MAX_ID, GUTENBERG_RDF_BASE, GUTENBERG_RDF_BASES, GUTENBERG_RDF_DRAWS, GUTENBERG_RDF_TIMEOUT_MS, GUTENDEX_PAGES, GUTENDEX_TRIES, GUTENDEX_TRY_TIMEOUT_MS, SLOW_TIMEOUT_MS, archiveCandidates, arxivCandidates, fetchTimeoutMs, gutenbergCandidates, gutenbergRdfIds, gutenbergRdfUrl, gutendexPages, marcTitle, pubmedCandidates, pubmedSearchIds, searchUrl, wikiCandidate, wikidataCandidates, wikidataHousekeeping, wikidataSearchIds, wikiSearchTitles, waitBefore } from '../functions/olo-ingest/sources.ts';

const EXTRACT = 'Project Gutenberg is a volunteer effort to digitize and archive cultural works, as well as to encourage the creation and distribution of eBooks. It was founded in 1971 by American writer Michael S. Hart and is the oldest digital library.';

Deno.test('wikiCandidate maps a standard summary and rejects stubs and disambiguations', () => {
  const c = wikiCandidate({ type: 'standard', pageid: 23301, title: 'Project Gutenberg', description: 'Digital library', extract: EXTRACT, timestamp: '2026-10-01T12:00:00Z', content_urls: { desktop: { page: 'https://en.wikipedia.org/wiki/Project_Gutenberg' } } }, 'en')!;
  assertEquals(c.external_id, '23301');
  assertEquals(c.url, 'https://en.wikipedia.org/wiki/Project_Gutenberg');
  assert(c.summary!.startsWith('Digital library. Project Gutenberg'));
  assertEquals(c.published_at, '2026-10-01');
  assertEquals(c.licence, 'CC BY-SA 4.0');
  assertEquals(c.lang, 'en');
  assertEquals(wikiCandidate({ type: 'disambiguation', extract: EXTRACT }, 'en'), null);
  assertEquals(wikiCandidate({ type: 'standard', extract: 'too short' }, 'en'), null);
  assertEquals(wikiCandidate(null, 'en'), null);
  assertEquals(wikiCandidate({ type: 'standard', pageid: 1, title: 'A B', extract: EXTRACT }, 'es')!.url, 'https://es.wikipedia.org/wiki/A%20B');
});

Deno.test('wikiSearchTitles and wikidataSearchIds read search responses defensively', () => {
  assertEquals(wikiSearchTitles({ query: { search: [{ title: 'Coral reef' }, { title: '' }, {}] } }), ['Coral reef']);
  assertEquals(wikiSearchTitles(null), []);
  assertEquals(wikidataSearchIds({ search: [{ id: 'Q42' }, { id: 'P31' }, { id: 'Q1' }] }), ['Q42', 'Q1']);
  assertEquals(wikidataSearchIds({}), []);
});

Deno.test('wikidataCandidates keeps labelled, described, notable entities in id order up to n', () => {
  const e = { entities: { Q1: { labels: { en: { value: 'Universe' } }, descriptions: { en: { value: 'all of space and time' } }, sitelinks: { a: 1, b: 1, c: 1, d: 1 } }, Q2: { labels: { en: { value: 'Nameless' } }, sitelinks: {} }, Q3: { labels: { en: { value: 'Minor' } }, descriptions: { en: { value: 'x' } }, sitelinks: { a: 1 } }, Q4: { labels: { en: { value: 'Earth' } }, descriptions: { en: { value: 'third planet' } }, sitelinks: { a: 1, b: 1, c: 1 } } } };
  const out = wikidataCandidates(e, ['Q1', 'Q2', 'Q3', 'Q4'], 5);
  assertEquals(out.map(c => c.external_id), ['Q1', 'Q4']);
  assertEquals(out[0].summary, 'Universe: all of space and time.');
  assertEquals(out[0].licence, 'CC0 1.0');
  assertEquals(wikidataCandidates(e, ['Q1', 'Q4'], 1).length, 1);
});

Deno.test('wikidataCandidates drops categories, templates and disambiguation pages, which describe Wikimedia pages and not the world', () => {
  const links = { a: 1, b: 1, c: 1, d: 1 };
  const e = { entities: {
    Q10: { labels: { en: { value: 'Category:Buildings in Trapani' } }, descriptions: { en: { value: 'Wikimedia category' } }, sitelinks: links },
    Q11: { labels: { en: { value: 'Kelen' } }, descriptions: { en: { value: 'Wikimedia disambiguation page' } }, sitelinks: links },
    Q12: { labels: { en: { value: 'Template:Taxonomy/Trissexodon' } }, descriptions: { en: { value: 'taxonomy template' } }, sitelinks: links },
    Q13: { labels: { en: { value: 'List of sovereign states' } }, descriptions: { en: { value: 'Wikimedia list article' } }, sitelinks: links },
    Q14: { labels: { en: { value: 'Trapani' } }, descriptions: { en: { value: 'city in Sicily, Italy' } }, sitelinks: links },
    Q15: { labels: { en: { value: 'Categorical imperative' } }, descriptions: { en: { value: 'central concept in Kantian ethics' } }, sitelinks: links },
  } };
  assertEquals(wikidataCandidates(e, ['Q10', 'Q11', 'Q12', 'Q13', 'Q14', 'Q15'], 10).map(c => c.external_id), ['Q14', 'Q15']);
  // the rule itself: namespace prefixes on the label, Wikimedia page kinds in the description
  assert(wikidataHousekeeping('Portal:Science', 'Wikimedia portal'));
  assert(wikidataHousekeeping('Smith', 'Wikimedia human name disambiguation page'));
  assert(wikidataHousekeeping('Infobox person', 'infobox template'));
  assert(!wikidataHousekeeping('Wikipedia', 'free multilingual online encyclopedia'));
  assert(!wikidataHousekeeping('Template Gothic', 'typeface designed in 2001'));
});

Deno.test('archive and gutenberg mappers keep provenance and drop incomplete rows', () => {
  const a = archiveCandidates([{ identifier: 'abc', title: 'A <b>Book</b>', description: ['Part one describes the book in enough words to keep.', 'Part two adds a second paragraph of description.'], creator: 'Someone', date: '1901-02-03T00:00:00Z', licenseurl: 'https://creativecommons.org/publicdomain/zero/1.0/' }, { identifier: 'nodesc', title: 'x' }]);
  assertEquals(a.length, 1);
  assertEquals(a[0].url, 'https://archive.org/details/abc');
  assertEquals(a[0].title, 'A Book');
  assertEquals(a[0].summary, 'Part one describes the book in enough words to keep. Part two adds a second paragraph of description.');
  assertEquals(a[0].authors, ['Someone']);
  assertEquals(a[0].published_at, '1901-02-03');
  assertEquals(a[0].licence, 'CC0 1.0', 'the canonical licence name, not the URL');
  const rec = 'Title: Algemeen Handelsblad Datum: 29-07-1859 Editie: Dag Plaats van uitgave: Amsterdam Nummer: 8613';
  const dup = archiveCandidates([{ identifier: 'ddd_1', title: 'Algemeen Handelsblad', description: [rec, rec], licenseurl: 'http://creativecommons.org/publicdomain/mark/1.0/' }]);
  assertEquals(archiveCandidates([{ identifier: 'ddd_2', title: 'Algemeen Handelsblad', description: [rec, rec] }]), [], 'no licence URL, no atom');
  assertEquals(dup[0].summary, rec);
  assertEquals(dup[0].content, rec);
  const g = gutenbergCandidates([{ id: 7, title: 'Tale', summaries: ['A tale of two cities.'], subjects: ['Fiction'], authors: [{ name: 'Dickens, Charles' }] }, { id: 8, title: 'Empty' }]);
  assertEquals(g.length, 1);
  assertEquals(g[0].url, 'https://www.gutenberg.org/ebooks/7');
  assertEquals(g[0].authors, ['Dickens, Charles']);
  assertEquals(g[0].licence, 'Public domain');
});

Deno.test('a Gutenberg title loses the MARC subtitle marker gutendex copies from the catalogue', () => {
  assertEquals(marcTitle('The unknown seven : $b A detective story'), 'The unknown seven: A detective story');
  assertEquals(marcTitle('Peter Pan : $b [Peter and Wendy]'), 'Peter Pan: [Peter and Wendy]');
  assertEquals(marcTitle('Liebe ist ewig : $b Roman'), 'Liebe ist ewig: Roman');
  assertEquals(marcTitle('How they loved him, Vol. 2 (of 3) : $b A novel'), 'How they loved him, Vol. 2 (of 3): A novel');
  assertEquals(marcTitle('The letters of Queen Victoria $c edited by A. C. Benson'), 'The letters of Queen Victoria edited by A. C. Benson', 'another subfield code goes, with its spaces');
  assertEquals(marcTitle('Frankenstein; or, The modern Prometheus'), 'Frankenstein; or, The modern Prometheus', 'a title without a marker is unchanged');
  assertEquals(marcTitle('Cost: $5 a day'), 'Cost: $5 a day', 'a dollar amount is not a subfield code');
  assertEquals(marcTitle(' <i>Tale</i> '), 'Tale', 'cleaned like every other title');
  // The marker never reaches the stored title or the fallback summary.
  const g = gutenbergCandidates([{ id: 9, title: 'Black Beauty : $b The autobiography of a horse', subjects: ['Horses -- Juvenile fiction'] }]);
  assertEquals(g[0].title, 'Black Beauty: The autobiography of a horse');
  assertEquals(g[0].summary, 'Black Beauty: The autobiography of a horse. Subjects: Horses -- Juvenile fiction');
});

Deno.test('arxivCandidates parses entries and delatexes titles', () => {
  const xml = `<feed><entry><id>http://arxiv.org/abs/2401.00001v1</id><title>On $O(n \\log n)$ sorting</title><summary>${'An abstract long enough to pass the one hundred character minimum, describing a method for sorting things. '.repeat(2)}</summary><author><name>A. Person</name></author><published>2024-01-01T00:00:00Z</published></entry><entry><id>http://arxiv.org/abs/2401.00002v1</id><title>Short</title><summary>too short</summary></entry></feed>`;
  const out = arxivCandidates(xml);
  assertEquals(out.length, 1);
  assertEquals(out[0].external_id, '2401.00001v1');
  assertEquals(out[0].url, 'https://arxiv.org/abs/2401.00001v1');
  assertEquals(out[0].title, 'On O(n log n) sorting');
  assertEquals(out[0].authors, ['A. Person']);
  assertEquals(out[0].published_at, '2024-01-01');
  assertEquals(arxivCandidates(''), []);
});

Deno.test('pubmedCandidates parses articles with a long enough abstract and pubmedSearchIds filters ids', () => {
  const abs = 'Background: this abstract is long enough to pass the one hundred and fifty character minimum that the connector applies to PubMed records before keeping them. Results: fine.';
  const xml = `<PubmedArticleSet><PubmedArticle><MedlineCitation><PMID Version="1">123</PMID><Article><ArticleTitle>A &amp; B</ArticleTitle><Abstract><AbstractText Label="BACKGROUND">${abs}</AbstractText></Abstract><AuthorList><Author><LastName>Smith</LastName><ForeName>Ann</ForeName></Author></AuthorList></Article></MedlineCitation><PubmedData><History><PubMedPubDate><Year>2020</Year></PubMedPubDate></History></PubmedData></PubmedArticle><PubmedArticle><MedlineCitation><PMID>9</PMID><Article><ArticleTitle>No abstract</ArticleTitle></Article></MedlineCitation></PubmedArticle></PubmedArticleSet>`;
  const out = pubmedCandidates(xml);
  assertEquals(out.length, 1);
  assertEquals(out[0].external_id, '123');
  assertEquals(out[0].url, 'https://pubmed.ncbi.nlm.nih.gov/123/');
  assertEquals(out[0].title, 'A & B');
  assertEquals(out[0].authors, ['Ann Smith']);
  assertEquals(pubmedSearchIds({ esearchresult: { idlist: ['1', 'x', '22'] } }), ['1', '22']);
  assertEquals(pubmedSearchIds(null), []);
});

Deno.test('searchUrl builds one URL per searchable source and none for the rest', () => {
  assertEquals(searchUrl('wikipedia', 'coral reef', 5), 'https://en.wikipedia.org/w/api.php?action=query&list=search&srsearch=coral%20reef&srlimit=5&format=json');
  assert(searchUrl('wikipedia_es', 'arrecife coral', 3)!.startsWith('https://es.wikipedia.org/'));
  assert(searchUrl('wikidata', 'coral reef', 3)!.includes('wbsearchentities&search=coral%20reef'));
  assertEquals(searchUrl('arxiv', 'coral reef', 4), 'https://export.arxiv.org/api/query?search_query=all:coral+AND+all:reef&max_results=4');
  assert(searchUrl('pubmed', 'coral reef', 4)!.includes('term=coral+AND+reef&retmax=4'));
  assertEquals(searchUrl('gutenberg', 'coral reef', 4), null);
  assertEquals(searchUrl('wikipedia', '   ', 4), null);
});

Deno.test('arXiv gets the long timeout, gutendex the per-page one, every other source the default', () => {
  assertEquals(fetchTimeoutMs('arxiv'), SLOW_TIMEOUT_MS);
  assertEquals(fetchTimeoutMs('gutenberg'), GUTENDEX_TRY_TIMEOUT_MS);
  for (const slug of ['wikipedia', 'pubmed', 'openalex', 'data_gov', 'archive_org', '']) assertEquals(fetchTimeoutMs(slug), DEFAULT_TIMEOUT_MS, slug);
  assert(SLOW_TIMEOUT_MS > DEFAULT_TIMEOUT_MS && SLOW_TIMEOUT_MS <= 20000, 'a slow source still cannot eat the forty-second run');
  assert(GUTENDEX_TRIES * GUTENDEX_TRY_TIMEOUT_MS <= SLOW_TIMEOUT_MS, 'three gutendex tries cost no more than the one long call they replace');
});

Deno.test('gutendexPages draws distinct pages in range, in the order drawn, and never loops forever', () => {
  const seq = [0.0, 0.0, 0.5, 0.999, 0.5, 0.25];
  let i = 0;
  const pages = gutendexPages(() => seq[i++ % seq.length]);
  assertEquals(pages, [1, 51, 100], 'a repeated draw is skipped, the next distinct one taken');
  assertEquals(pages.length, GUTENDEX_TRIES);
  for (let k = 0; k < 200; k++) {
    const p = gutendexPages();
    assertEquals(new Set(p).size, p.length, 'distinct');
    for (const x of p) assert(Number.isInteger(x) && x >= 1 && x <= GUTENDEX_PAGES, `page ${x} in range`);
  }
  assertEquals(gutendexPages(() => 0.5, 5, 2), [2], 'a random that keeps drawing the same page stops after a bounded number of draws');
  assertEquals(gutendexPages(() => 1, 1), [GUTENDEX_PAGES], 'a random of exactly 1 stays in range');
  assertEquals(gutendexPages(Math.random, 0), []);
});

Deno.test('waitBefore paces arXiv calls three seconds apart and never waits longer than the gap', () => {
  assertEquals(waitBefore(undefined, 1000), 0, 'first call goes at once');
  assertEquals(waitBefore(1000, 1500), 2500, 'half a second after the last call, wait the rest of the gap');
  assertEquals(waitBefore(1000, 4000), 0, 'the gap has passed');
  assertEquals(waitBefore(1000, 9000), 0, 'long after');
  assertEquals(waitBefore(5000, 4000), ARXIV_GAP_MS, 'a clock that went backwards waits one gap, not forever');
  assertEquals(waitBefore(NaN, 4000), 0);
  assertEquals(waitBefore(1000, 1500, 1000), 500, 'the gap is a parameter');
});

Deno.test('gutenbergRdfIds draws distinct ebook numbers in range, three a candidate, and the record URL is the catalogue cache', () => {
  for (let k = 0; k < 100; k++) {
    const ids = gutenbergRdfIds(4);
    assertEquals(ids.length, 4 * GUTENBERG_RDF_DRAWS);
    assertEquals(new Set(ids).size, ids.length, 'distinct');
    for (const x of ids) assert(Number.isInteger(x) && x >= 1 && x <= GUTENBERG_MAX_ID, `id ${x} in range`);
  }
  assertEquals(gutenbergRdfIds(2, () => 0.5, 10, 1), [6], 'a random that keeps drawing the same number stops after a bounded number of draws');
  assertEquals(gutenbergRdfIds(1, () => 1, 10, 1), [10], 'a random of exactly 1 stays in range');
  assertEquals(gutenbergRdfIds(1, () => 0, 10, 1), [1]);
  assertEquals(gutenbergRdfIds(0), []);
  assertEquals(gutenbergRdfUrl(1342), 'https://www.gutenberg.org/cache/epub/1342/pg1342.rdf');
  assertEquals(gutenbergRdfUrl(7, 'https://gutenberg.pglaf.org/'), 'https://gutenberg.pglaf.org/cache/epub/7/pg7.rdf');
  assert(GUTENBERG_RDF_TIMEOUT_MS <= DEFAULT_TIMEOUT_MS, 'the parallel RDF reads cost a run no more than one default call');
});

Deno.test('gutenberg RDF bases: gutenberg.org first, then the Foundation mirror, each a distinct https host serving the same record path', () => {
  assertEquals(GUTENBERG_RDF_BASES[0], GUTENBERG_RDF_BASE, 'the primary is asked first');
  assertEquals(GUTENBERG_RDF_BASES, ['https://www.gutenberg.org', 'https://gutenberg.pglaf.org']);
  assertEquals(new Set(GUTENBERG_RDF_BASES.map((b) => new URL(b).host)).size, GUTENBERG_RDF_BASES.length, 'distinct hosts, or a 503 would repeat');
  for (const b of GUTENBERG_RDF_BASES) {
    assert(/^https:\/\/[a-z.]+$/.test(b), `${b} is a bare https origin`);
    assertEquals(gutenbergRdfUrl(80004, b), `${b}/cache/epub/80004/pg80004.rdf`);
  }
  // Two bases of parallel 5 s reads and three gutendex tries must still fit one source's share of the run.
  assert(GUTENBERG_RDF_BASES.length * GUTENBERG_RDF_TIMEOUT_MS + GUTENDEX_TRIES * GUTENDEX_TRY_TIMEOUT_MS <= 30_000, 'worst case under 30 s');
  assert(GUTENBERG_MAX_ID >= 80000 && GUTENBERG_MAX_ID <= 90000, 'the range reaches the books released in 2026 and does not run far past them');
});
