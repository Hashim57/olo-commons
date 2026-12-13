// deno test tests/
import { assert, assertEquals } from './_assert.ts';
import { collect, composeNote, embedNote, errorNote, errorText, failedInNote, foldQueries, redactSecrets, restingInNote, restingNote, restingSources, REST_WINDOW, stepNote } from '../functions/olo-ingest/runlog.ts';

Deno.test('errorText flattens an Error to one bounded line', () => {
  assertEquals(errorText(new Error('403 https://catalog.data.gov/api/3/action/package_search?rows=9')), '403 https://catalog.data.gov/api/3/action/package_search?rows=9');
  assertEquals(errorText('a\nmulti   line\n  message'), 'a multi line message');
  assertEquals(errorText(undefined), 'unknown error');
  assertEquals(errorText({ code: 'ECONN' }), '{"code":"ECONN"}');
  const long = errorText(new Error('x'.repeat(500)));
  assert(long.length <= 90, `kept ${long.length} characters`);
});

Deno.test('collect keeps the first message per source and counts the rest', () => {
  const items = collect([
    { slug: 'data_gov', message: '403 first' }, { slug: 'data_gov', message: '403 second' }, { slug: 'data_gov', message: 'timeout' },
    { slug: 'pubmed', message: 'TimeoutError: signal timed out' },
  ]);
  assertEquals(items, [{ slug: 'data_gov', message: '403 first', count: 3 }, { slug: 'pubmed', message: 'TimeoutError: signal timed out', count: 1 }]);
});

Deno.test('errorNote is empty when nothing failed and names each source once otherwise', () => {
  assertEquals(errorNote([]), '');
  const note = errorNote([{ slug: 'data_gov', message: '403 https://catalog.data.gov/api/3/action/package_search' }, { slug: 'data_gov', message: '403 again' }, { slug: 'arxiv', message: 'TimeoutError' }]);
  assertEquals(note, ' errors: data_gov: 403 https://catalog.data.gov/api/3/action/package_search (x2); arxiv: TimeoutError');
});

Deno.test('errorNote stays bounded when many sources fail', () => {
  const many = Array.from({ length: 40 }, (_, i) => ({ slug: `source_${i}`, message: 'm'.repeat(80) }));
  const note = errorNote(many);
  assert(note.length <= 520, `note is ${note.length} characters`);
  assert(/; and \d+ more sources$/.test(note), note.slice(-40));
});

Deno.test('credentials in a failing URL never reach the run note', () => {
  assertEquals(redactSecrets('429 https://api.openalex.org/works?search=x&api_key=SECRET123&mailto=a@b.c'), '429 https://api.openalex.org/works?search=x&api_key=***&mailto=a@b.c');
  assertEquals(redactSecrets('401 https://api.europeana.eu/record/v2/search.json?wskey=abc&query=x'), '401 https://api.europeana.eu/record/v2/search.json?wskey=***&query=x');
  assertEquals(redactSecrets('500 https://x.org/a?token=t1 and https://y.org/b?q=1&key=k2'), '500 https://x.org/a?token=*** and https://y.org/b?q=1&key=***');
  assertEquals(redactSecrets('400 https://x.org/a?monkey=1&keyword=2'), '400 https://x.org/a?monkey=1&keyword=2');
  assert(!errorText(new Error('429 https://api.openalex.org/works?api_key=SECRET123')).includes('SECRET123'));
  assert(!errorNote([{ slug: 'openalex', message: '429 https://api.openalex.org/works?api_key=SECRET123' }]).includes('SECRET123'));
});

Deno.test('composeNote builds the run note from its parts, in the order the page has always shown them', () => {
  assertEquals(composeNote({ source: 'cron', errors: [] }), 'cron');
  assertEquals(composeNote({ source: '', errors: [] }), 'manual');
  const note = composeNote({
    source: 'cron', gap: ' (gap "solar": 1 added of 3 found)', recheck: ' (wikipedia re-check: 3 unchanged, 0 updated)',
    sightings: 2, stubs: 1, withEmail: 1, courtRecords: 3, cutShort: true, errors: [{ slug: 'arxiv', message: 'TimeoutError: signal timed out' }],
  });
  assertEquals(note, 'cron (gap "solar": 1 added of 3 found) (wikipedia re-check: 3 unchanged, 0 updated) (2 duplicates recorded as sightings) (1 stubs skipped) (1 with an email address skipped) (3 court records skipped) (time budget reached, continues next run) errors: arxiv: TimeoutError: signal timed out');
});

