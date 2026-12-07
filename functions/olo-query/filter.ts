// The source filter of the read API (GET ?source=pubmed,doaj or POST
// { "sources": ["pubmed", "doaj"] }). Pure helpers, no I/O, so `deno test
// tests/` covers them without the network. index.ts does the search.
//
// Why: a caller who wants only papers, only the encyclopaedias, or one
// source's view of a question had to ask for the largest k and throw most of
// it away, and a small source (DOAJ, 476 atoms against Wikidata's 3,203)
// rarely reached the top of a whole-Commons search. With sql/029 run, the
// filter sits inside the two search RPCs; before that, index.ts searches the
// whole Commons with a larger k and keeps the sources asked for (onlySources),
// so the parameter works either way and better once the SQL is in.

/** A registry slug as sql/001 writes them: lower case, a letter first, letters, digits and underscores. */
const SLUG = /^[a-z][a-z0-9_]{1,39}$/;

/** At most this many slugs are read; the registry has eleven enabled sources and sixteen rows. */
export const MAX_SOURCES = 8;

/**
 * The slugs a request asks for, from the `source` string ("pubmed, doaj"),
 * an array under `sources`, or both. Lower-cased, trimmed, deduplicated, in
 * the order given, at most MAX_SOURCES; a value that is not a slug is dropped
 * rather than refused, so a stray space or an empty item costs nothing. An
 * empty result means "no filter": the whole Commons, as before.
 */
export function sourceFilter(raw: unknown): string[] {
  const parts: string[] = [];
  const take = (v: unknown) => {
    if (typeof v === 'string') parts.push(...v.split(','));
    else if (Array.isArray(v)) for (const x of v) take(x);  // the two request forms arrive together as one array
  };
  take(raw);
  const out: string[] = [];
  for (const p of parts) {
    const s = p.trim().toLowerCase();
    if (SLUG.test(s) && !out.includes(s)) out.push(s);
    if (out.length >= MAX_SOURCES) break;
  }
  return out;
}

/** The hits whose source_slug is one of `slugs`; every hit when `slugs` is empty. Order kept. */
export function onlySources<T extends { source_slug?: unknown }>(hits: T[], slugs: string[]): T[] {
  if (!slugs.length) return hits;
  return hits.filter((h) => typeof h.source_slug === 'string' && slugs.includes(h.source_slug));
}

/**
 * How many hits to ask each retriever for. Unfiltered: twice k, at most 30
 * (the RPCs' own caps). Filtered before sql/029 is run, the whole-Commons
 * search is thinned afterwards, so the maximum is asked for; with the
 * filtered RPCs the usual size is enough.
 */
export function wantFor(k: number, filtered: boolean, filteredRpc: boolean): number {
  const usual = Math.min(k * 2, 30);
  return filtered && !filteredRpc ? 30 : usual;
}

/** True when a PostgREST error says the overload does not exist yet (sql/029 not run), so the caller falls back. */
export function missingFunction(error: unknown): boolean {
  const e = error as { code?: unknown; message?: unknown } | null;
  if (!e) return false;
  const code = String(e.code ?? ''), msg = String(e.message ?? '');
  return code === 'PGRST202' || code === '42883' || /could not find the function|does not exist/i.test(msg);
}
