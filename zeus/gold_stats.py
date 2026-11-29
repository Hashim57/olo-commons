#!/usr/bin/env python3
"""What the hand-written gold set is made of.

The gold lines are the part of Zeus's data that a person wrote, and the data
card describes them in words. This script counts them, so the description can
carry numbers and so a drift shows: a month of contradictions all on the first
passage, or supported claims that copy their passage word for word, teaches a
shortcut the same way rule-made rows do.

  python3 zeus/gold_stats.py             # the whole gold directory, as text
  python3 zeus/gold_stats.py --json      # the same as one JSON object
  python3 zeus/gold_stats.py a.jsonl b.jsonl

Counts, over the valid lines only (validate_gold.py decides validity):
  by_label            supported / contradicted / not_covered
  by_evidence_source  the source of the passage each evidence item quotes
  by_passage_count    how many passages an example shows
  evidence_items      1, 2 or more quotes per supported or contradicted line
  evidence_position   which passage (first, second, later) the first quote is in
  claim_copied        supported claims that are an exact substring of a passage
  by_month            lines per file date (gold-YYYY-MM-DD.jsonl)
No network, no dependencies beyond the standard library.
"""
import argparse
import collections
import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import validate_gold as vg  # noqa: E402

GOLD_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "data", "gold")
DATE_RE = re.compile(r"gold-(\d{4}-\d{2})-\d{2}")


def normalise(s):
    """Lower case, one space between words, no punctuation at the end: the match claim_copied uses."""
    return re.sub(r"\s+", " ", str(s or "").strip().rstrip(".!?")).lower()


def stats_for(examples):
    """Counts over a list of (file_name, example) pairs; every example is assumed valid."""
    st = {
        "lines": len(examples),
        "by_label": collections.Counter(),
        "by_evidence_source": collections.Counter(),
        "by_passage_count": collections.Counter(),
        "evidence_items": collections.Counter(),
        "evidence_position": collections.Counter(),
        "claim_copied": 0,
        "supported": 0,
        "by_month": collections.Counter(),
    }
    for name, ex in examples:
        st["by_label"][ex["label"]] += 1
        st["by_passage_count"][len(ex["passages"])] += 1
        m = DATE_RE.search(os.path.basename(name))
        st["by_month"][m.group(1) if m else "undated"] += 1
        by_id = {p["id"]: p for p in ex["passages"]}
        order = [p["id"] for p in ex["passages"]]
        ev = ex.get("evidence") or []
        if ev:
            st["evidence_items"]["1" if len(ev) == 1 else "2+"] += 1
            pos = order.index(ev[0]["passage"])
            st["evidence_position"]["first" if pos == 0 else "second" if pos == 1 else "later"] += 1
            for e in ev:
                st["by_evidence_source"][by_id[e["passage"]].get("source", "?")] += 1
        if ex["label"] == "supported":
            st["supported"] += 1
            c = normalise(ex["claim"])
            if any(c and c in normalise(p["text"]) for p in ex["passages"]):
                st["claim_copied"] += 1
    return st


def load(paths):
    """(valid examples as (path, example) pairs, number of invalid lines)."""
    examples, invalid = [], 0
    for path in paths:
        with open(path, encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if not line:
                    continue
                try:
                    ex = json.loads(line)
                except json.JSONDecodeError:
                    invalid += 1
                    continue
                if vg.check_example(ex):
                    invalid += 1
                    continue
                examples.append((path, ex))
    return examples, invalid


def as_text(st, files, invalid):
    out = [f"gold: {st['lines']} valid line(s) in {files} file(s)" + (f", {invalid} invalid line(s) left out" if invalid else "")]

    def row(title, counter, order=None):
        keys = order or sorted(counter, key=lambda k: (-counter[k], str(k)))
        out.append(f"  {title}: " + ", ".join(f"{k} {counter[k]}" for k in keys if counter[k]))

    row("by label", st["by_label"], ["supported", "contradicted", "not_covered"])
    row("evidence source", st["by_evidence_source"])
    row("passages shown", st["by_passage_count"], sorted(st["by_passage_count"]))
    row("evidence items", st["evidence_items"], ["1", "2+"])
    row("first quote in passage", st["evidence_position"], ["first", "second", "later"])
    if st["supported"]:
        out.append(f"  supported claims copied verbatim from a passage: {st['claim_copied']} of {st['supported']}")
    row("by month", st["by_month"], sorted(st["by_month"]))
    return "\n".join(out)


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("paths", nargs="*")
    ap.add_argument("--json", action="store_true")
    a = ap.parse_args(argv[1:])
    paths = a.paths or (sorted(os.path.join(GOLD_DIR, p) for p in os.listdir(GOLD_DIR) if p.endswith(".jsonl")) if os.path.isdir(GOLD_DIR) else [])
    examples, invalid = load(paths)
    st = stats_for(examples)
    if a.json:
        st = {k: (dict(v) if isinstance(v, collections.Counter) else v) for k, v in st.items()}
        st.update({"files": len(paths), "invalid": invalid})
        print(json.dumps(st, indent=1, sort_keys=True))
    else:
        print(as_text(st, len(paths), invalid))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