Deno.test('composeNote leaves out every clause that is zero or empty, so a checkpoint early in the run reads cleanly', () => {
  assertEquals(composeNote({ source: 'cron', gap: '', recheck: '', sightings: 0, stubs: 0, withEmail: 0, courtRecords: 0, cutShort: false, errors: [] }), 'cron');
  assertEquals(composeNote({ source: 'cron', errors: [{ slug: 'gutenberg', message: 'TimeoutError' }] }), 'cron errors: gutenberg: TimeoutError');
});

Deno.test('failedInNote reads the random-walk failures and ignores gap searches and message text', () => {
  const slugs = ['arxiv', 'gutenberg', 'data_gov', 'pubmed'];
  const note = 'cron (wikipedia re-check: 2 unchanged, 0 updated) errors: arxiv (gap search): 429; gutenberg: Signal timed out.; data_gov: data.gov v4 429 (see pubmed: docs)';
  assertEquals(Array.from(failedInNote(note, slugs)).sort(), ['data_gov', 'gutenberg']);
  assertEquals(failedInNote('cron (1 stubs skipped)', slugs).size, 0);
  assertEquals(failedInNote(null, slugs).size, 0);
  assertEquals(Array.from(failedInNote('manual errors: arxiv: Signal timed out.', slugs)), ['arxiv']);
});

Deno.test('restingSources rests a source that failed the last four runs, and probes it once an hour', () => {
  const slugs = ['arxiv', 'gutenberg', 'data_gov'];
  const notes = [
    'cron errors: arxiv: Signal timed out.; gutenberg: Signal timed out.',
    'cron errors: gutenberg: Signal timed out.',
    'cron errors: data_gov: 429; gutenberg: Signal timed out.',
    'cron errors: arxiv: 429; gutenberg: Signal timed out.',
    'cron',
  ];
  assertEquals(Array.from(restingSources(notes, slugs, new Date('2026-11-19T07:33:00Z'))), ['gutenberg']);
  // The run in the first quarter of the hour asks every source, so a recovered source is back within the hour.
  assertEquals(restingSources(notes, slugs, new Date('2026-11-19T08:03:00Z')).size, 0);
  // One good run does not clear four failures behind it: four of the last six is a rest too (since 28 November 2026).
  assertEquals(Array.from(restingSources(['cron', ...notes], slugs, new Date('2026-11-19T07:48:00Z'))), ['gutenberg']);
  // Two good runs still leave four failures in the window of six; three good runs leave three, which is not a rest.
  assertEquals(Array.from(restingSources(['cron', 'cron', ...notes], slugs, new Date('2026-11-19T07:48:00Z'))), ['gutenberg']);
  assertEquals(restingSources(['cron', 'cron', 'cron', ...notes], slugs, new Date('2026-11-19T07:48:00Z')).size, 0);
  // Too little history: nobody rests.
  assertEquals(restingSources(notes.slice(0, 3), slugs, new Date('2026-11-19T07:33:00Z')).size, 0);
});

Deno.test('a source that fails most runs but not four in a row rests as well (gutendex on 28 November 2026)', () => {
  const slugs = ['gutenberg', 'openalex'];
  const fail = 'cron errors: gutenberg: Signal timed out.';
  // The morning of 28 November 2026, newest first: 7 failures in 9 runs, never four in a row.
  const notes = [fail, fail, fail, 'cron (1 stubs skipped)', fail, 'cron', fail, fail, fail];
  assertEquals(Array.from(restingSources(notes, slugs, new Date('2026-11-28T12:33:00Z'))), ['gutenberg']);
  // Only the last six runs that asked the source count: three failures and three answers is not a rest.
  assertEquals(restingSources([fail, 'cron', fail, 'cron', fail, 'cron', fail, fail, fail], slugs, new Date('2026-11-28T12:33:00Z')).size, 0);
  // Once it rests, one answered probe wakes it, whatever the window before the rest held.
  const rested = 'cron (resting after 4 failed runs: gutenberg)';
  assertEquals(restingSources(['cron', rested, ...notes], slugs, new Date('2026-11-28T13:18:00Z')).size, 0);
  // A failed probe keeps it resting.
  assertEquals(Array.from(restingSources([fail, rested, ...notes], slugs, new Date('2026-11-28T13:18:00Z'))), ['gutenberg']);
  // The runs in which it rested do not count as runs that asked it.
  assertEquals(Array.from(restingSources([rested, rested, rested, ...notes], slugs, new Date('2026-11-28T13:18:00Z'))), ['gutenberg']);
  // The probe in the first quarter of the hour still asks everyone.
  assertEquals(restingSources(notes, slugs, new Date('2026-11-28T13:03:00Z')).size, 0);
});

