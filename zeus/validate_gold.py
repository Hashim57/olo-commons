#!/usr/bin/env python3
"""Validate the hand-written gold examples in zeus/data/gold/*.jsonl.

Gold lines are the highest-value training data Zeus has, and they are also the
easiest to get subtly wrong: an evidence quote that is not in its passage, a
passage id that no passage carries, a not_covered example with evidence. Those
mistakes do not crash training; they quietly teach the model the wrong thing
and corrupt the evidence-hit metric. This script refuses them.

  python3 zeus/validate_gold.py            # validate zeus/data/gold, exit 1 on any problem
  python3 zeus/validate_gold.py path.jsonl # validate one file (or several)

Checks, per line: valid JSON object; claim, passages, label, evidence and
rationale present; label one of supported, contradicted, not_covered; at least
two passages, each with a unique id and a source, url and non-empty text;
evidence a list of {passage, quote} where the passage id exists and the quote
is an exact substring of that passage's text; supported and contradicted carry
at least one evidence item, not_covered carries none; no claim repeated inside
one file; no evidence quoted from an atom of the eval split (see eval_atom).
Per file, for gold files dated 2026-11-30 or later with at least five lines
that carry evidence: the first quote may sit in the first passage in at most
60 percent of them (see first_passage_share). gold_stats.py found on
2026-11-29 that 87 percent of the set's evidence sat in the first passage, a
position the model can learn instead of reading; older files are counted but
not refused, so the history stays as it was written. For gold files dated
2026-12-04 or later, every passage must carry a full atom_id whose first eight
characters are the passage id (see provenance_problems): the eval-split guard
can only place a passage whose atom it knows, so a line that left the id off
could quote an eval atom unnoticed.
Also runnable from CI; no network.
"""
import hashlib
import json
import os
import re
import sys

LABELS = ("supported", "contradicted", "not_covered")
REQUIRED = ("claim", "passages", "label", "evidence", "rationale")
PASSAGE_KEYS = ("id", "source", "url", "text")
# build_dataset.py's --eval-share default; tests/test_validate_gold.py checks the two agree.
EVAL_SHARE = 0.1


def eval_atom(atom_id, eval_share=EVAL_SHARE):
    """True when build_dataset.stable_split puts this atom in the eval split. Every gold file trains, so a gold
    line whose evidence is an eval atom teaches the model a sentence that eval.jsonl, eval2.jsonl or eval3.jsonl
    then scores it on. Found on 2026-11-20: three gold lines (written 24, 25 and 28 October) quoted atoms that
    the current eval splits hold. Copied here, not imported, so this script stays free of build_dataset's
    dependencies."""
    if not isinstance(atom_id, str) or len(atom_id) < 32:
        return False  # only a full atom id can be placed; the 8-character passage id cannot
    return int(hashlib.sha256(atom_id.encode()).hexdigest()[:8], 16) / 0xFFFFFFFF < eval_share


def check_example(ex):
    """Return a list of problems with one example (empty when it is valid)."""
    bad = []
    if not isinstance(ex, dict):
        return ["line is not a JSON object"]
    for k in REQUIRED:
        if k not in ex:
            bad.append(f"missing key {k}")
    if bad:
        return bad
    if not isinstance(ex["claim"], str) or len(ex["claim"].strip()) < 10:
        bad.append("claim must be a sentence of at least 10 characters")
    if ex["label"] not in LABELS:
        bad.append(f"label {ex['label']!r} not in {LABELS}")
    if not isinstance(ex["rationale"], str) or not ex["rationale"].strip():
        bad.append("rationale must be a non-empty string")
    ps = ex["passages"]
    if not isinstance(ps, list) or len(ps) < 2:
        bad.append("need at least two passages")
        ps = ps if isinstance(ps, list) else []
    texts, ids, eval_ids = {}, set(), set()
    for i, p in enumerate(ps):
        if not isinstance(p, dict):
            bad.append(f"passage {i} is not an object")
            continue
        for k in PASSAGE_KEYS:
            if not isinstance(p.get(k), str) or not p.get(k).strip():
                bad.append(f"passage {i} lacks {k}")
        pid = p.get("id")
        if pid in ids:
            bad.append(f"passage id {pid!r} repeated")
        ids.add(pid)
        if isinstance(p.get("url"), str) and not p["url"].startswith("https://"):
            bad.append(f"passage {pid!r} url is not https")
        texts[pid] = p.get("text") or ""
        if eval_atom(p.get("atom_id")):
            eval_ids.add(pid)
    ev = ex["evidence"]
    if not isinstance(ev, list):
        bad.append("evidence must be a list")
        ev = []
    if ex["label"] == "not_covered" and ev:
        bad.append("not_covered must have empty evidence")
    if ex["label"] in ("supported", "contradicted") and not ev:
        bad.append(f"{ex['label']} needs at least one evidence item")
    for j, e in enumerate(ev):
        if not isinstance(e, dict) or not isinstance(e.get("passage"), str) or not isinstance(e.get("quote"), str):
            bad.append(f"evidence {j} must be an object with passage and quote strings")
            continue
        if e["passage"] not in texts:
            bad.append(f"evidence {j} names passage {e['passage']!r} which is not in passages")
        elif not e["quote"].strip():
            bad.append(f"evidence {j} quote is empty")
        elif e["quote"] not in texts[e["passage"]]:
            bad.append(f"evidence {j} quote is not an exact substring of passage {e['passage']!r}")
        elif e["passage"] in eval_ids:
            bad.append(f"evidence {j} quotes passage {e['passage']!r}, an atom of the eval split (it would train on what eval scores)")
    return bad


