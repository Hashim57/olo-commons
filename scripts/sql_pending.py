#!/usr/bin/env python3
"""Says which of the cleanup files in sql/ still have work to do on the live Commons.

  python3 scripts/sql_pending.py --dsn postgresql://postgres@localhost/olo_pending
  python3 scripts/sql_pending.py --dsn ... --atoms live.json          # atoms saved by examples/graph-export.mjs json
  python3 scripts/sql_pending.py --dsn ... --bundle pending.sql       # the pending files, in order, as one file

Why: the SQL files are run by hand in the Supabase SQL editor (CLAUDE.md, "Never deploy"), and nothing records
which ones were. On 26 December 2026 sql/041 had been run while nine earlier files still had work to do, among them sql/036 of
17 December, whose 81 Wikinews atoms still opened with the name of a missing picture. Each day's pull request had
asked only for that day's file.

How: it reads every atom through the public olo_export function, loads them into an empty LOCAL Postgres and runs
every file that updates or deletes atoms there, in order. A file that changes a row on that copy has not been run
on the live project, or atoms of its kind were stored after it was. No rule is written a second time, so a new
cleanup file is covered as soon as it is in sql/. Files that only create functions, tables or sources change no
atom and cannot be judged this way; they are listed as not checked.

The live project is only read. The database named by --dsn must be on this machine and hold no olo_atoms table,
so the files can never run against the live project from here. Standard library and the psql client only.
"""
import argparse
import csv
import glob
import json
import os
import re
import subprocess
import sys
import tempfile
import urllib.parse
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
EXPORT = "https://bfldflbkebyapfagsxnr.supabase.co/rest/v1/rpc/olo_export"
FIRST = 10  # sql/001 to 009 make the schema; the first cleanup is sql/010
TOUCHES_ATOMS = re.compile(r"^\s*(?:update|delete\s+from)\s+public\.olo_atoms\b", re.I | re.M)
COLUMNS = ["id", "source_id", "url", "title", "summary", "content", "licence", "authors", "published_at",
           "content_hash", "quality", "status", "credibility", "created_at"]

# The columns the cleanup files read or write, without the vector extension and the policies: this copy is thrown away.
SCHEMA = """
do $$ declare r text; begin
  foreach r in array array['anon', 'authenticated', 'service_role'] loop
    if not exists (select 1 from pg_roles where rolname = r) then execute format('create role %I', r); end if;
  end loop;
end $$;
create table public.olo_sources (id uuid primary key default gen_random_uuid(), slug text unique not null, licence text, description text, atoms int not null default 0);
create table public.olo_atoms (
  id uuid primary key, source_id uuid not null references public.olo_sources(id), url text not null unique, title text not null,
  summary text, content text, licence text not null, authors text[], published_at date, content_hash text not null unique,
  quality int, status text, credibility int, created_at timestamptz not null);
create table public.olo_links (from_atom uuid not null references public.olo_atoms(id) on delete cascade, to_atom uuid not null references public.olo_atoms(id) on delete cascade);
create table public.pending_before (id uuid primary key, h text not null);
"""
ROW_HASH = "md5(row(a.title, a.summary, a.content, a.licence, a.content_hash, a.status)::text)"
COUNT = f"""
select (select count(*) from public.pending_before b where not exists (select 1 from public.olo_atoms a where a.id = b.id)),
       (select count(*) from public.pending_before b join public.olo_atoms a on a.id = b.id where {ROW_HASH} <> b.h);
"""
REMEMBER = f"truncate public.pending_before; insert into public.pending_before select a.id, {ROW_HASH} from public.olo_atoms a;"


def cleanup_files(folder):
    """(files that change atoms, other files), both in number order, from sql/010 on."""
    changing, other = [], []
    for path in sorted(glob.glob(os.path.join(folder, "[0-9][0-9][0-9]_*.sql"))):
        if int(os.path.basename(path)[:3]) < FIRST:
            continue
        with open(path, encoding="utf-8") as f:
            (changing if TOUCHES_ATOMS.search(f.read()) else other).append(path)
    return changing, other


def is_local(dsn):
    """True when a DSN is a postgresql:// address on this machine. Anything else is refused, service files and key=value forms included."""
    u = urllib.parse.urlsplit(dsn)
    if u.scheme not in ("postgresql", "postgres") or u.query:
        return False
    return u.netloc.rsplit("@", 1)[-1].count(",") == 0 and (u.hostname or "") in ("localhost", "127.0.0.1", "::1")