Deno.test('the resting clause goes into the run note', () => {
  assertEquals(restingNote(new Set(['gutenberg', 'arxiv'])), ' (resting after 4 failed runs: arxiv, gutenberg)');
  assertEquals(restingNote([]), '');
  assertEquals(composeNote({ source: 'cron', resting: restingNote(['gutenberg']), errors: [] }), 'cron (resting after 4 failed runs: gutenberg)');
});

Deno.test('restingInNote reads the resting clause back', () => {
  const slugs = ['arxiv', 'gutenberg', 'openalex'];
  assertEquals(Array.from(restingInNote('cron (1 stubs skipped) (resting after 4 failed runs: gutenberg, openalex) errors: arxiv: 429', slugs)).sort(), ['gutenberg', 'openalex']);
  assertEquals(restingInNote('cron errors: openalex: 429', slugs).size, 0);
  assertEquals(restingInNote(null, slugs).size, 0);
});

Deno.test('a resting run neither ends nor counts in the streak, so a dead source stays rested between probes', () => {
  const slugs = ['openalex', 'arxiv'];
  // The pattern of 20 November 2026, newest first: the hourly probe at 11:03 failed again after a rest at 10:48.
  const notes = [
    'cron errors: openalex: 429',
    'cron (resting after 4 failed runs: openalex)',
    'cron errors: openalex: 429',
    'cron errors: openalex: 429; arxiv: Signal timed out.',
  ];
  assertEquals(Array.from(restingSources(notes, slugs, new Date('2026-11-20T11:18:00Z'))), ['openalex']);
  // Still resting in the run after a rest.
  assertEquals(Array.from(restingSources(['cron (resting after 4 failed runs: openalex)', ...notes], slugs, new Date('2026-11-20T11:33:00Z'))), ['openalex']);
  // The probe answered: the rest ends.
  assertEquals(restingSources(['cron', ...notes], slugs, new Date('2026-11-20T12:18:00Z')).size, 0);
  // The probe still runs in the first quarter of the hour.
  assertEquals(restingSources(notes, slugs, new Date('2026-11-20T12:03:00Z')).size, 0);
  // Three failures and no rest is not yet a streak.
  assertEquals(restingSources(notes.slice(0, 1).concat(notes.slice(2)), slugs, new Date('2026-11-20T11:18:00Z')).size, 0);
});

Deno.test('errorText folds a long URL query string so the fix named after it still fits', () => {
  const url = 'https://api.openalex.org/works?filter=has_abstract:true,is_oa:true,is_retracted:false,type:article&sample=8&seed=41';
  const msg = `429 ${url} (daily budget used up: set OPENALEX_KEY)`;
  assertEquals(errorText(new Error(msg)), '429 https://api.openalex.org/works?… (daily budget used up: set OPENALEX_KEY)');
  // A message that fits keeps its query string.
  assertEquals(errorText(new Error('403 https://catalog.data.gov/api/3/action/package_search?rows=9')), '403 https://catalog.data.gov/api/3/action/package_search?rows=9');
  // Still bounded when the folded message is too long, and a credential never comes back.
  assert(errorText(new Error(`500 ${url}&api_key=SECRET123 ${'y'.repeat(200)}`)).length <= 90);
  assert(!errorText(new Error(`500 ${url}&api_key=SECRET123 ${'y'.repeat(200)}`)).includes('SECRET123'));
  // The source is still read as failed from the note, so resting is unchanged.
  const note = 'cron' + errorNote([{ slug: 'openalex', message: msg }]);
  assert(failedInNote(note, ['openalex', 'arxiv']).has('openalex'));
  assert(note.includes('OPENALEX_KEY'));
});

Deno.test('foldQueries keeps the host and path and leaves text without a query alone', () => {
  assertEquals(foldQueries('a https://x.org/p?q=1&r=2 b https://y.org/z c'), 'a https://x.org/p?… b https://y.org/z c');
  assertEquals(foldQueries('(see https://x.org/p?q=1)'), '(see https://x.org/p?…)');
  assertEquals(foldQueries('no url here?'), 'no url here?');
});

