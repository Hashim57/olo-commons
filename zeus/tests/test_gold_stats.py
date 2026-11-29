"""Unit tests for zeus/gold_stats.py. Run with: python3 -m pytest zeus/tests"""
import json, os, sys

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
import gold_stats as gs  # noqa: E402

GOLD_DIR = os.path.join(os.path.dirname(__file__), "..", "data", "gold")


def passage(pid, text, source="wikipedia"):
    return {"id": pid, "source": source, "url": f"https://example.org/{pid}", "text": text}


def example(label, claim, evidence, passages):
    return {"claim": claim, "passages": passages, "label": label, "evidence": evidence, "rationale": "because"}


def test_counts_labels_sources_positions_and_copied_claims(tmp_path):
    p1 = passage("a1", "The library opened in 1902. It holds more than two million volumes.")
    p2 = passage("b2", "The Danube flows east through ten countries.", source="wikinews")
    rows = [
        # supported, quote in the first passage, claim copied word for word (case and final stop aside)
        example("supported", "the library opened in 1902", [{"passage": "a1", "quote": "The library opened in 1902"}], [p1, p2]),
        # supported, two quotes, the first in the second passage, claim not copied
        example("supported", "The Danube crosses ten countries and the library holds two million books.",
                [{"passage": "b2", "quote": "flows east through ten countries"}, {"passage": "a1", "quote": "two million volumes"}], [p1, p2]),
        # contradicted, quote in the second passage
        example("contradicted", "The Danube flows west.", [{"passage": "b2", "quote": "flows east"}], [p1, p2]),
        # not covered, three passages
        example("not_covered", "The library closed in 1950.", [], [p1, p2, passage("c3", "A third passage about something else entirely.")]),
    ]
    f = tmp_path / "gold-2026-11-29.jsonl"
    f.write_text("\n".join(json.dumps(r) for r in rows) + "\nnot json\n", encoding="utf-8")
    examples, invalid = gs.load([str(f)])
    assert len(examples) == 4 and invalid == 1
    st = gs.stats_for(examples)
    assert st["lines"] == 4
    assert st["by_label"] == {"supported": 2, "contradicted": 1, "not_covered": 1}
    assert st["by_evidence_source"] == {"wikipedia": 2, "wikinews": 2}
    assert st["by_passage_count"] == {2: 3, 3: 1}
    assert st["evidence_items"] == {"1": 2, "2+": 1}
    assert st["evidence_position"] == {"first": 1, "second": 2}
    assert st["supported"] == 2 and st["claim_copied"] == 1
    assert st["by_month"] == {"2026-11": 4}
    text = gs.as_text(st, 1, invalid)
    assert "4 valid line(s) in 1 file(s), 1 invalid line(s) left out" in text
    assert "supported claims copied verbatim from a passage: 1 of 2" in text


def test_invalid_examples_are_left_out(tmp_path):
    bad = example("contradicted", "Something is wrong here.", [{"passage": "zz", "quote": "nowhere"}], [passage("a1", "Text one is here."), passage("b2", "Text two is here.")])
    f = tmp_path / "x.jsonl"
    f.write_text(json.dumps(bad) + "\n", encoding="utf-8")
    examples, invalid = gs.load([str(f)])
    assert examples == [] and invalid == 1
    st = gs.stats_for(examples)
    assert st["lines"] == 0 and st["supported"] == 0
    assert "0 valid line(s)" in gs.as_text(st, 1, invalid)


def test_repository_gold_set_counts():
    """Every gold file in the repository is valid, so the counts cover all of them. Read on 29 November 2026 (460
    lines): 306 of 353 first quotes sat in the first passage, a position shortcut the serving view halves at
    training time by shuffling (recipe.serving_view) and that new gold files should not add to; no supported
    claim was copied verbatim from its passage. The bounds below hold those two readings, loosely."""
    paths = sorted(os.path.join(GOLD_DIR, p) for p in os.listdir(GOLD_DIR) if p.endswith(".jsonl"))
    examples, invalid = gs.load(paths)
    assert invalid == 0
    st = gs.stats_for(examples)
    assert st["lines"] == len(examples) >= 400
    assert set(st["by_label"]) == {"supported", "contradicted", "not_covered"}
    assert st["evidence_position"]["second"] + st["evidence_position"]["later"] >= 0.1 * sum(st["evidence_position"].values())
    assert st["claim_copied"] <= 0.25 * st["supported"]
