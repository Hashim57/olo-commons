// deno test tests/
// The keyless export cursor (functions/olo-query/export.ts): a Postgres timestamp
// keeps its microseconds on the way back into olo_export(), so a page never
// starts with the atom the previous page ended on.
import { assert, assertEquals } from './_assert.ts';
import { exportAfter, exportLimit } from '../functions/olo-query/export.ts';
import { page } from '../examples/graph-export.mjs';

Deno.test('a next_after with microseconds is passed through unchanged', () => {
  const t = '2026-10-26T10:00:00.123456+00:00';
  assertEquals(exportAfter(t), t);
  // the old code rounded it down, which re-matched the row it named
  assert(new Date(t).toISOString() !== t);
  assertEquals(new Date(t).toISOString(), '2026-10-26T10:00:00.123Z');
});

Deno.test('the other spellings Postgres uses are passed through too', () => {
  for (const t of ['2026-10-26 10:00:00.123456+00', '2026-10-26T10:00:00Z', '2026-10-26T10:00:00.5+01:00', '2026-10-26', '1970-01-01T00:00:00.000Z']) {
    assertEquals(exportAfter(t), t, t);
  }
});

Deno.test('a readable but unusual date is normalised through Date', () => {
  assertEquals(exportAfter('26 Oct 2026 10:00:00 GMT'), '2026-10-26T10:00:00.000Z');
});

Deno.test('an absent cursor starts at the epoch and an unreadable one is refused', () => {
  assertEquals(exportAfter(null), '1970-01-01T00:00:00.000Z');
  assertEquals(exportAfter(''), '1970-01-01T00:00:00.000Z');
  assertEquals(exportAfter('   '), '1970-01-01T00:00:00.000Z');
  assertEquals(exportAfter('yesterday'), null);
  assertEquals(exportAfter("2026-10-26'; drop table olo_atoms; --"), null);
});

Deno.test('the page size stays within 1 and 500', () => {
  assertEquals(exportLimit(null), 500);
  assertEquals(exportLimit('abc'), 500);
  assertEquals(exportLimit('0'), 500);
  assertEquals(exportLimit('-5'), 1);
  assertEquals(exportLimit('250'), 250);
  assertEquals(exportLimit('250.9'), 250);
  assertEquals(exportLimit('5000'), 500);
});

/** The export RPC over rows in creation order: `ties` as sql/040 pages, without it as sql/001 did. */
function server(rows: { id: number; created_at: string }[], ties: boolean) {
  return (_fn: string, b: { p_after: string; p_limit: number }) => {
    const later = rows.filter((r) => r.created_at > b.p_after);
    let n = Math.min(b.p_limit, later.length);
    while (ties && n > 0 && n < later.length && later[n].created_at === later[n - 1].created_at) n++;
    const links = later.slice(0, n);
    return Promise.resolve({ links, next_after: links.length ? links[links.length - 1].created_at : null });
  };
}

Deno.test('graph-export walks every row when rows written together straddle a page edge, before and after sql/040', async () => {
  // Groups of ten links per atom, as the ingester writes them, and pages of 25: every page edge falls inside a group.
  const rows = Array.from({ length: 230 }, (_, i) => ({ id: i, created_at: `2026-12-25T10:${String(Math.floor(i / 10)).padStart(2, '0')}:00.123456+00:00` }));
  for (const ties of [false, true]) {
    const got = await page('olo_links_export', 'links', 25, server(rows, ties));
    assertEquals(got.map((r: { id: number }) => r.id), rows.map((r) => r.id), `ties ${ties}`);
  }
  // a page smaller than one group still moves on instead of asking for the same rows for ever
  assertEquals((await page('olo_links_export', 'links', 4, server(rows, true))).length, 230);
  assertEquals(await page('olo_links_export', 'links', 25, server([], false)), []);
});

Deno.test('the newest definition of each export function pages with ties', async () => {
  for (const fn of ['olo_export', 'olo_links_export']) {
    let newest = '', body = '';
    for (const f of Deno.readDirSync('sql')) {
      const sql = await Deno.readTextFile(`sql/${f.name}`);
      const at = sql.lastIndexOf(`create or replace function public.${fn}(`);
      if (at >= 0 && f.name > newest) { newest = f.name; body = sql.slice(at, sql.indexOf('$$;', at)); }
    }
    assert(/rows with ties/.test(body) && !/\blimit least/.test(body), `${fn} in ${newest}`);
  }
});