Deno.test('stepNote names the step in progress and the seconds since the run started, or nothing', () => {
  assertEquals(stepNote('gutenberg', 13240), ' (at gutenberg, 13.2 s in)');
  assertEquals(stepNote('wikidata re-check', 2000), ' (at wikidata re-check, 2.0 s in)');
  assertEquals(stepNote('', 5000), '');
  assertEquals(stepNote(undefined, 5000), '');
  // Brackets and line breaks cannot open or close a clause of their own; a bad clock reads 0.0.
  assertEquals(stepNote('arxiv (gap)\nsearch', NaN), ' (at arxiv gap search, 0.0 s in)');
  assertEquals(stepNote('x'.repeat(80), 1000).length, ' (at , 1.0 s in)'.length + 40);
});

Deno.test('composeNote puts the step before the errors, so the closing words of a killed run follow it and failures still parse', () => {
  const note = composeNote({ source: 'cron', resting: restingNote(['openalex']), step: stepNote('gutenberg', 13240), errors: [{ slug: 'data_gov', message: '429' }] });
  assertEquals(note, 'cron (resting after 4 failed runs: openalex) (at gutenberg, 13.2 s in) errors: data_gov: 429');
  const slugs = ['gutenberg', 'data_gov', 'openalex'];
  const closed = note + ' (closed: cut off by runtime)';
  assertEquals([...failedInNote(closed, slugs)], ['data_gov']);
  assertEquals([...restingInNote(closed, slugs)], ['openalex']);
  assertEquals(composeNote({ source: 'cron', step: '', errors: [] }), 'cron');
});

Deno.test('the ingester reads as many past runs as the rest rule looks at (REST_WINDOW, not four)', async () => {
  const src = await Deno.readTextFile(new URL('../functions/olo-ingest/index.ts', import.meta.url));
  const m = /from\('olo_ingest_runs'\)\.select\('note'\)[^;]*\.limit\(([^)]+)\)/.exec(src);
  assert(m !== null, 'the recent runs query is in index.ts');
  assertEquals(m![1], 'REST_WINDOW');
  // Live, with four notes the morning of 28 November 2026 (three failures, one answer) did not rest gutendex.
  const fail = 'cron errors: gutenberg: Signal timed out.';
  const notes = [fail, fail, fail, 'cron (1 stubs skipped)', fail, 'cron'];
  assertEquals(restingSources(notes.slice(0, 4), ['gutenberg'], new Date('2026-11-28T12:33:00Z')).size, 0);
  assertEquals(Array.from(restingSources(notes.slice(0, REST_WINDOW), ['gutenberg'], new Date('2026-11-28T12:33:00Z'))), ['gutenberg']);
});

Deno.test('embedNote tallies the embeddings and their milliseconds, and says so when the budget ended the run', () => {
  assertEquals(embedNote(0, 0, 1800), '');
  assertEquals(embedNote(1, 240, 1800), ' (1 embedding, 240 ms)');
  assertEquals(embedNote(6, 1540.4, 1800), ' (6 embeddings, 1,540 ms)');
  assertEquals(embedNote(7, 1910, 1800), ' (embedding budget reached after 7 embeddings, 1,910 ms; continues next run)');
  // Exactly the budget is within it; a bad clock reads 0 ms; no budget means no stop.
  assertEquals(embedNote(7, 1800, 1800), ' (7 embeddings, 1,800 ms)');
  assertEquals(embedNote(2, NaN, 1800), ' (2 embeddings, 0 ms)');
  assertEquals(embedNote(9, 5000, 0), ' (9 embeddings, 5,000 ms)');
});

Deno.test('composeNote writes the embedding tally at every checkpoint and names the budget that stopped the run', () => {
  // A checkpoint of a run still going: the tally, then the step in progress.
  assertEquals(composeNote({ source: 'cron', embeddings: embedNote(3, 700, 1800), step: stepNote('arxiv', 9000), errors: [] }), 'cron (3 embeddings, 700 ms) (at arxiv, 9.0 s in)');
  // The deadline stopped it: the time clause, then the tally.
  assertEquals(composeNote({ source: 'cron', cutShort: true, embeddings: embedNote(4, 900, 1800), errors: [] }), 'cron (time budget reached, continues next run) (4 embeddings, 900 ms)');
  // The embedding budget stopped it: its own clause and no time clause, and the failures still parse.
  const note = composeNote({ source: 'cron', cutShort: true, embeddings: embedNote(7, 1910, 1800), errors: [{ slug: 'data_gov', message: '429' }] });
  assertEquals(note, 'cron (embedding budget reached after 7 embeddings, 1,910 ms; continues next run) errors: data_gov: 429');
  assertEquals([...failedInNote(note, ['data_gov', 'arxiv'])], ['data_gov']);
});
