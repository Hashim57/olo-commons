"""Unit tests for the pure helpers in zeus/train_mlx.py (no MLX needed)."""
import os, sys

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
import train_mlx as tm  # noqa: E402


def test_last_checkpoint_picks_newest_numbered_adapter(tmp_path):
    assert tm.last_checkpoint(str(tmp_path / "missing")) == (0, None)
    assert tm.last_checkpoint(str(tmp_path)) == (0, None)
    for n in ("0000100", "0000200", "0000250x"):
        (tmp_path / f"{n}_adapters.safetensors").write_text("w")
    (tmp_path / "adapters.safetensors").write_text("w")
    it, path = tm.last_checkpoint(str(tmp_path))
    assert it == 200 and path.endswith("0000200_adapters.safetensors")


def test_to_mlx_can_leave_out_rows_longer_than_the_sequence_limit(tmp_path):
    import json as _json
    data = tmp_path / "data"
    data.mkdir()
    short = {"claim": "c", "passages": [{"id": "p1", "source": "s", "text": "short passage"}], "label": "not_covered", "evidence": [], "rationale": "r"}
    long_ = dict(short, passages=[{"id": "p1", "source": "s", "text": "x" * 5000}])
    (data / "train.jsonl").write_text(_json.dumps(short) + "\n" + _json.dumps(long_) + "\n")
    (data / "eval.jsonl").write_text(_json.dumps(short) + "\n")
    counts = tm.to_mlx(str(data), str(tmp_path / "mlx"), max_chars=1536 * tm.CHARS_PER_TOKEN)
    assert counts == {"train": 1, "valid": 1, "dropped_long": 1}
    assert tm.to_mlx(str(data), str(tmp_path / "mlx2")) == {"train": 2, "valid": 1}
