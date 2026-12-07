// deno test tests/
// The source filter of the read API (functions/olo-query/filter.ts): which
// slugs a request asks for, how a whole-Commons result is thinned to them
// before sql/029 is run, and how many hits each retriever is asked for.
import { assert, assertEquals } from './_assert.ts';
import { MAX_SOURCES, missingFunction, onlySources, sourceFilter, wantFor } from '../functions/olo-query/filter.ts';

Deno.test('a comma-separated source string becomes slugs, lower case, trimmed, deduplicated, in order', () => {
  assertEquals(sourceFilter('pubmed, DOAJ ,pubmed,,arxiv'), ['pubmed', 'doaj', 'arxiv']);
});

Deno.test('an array, and an array mixing the string and the array forms, are read the same way', () => {
  assertEquals(sourceFilter(['wikipedia', 'wikipedia_es']), ['wikipedia', 'wikipedia_es']);
  assertEquals(sourceFilter(['pubmed,doaj', ['arxiv'], null, undefined, 7]), ['pubmed', 'doaj', 'arxiv']);
});

Deno.test('a value that is not a registry slug is dropped, not refused', () => {
  assertEquals(sourceFilter('pubmed, Wiki pedia, 1abc, en.wikipedia.org, _x, a'), ['pubmed']);
  assertEquals(sourceFilter("pubmed, '; drop table olo_atoms; --"), ['pubmed']);
});

Deno.test('nothing asked for means no filter', () => {
  assertEquals(sourceFilter(undefined), []);
  assertEquals(sourceFilter(null), []);
  assertEquals(sourceFilter(''), []);
  assertEquals(sourceFilter([null, null]), []);
  assertEquals(sourceFilter(' , , '), []);
});

Deno.test('at most MAX_SOURCES slugs are read', () => {
  const many = Array.from({ length: 20 }, (_, i) => `source_${i}`).join(',');
  assertEquals(sourceFilter(many).length, MAX_SOURCES);
  assertEquals(sourceFilter(many)[0], 'source_0');
});

Deno.test('onlySources keeps the hits of the slugs asked for, in order, and everything when no filter', () => {
  const hits = [{ id: 'a', source_slug: 'pubmed' }, { id: 'b', source_slug: 'wikidata' }, { id: 'c', source_slug: 'doaj' }, { id: 'd' }];
  assertEquals(onlySources(hits, ['doaj', 'pubmed']).map((h) => h.id), ['a', 'c']);
  assertEquals(onlySources(hits, []).map((h) => h.id), ['a', 'b', 'c', 'd']);
  assertEquals(onlySources(hits, ['gutenberg']), []);
});

Deno.test('the retrievers are asked for twice k, the most before sql/029 when a filter thins the pool', () => {
  assertEquals(wantFor(8, false, false), 16);
  assertEquals(wantFor(20, false, false), 30);
  assertEquals(wantFor(8, true, true), 16);
  assertEquals(wantFor(8, true, false), 30);
  assertEquals(wantFor(1, true, false), 30);
});

Deno.test('a missing overload is told apart from any other error', () => {
  assert(missingFunction({ code: 'PGRST202', message: 'Could not find the function public.olo_match(p_embedding, p_k, p_min, p_sources) in the schema cache' }));
  assert(missingFunction({ code: '42883', message: 'function public.olo_search_text(text, integer, text[]) does not exist' }));
  assert(!missingFunction(null));
  assert(!missingFunction(undefined));
  assert(!missingFunction({ code: '57014', message: 'canceling statement due to statement timeout' }));
});