# Files named gold-<date>.jsonl from this date on are refused when too much of their evidence sits in the first
# passage; the share and the smallest file the rule applies to are below. Older files are left as written.
POSITION_RULE_FROM = "2026-11-30"
FIRST_PASSAGE_MAX_SHARE = 0.6
POSITION_MIN_LINES = 5


def first_passage_share(examples):
    """(lines with evidence, lines whose first quote is in the first passage) over valid examples."""
    with_evidence = in_first = 0
    for ex in examples:
        ev = ex.get("evidence") or []
        ps = ex.get("passages") or []
        if not ev or not ps or not isinstance(ps[0], dict):
            continue
        with_evidence += 1
        if ev[0].get("passage") == ps[0].get("id"):
            in_first += 1
    return with_evidence, in_first


# Files named gold-<date>.jsonl from this date on must carry a full atom id on every passage, the first eight
# characters of which are the passage id. eval_atom (above) can only place a passage whose atom_id it has, so a
# line that left atom_id off could quote an eval atom and pass; every one of the 1,079 passages in the 42 files
# of 2026-12-04 carries it, so from now on its absence is a mistake, not a choice. Imported corpora and eval3
# are checked by check_example alone and have no Commons atom to name, so the rule lives in check_file.
PROVENANCE_RULE_FROM = "2026-12-04"
ATOM_ID_RE = re.compile(r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$")


def provenance_problems(ex):
    """Problems with the atom ids of one example's passages (empty when every passage names its atom)."""
    bad = []
    for i, p in enumerate(ex.get("passages") or []):
        if not isinstance(p, dict):
            continue
        atom = p.get("atom_id")
        if not isinstance(atom, str) or not ATOM_ID_RE.match(atom):
            bad.append(f"passage {i} ({p.get('id')!r}) lacks a full atom_id, so the eval-split guard cannot place it")
        elif not isinstance(p.get("id"), str) or atom[:8] != p["id"]:
            bad.append(f"passage {i} id {p.get('id')!r} is not the first eight characters of its atom_id {atom!r}")
    return bad


def provenance_applies(path):
    """True for gold-<date>.jsonl files dated PROVENANCE_RULE_FROM or later."""
    date = file_date(path)
    return date is not None and date >= PROVENANCE_RULE_FROM


def file_date(path):
    """The date in a gold-YYYY-MM-DD[suffix].jsonl name, or None for any other name."""
    m = re.match(r"gold-(\d{4}-\d{2}-\d{2})", os.path.basename(path))
    return m.group(1) if m else None


def position_problem(path, examples):
    """A file-level problem string when the position rule applies and the file breaks it, else None."""
    date = file_date(path)
    if date is None or date < POSITION_RULE_FROM:
        return None
    with_evidence, in_first = first_passage_share(examples)
    if with_evidence < POSITION_MIN_LINES:
        return None
    share = in_first / with_evidence
    if share <= FIRST_PASSAGE_MAX_SHARE:
        return None
    return (f"file: the first quote is in the first passage in {in_first} of {with_evidence} lines with evidence "
            f"({share:.0%}); at most {FIRST_PASSAGE_MAX_SHARE:.0%} from {POSITION_RULE_FROM} on, so swap the passage order in some")


def check_file(path):
    """Return (number of valid examples, list of 'line N: problem' strings, plus one 'file: ...' string when the
    whole file breaks the evidence position rule). Dated files from PROVENANCE_RULE_FROM on must also name the
    atom behind every passage (provenance_problems)."""
    problems, n_ok, seen, valid = [], 0, set(), []
    with open(path, encoding="utf-8") as f:
        for n, line in enumerate(f, 1):
            line = line.strip()
            if not line:
                continue
            try:
                ex = json.loads(line)
            except json.JSONDecodeError as err:
                problems.append(f"line {n}: not JSON ({err.msg})")
                continue
            bad = check_example(ex)
            if not bad and provenance_applies(path):
                bad = provenance_problems(ex)
            if not bad and isinstance(ex, dict):
                key = (ex["claim"].strip().lower(), ex["label"])
                if key in seen:
                    bad = ["same claim and label already in this file"]
                seen.add(key)
            if bad:
                problems.extend(f"line {n}: {b}" for b in bad)
            else:
                n_ok += 1
                valid.append(ex)
    pos = position_problem(path, valid)
    if pos:
        problems.append(pos)
    return n_ok, problems


def main(argv):
    paths = argv[1:]
    if not paths:
        gold = os.path.join(os.path.dirname(os.path.abspath(__file__)), "data", "gold")
        paths = sorted(os.path.join(gold, p) for p in os.listdir(gold) if p.endswith(".jsonl")) if os.path.isdir(gold) else []
    total, failed = 0, 0
    for p in paths:
        n_ok, problems = check_file(p)
        total += n_ok
        for msg in problems:
            print(f"{p}: {msg}")
        failed += len(problems)
        print(f"{p}: {n_ok} valid example(s)" + (f", {len(problems)} problem(s)" if problems else ""))
    print(f"gold: {total} valid example(s) in {len(paths)} file(s)")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
