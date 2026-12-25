// examples/graph-export.mjs
// Export the whole Commons graph (atoms + links) to GraphML for Gephi, or JSON
// for NetworkX / d3. Pages through the public export functions with the anon key.
//   node examples/graph-export.mjs graphml > olo.graphml
//   node examples/graph-export.mjs json > olo.json
import { writeFileSync } from 'node:fs';

const URL = 'https://bfldflbkebyapfagsxnr.supabase.co/rest/v1/rpc/';
const ANON = 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImJmbGRmbGJrZWJ5YXBmYWdzeG5yIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzQ3Mjc2MzksImV4cCI6MjA5MDMwMzYzOX0.fi5Kvn9CoikPFJ4RkUnJ2hmAGUVGXFkeT00DfjxLuQQ'; // public read key
const call = async (fn, body) => (await fetch(URL + fn, { method: 'POST', headers: { 'Content-Type': 'application/json', apikey: ANON, Authorization: 'Bearer ' + ANON }, body: JSON.stringify(body) })).json();

/** Every row of a paged export. Rows written together share one created_at, and a full page can end in the middle of such
 *  a group, so the last group of a full page is left for the next page, which starts just before it. Until sql/040 runs
 *  on the server, asking for "newer than next_after" instead skips the rest of the group (402 of 283,882 links on 25 December 2026). */
export async function page(fn, key, limit, ask = call) {
  const out = []; let after = '1970-01-01';
  for (;;) {
    const r = await ask(fn, { p_after: after, p_limit: limit });
    const rows = r[key];
    if (!r.next_after || rows.length < limit) { out.push(...rows); return out; }
    const whole = rows.filter(x => x.created_at !== r.next_after);
    out.push(...(whole.length ? whole : rows));
    after = whole.length ? whole[whole.length - 1].created_at : r.next_after;
  }
}
if (process.argv[1]?.endsWith('graph-export.mjs')) {
const atoms = await page('olo_export', 'atoms', 500), links = await page('olo_links_export', 'links', 2000);
const fmt = process.argv[2] || 'json';
const esc = s => String(s ?? '').replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
if (fmt === 'graphml') {
  const g = ['<?xml version="1.0" encoding="UTF-8"?>', '<graphml xmlns="http://graphml.graphdrawing.org/xmlns">', '<key id="title" for="node" attr.name="title" attr.type="string"/><key id="source" for="node" attr.name="source" attr.type="string"/><key id="url" for="node" attr.name="url" attr.type="string"/><key id="w" for="edge" attr.name="weight" attr.type="double"/>', '<graph edgedefault="directed">'];
  for (const a of atoms) g.push(`<node id="${a.id}"><data key="title">${esc(a.title)}</data><data key="source">${esc(a.source)}</data><data key="url">${esc(a.url)}</data></node>`);
  for (const l of links) g.push(`<edge source="${l.from}" target="${l.to}"><data key="w">${l.weight}</data></edge>`);
  g.push('</graph></graphml>'); process.stdout.write(g.join('\n'));
} else process.stdout.write(JSON.stringify({ atoms, links, licence: 'Compilation CC BY-SA 4.0; each atom under its own licence' }));
console.error(`${atoms.length} atoms, ${links.length} links`);
}