def read_live():
    """Every atom through olo_export. Rows written together share one created_at, so the last group of a full page is read again."""
    with open(os.path.join(ROOT, "examples", "graph-export.mjs"), encoding="utf-8") as f:
        key = re.search(r"const ANON = '([^']+)'", f.read()).group(1)  # the public read key of the README examples
    atoms, after = {}, "1970-01-01"
    while True:
        req = urllib.request.Request(EXPORT, data=json.dumps({"p_after": after, "p_limit": 500}).encode(),
                                     headers={"Content-Type": "application/json", "apikey": key, "Authorization": "Bearer " + key})
        with urllib.request.urlopen(req, timeout=60) as r:
            page = json.load(r)
        rows = page["atoms"]
        atoms.update((a["id"], a) for a in rows)
        if len(rows) < 500 or not page.get("next_after"):
            return list(atoms.values())
        whole = [a["created_at"] for a in rows if a["created_at"] != page["next_after"]]
        after = whole[-1] if whole else page["next_after"]


def psql(dsn, *args, stdin=None):
    r = subprocess.run(["psql", "-X", "-q", "-At", "-v", "ON_ERROR_STOP=1", "-d", dsn, *args], input=stdin, capture_output=True, text=True)
    if r.returncode:
        raise RuntimeError(r.stderr.strip()[-2000:])
    return r.stdout


def load(dsn, atoms):
    if psql(dsn, "-c", "select to_regclass('public.olo_atoms')").strip():
        raise RuntimeError("the database already holds olo_atoms; give an empty one")
    psql(dsn, stdin=SCHEMA)
    slugs = sorted({a["source"] for a in atoms})
    psql(dsn, stdin="insert into public.olo_sources (slug) values " + ", ".join("('" + s.replace("'", "''") + "')" for s in slugs) + ";")
    ids = dict(line.split("|") for line in psql(dsn, "-c", "select slug, id from public.olo_sources").splitlines())
    with tempfile.TemporaryDirectory() as tmp:
        path = os.path.join(tmp, "atoms.csv")
        with open(path, "w", encoding="utf-8", newline="") as f:
            w = csv.writer(f)
            for a in atoms:
                row = {**a, "source_id": ids[a["source"]], "authors": array_literal(a.get("authors"))}
                w.writerow(["\\N" if row.get(c) is None else row[c] for c in COLUMNS])
        psql(dsn, "-c", f"\\copy public.olo_atoms ({', '.join(COLUMNS)}) from '{path}' with (format csv, null '\\N')")


def array_literal(values):
    if values is None:
        return None
    return "{" + ",".join('"' + str(v).replace("\\", "\\\\").replace('"', '\\"') + '"' for v in values) + "}"


def check(dsn, files):
    """[(path, deleted, rewritten)] for each file, run in order on the copy."""
    out = []
    psql(dsn, stdin=REMEMBER)
    for path in files:
        psql(dsn, "-f", path)
        deleted, rewritten = map(int, psql(dsn, stdin=COUNT).strip().split("|"))
        out.append((path, deleted, rewritten))
        if deleted or rewritten:
            psql(dsn, stdin=REMEMBER)
    return out


def bundle(paths):
    parts = ["-- Written by scripts/sql_pending.py: the cleanup files that still change atoms on the live Commons, in order.\n"
             "-- Each is an unchanged copy of the file in sql/ and is safe to run again.\n"]
    for p in paths:
        with open(p, encoding="utf-8") as f:
            parts.append(f"\n-- ===== sql/{os.path.basename(p)} =====\n\n{f.read().rstrip()}\n")
    return "".join(parts)


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--dsn", required=True, help="an empty Postgres database on this machine")
    ap.add_argument("--atoms", help="JSON file with an 'atoms' list instead of reading the live export")
    ap.add_argument("--sql", default=os.path.join(ROOT, "sql"))
    ap.add_argument("--bundle", help="write the pending files to this path as one file")
    a = ap.parse_args(argv)
    if not is_local(a.dsn):
        ap.error("--dsn must be a postgresql:// address on localhost: these files must never run against the live project from here")
    if a.atoms:
        with open(a.atoms, encoding="utf-8") as f:
            atoms = json.load(f)["atoms"]
    else:
        atoms = read_live()
    load(a.dsn, atoms)
    changing, other = cleanup_files(a.sql)
    results = check(a.dsn, changing)
    pending = [p for p, d, r in results if d or r]
    print(f"{len(atoms)} atoms read, {len(changing)} cleanup files run on a local copy, {len(pending)} still have work to do:")
    for p, d, r in results:
        if d or r:
            print(f"  sql/{os.path.basename(p)}: {d} deleted, {r} rewritten")
    print("Not checked (they change no atom): " + ", ".join(os.path.basename(p)[:3] for p in other))
    if a.bundle and pending:
        with open(a.bundle, "w", encoding="utf-8") as f:
            f.write(bundle(pending))
    return 0


if __name__ == "__main__":
    sys.exit(main())
