"""Unit tests for zeus/validate_gold.py. Run with: python3 -m pytest zeus/tests
Also validates every gold file that is actually in the repository."""
import json, os, sys

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
import validate_gold as vg  # noqa: E402

GOLD_DIR = os.path.join(os.path.dirname(__file__), "..", "data", "gold")


def passage(pid, text, source="wikipedia"):
    return {"id": pid, "source": source, "url": f"https://example.org/{pid}", "text": text}


def good(label="supported"):
    ex = {"claim": "The library opened in 1902 and holds two million volumes.",
          "passages": [passage("a1", "The library opened in 1902. It holds more than two million volumes."), passage("b2", "The Danube flows east through ten countries.")],
          "label": label, "evidence": [{"passage": "a1", "quote": "The library opened in 1902"}], "rationale": "The first passage states it."}
    if label == "not_covered":
        ex["evidence"] = []
    return ex


def test_valid_examples_pass():
    assert vg.check_example(good()) == []
    assert vg.check_example(good("contradicted")) == []
    assert vg.check_example(good("not_covered")) == []


def test_missing_keys_and_bad_label():
    ex = good()
    del ex["rationale"]
    assert any("rationale" in p for p in vg.check_example(ex))
    ex = good()
    ex["label"] = "maybe"
    assert any("label" in p for p in vg.check_example(ex))
    assert vg.check_example("not an object") == ["line is not a JSON object"]


def test_evidence_must_quote_its_passage_exactly():
    ex = good()
    ex["evidence"][0]["quote"] = "The library opened in 1903"
    assert any("exact substring" in p for p in vg.check_example(ex))
    ex = good()
    ex["evidence"][0]["passage"] = "zz"
    assert any("not in passages" in p for p in vg.check_example(ex))
    ex = good()
    ex["evidence"] = []
    assert any("at least one evidence" in p for p in vg.check_example(ex))
    ex = good("not_covered")
    ex["evidence"] = [{"passage": "a1", "quote": "The library"}]
    assert any("empty evidence" in p for p in vg.check_example(ex))


def test_passages_need_provenance_and_unique_ids():
    ex = good()
    ex["passages"][1]["id"] = "a1"
    assert any("repeated" in p for p in vg.check_example(ex))
    ex = good()
    ex["passages"][1]["url"] = "http://example.org/x"
    assert any("not https" in p for p in vg.check_example(ex))
    ex = good()
    ex["passages"] = ex["passages"][:1]
    assert any("two passages" in p for p in vg.check_example(ex))
    ex = good()
    ex["passages"][0]["text"] = ""
    assert any("lacks text" in p for p in vg.check_example(ex))


def test_check_file_counts_and_reports(tmp_path):
    p = tmp_path / "g.jsonl"
    bad = good()
    bad["evidence"][0]["quote"] = "nope"
    p.write_text("\n".join([json.dumps(good()), "", "{not json", json.dumps(bad), json.dumps(good())]) + "\n", encoding="utf-8")
    n_ok, problems = vg.check_file(str(p))
    assert n_ok == 1
    assert any("line 3: not JSON" in m for m in problems)
    assert any("line 4" in m and "exact substring" in m for m in problems)
    assert any("line 5" in m and "already in this file" in m for m in problems)


def test_repository_gold_files_are_valid():
    if not os.path.isdir(GOLD_DIR):
        return
    for name in sorted(os.listdir(GOLD_DIR)):
        if name.endswith(".jsonl"):
            n_ok, problems = vg.check_file(os.path.join(GOLD_DIR, name))
            assert problems == [], problems
            assert n_ok > 0


def test_evidence_from_an_eval_atom_is_refused():
    import uuid
    import build_dataset as bd
    # find a full atom id of each split under the dataset's own rule
    ids = [str(uuid.UUID(int=i * 7919 + 1)) for i in range(400)]
    ev_id = next(i for i in ids if bd.stable_split(i, vg.EVAL_SHARE) == "eval")
    tr_id = next(i for i in ids if bd.stable_split(i, vg.EVAL_SHARE) == "train")
    ex = good()
    ex["passages"][0]["atom_id"] = tr_id
    assert vg.check_example(ex) == []
    ex["passages"][0]["atom_id"] = ev_id
    assert any("eval split" in p for p in vg.check_example(ex))
    # an eval atom as a distractor, or behind a not_covered line, is not quoted, so it passes
    ex = good()
    ex["passages"][1]["atom_id"] = ev_id
    assert vg.check_example(ex) == []
    # a short id cannot be placed and is never refused for it
    assert not vg.eval_atom(ev_id[:8])


def test_eval_rule_matches_build_dataset():
    import uuid
    import build_dataset as bd
    for i in range(300):
        a = str(uuid.UUID(int=i * 104729 + 3))
        assert vg.eval_atom(a) == (bd.stable_split(a, vg.EVAL_SHARE) == "eval")
    src = open(os.path.join(os.path.dirname(__file__), "..", "build_dataset.py"), encoding="utf-8").read()
    assert f'"--eval-share", type=float, default={vg.EVAL_SHARE})' in src


def swapped(ex):
    """The same example with its passages in the other order (evidence then in the second passage)."""
    out = json.loads(json.dumps(ex))
    out["passages"] = list(reversed(out["passages"]))
    return out


def test_first_passage_share_counts_only_lines_with_evidence():
    exs = [good(), good("contradicted"), swapped(good()), good("not_covered")]
    assert vg.first_passage_share(exs) == (3, 2)
    assert vg.first_passage_share([]) == (0, 0)


def test_position_rule_applies_to_dated_files_from_the_cutover_only():
    mostly_first = [good()] * 4 + [swapped(good())]
    assert vg.position_problem("gold-2026-11-30.jsonl", mostly_first) is not None
    assert vg.position_problem("gold-2027-01-02b.jsonl", mostly_first) is not None
    assert vg.position_problem("gold-2026-11-29.jsonl", mostly_first) is None, "older files stay as written"
    assert vg.position_problem("extra.jsonl", mostly_first) is None, "a name without a date is not dated"
    assert vg.position_problem("gold-2026-11-30.jsonl", mostly_first[:4]) is None, "under five lines with evidence"
    balanced = [good()] * 3 + [swapped(good())] * 2
    assert vg.position_problem("gold-2026-11-30.jsonl", balanced) is None, "60 percent is allowed"
    assert vg.position_problem("gold-2026-11-30.jsonl", [good()] * 3 + [good("not_covered")] * 9) is None, "not_covered lines do not count"


def test_check_file_refuses_a_new_file_that_leans_on_the_first_passage(tmp_path):
    p = tmp_path / "gold-2026-12-01.jsonl"
    p.write_text("\n".join(json.dumps(dict(good(), claim=f"Claim number {i} about the library.")) for i in range(6)) + "\n", encoding="utf-8")
    n_ok, problems = vg.check_file(str(p))
    assert n_ok == 6
    assert len(problems) == 1 and problems[0].startswith("file: the first quote is in the first passage in 6 of 6")
    old = tmp_path / "gold-2026-10-24.jsonl"
    old.write_text(p.read_text(encoding="utf-8"), encoding="utf-8")
    assert vg.check_file(str(old)) == (6, [])
