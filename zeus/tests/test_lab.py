"""The Zeus lab's decisions and clean-up (zeus/lab/lab.py); nothing here needs a Mac."""
import json
import os
import sys

import pytest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "lab"))
import lab  # noqa: E402

AC = "Now drawing from 'AC Power'\n -InternalBattery-0 (id=1)\t100%; charged; 0:00 remaining present: true"
BATTERY = "Now drawing from 'Battery Power'\n -InternalBattery-0 (id=1)\t80%; discharging"
HOUR_NS = str(3600 * 10**9)
PLENTY = str(100 * 1048576)


def test_gate_needs_mains_idle_room_hours_and_one_a_day():
    ok = lab.gate(AC, HOUR_NS, PLENTY, 2, "2026-12-25", "2026-12-26")
    assert ok == (True, "ok")
    assert lab.gate(BATTERY, HOUR_NS, PLENTY, 2, "", "2026-12-26") == (False, "on battery")
    assert lab.gate("", HOUR_NS, PLENTY, 2, "", "2026-12-26")[0] is False
    assert lab.gate(AC, str(60 * 10**9), PLENTY, 2, "", "2026-12-26")[1].startswith("the Mac is in use")
    assert lab.gate(AC, "", PLENTY, 2, "", "2026-12-26")[0] is False
    assert lab.gate(AC, HOUR_NS, str(5 * 1048576), 2, "", "2026-12-26")[1].startswith("only 5 GB free")
    assert lab.gate(AC, HOUR_NS, PLENTY, 14, "", "2026-12-26")[1].startswith("outside the allowed hours")
    assert lab.gate(AC, HOUR_NS, PLENTY, 2, "2026-12-26", "2026-12-26") == (False, "already ran today")


def test_hours_window_wraps_past_midnight():
    assert lab.in_hours(0, "0-7") and lab.in_hours(6, "0-7") and not lab.in_hours(7, "0-7")
    assert lab.in_hours(23, "22-6") and lab.in_hours(5, "22-6") and not lab.in_hours(12, "22-6")
    assert lab.in_hours(13, "") and lab.in_hours(13, "0-24") and not lab.in_hours(13, "5-5")
    with pytest.raises(ValueError):
        lab.in_hours(3, "night")


def plan():
    with open(os.path.join(os.path.dirname(__file__), "..", "lab", "plan.json"), encoding="utf-8") as f:
        return json.load(f)


def test_the_plan_in_the_repo_is_valid_and_names_are_unique():
    entries = [lab.check_entry(e) for e in plan()]
    assert len({e["name"] for e in entries}) == len(entries) >= 3
    assert all(e["base"].startswith("mlx-community/") for e in entries)


def test_next_takes_the_first_unfinished_entry_that_fits_then_repeats_with_a_new_seed():
    p = plan()
    first = lab.next_experiment(p, [], 16)
    assert first["name"] == "qwen15-baseline" and first["seed"] == 0
    assert lab.next_experiment(p, ["qwen15-baseline"], 16)["name"] == "qwen15-lr3e5"
    # an 8 GB Mac skips the entries that ask for more
    assert lab.next_experiment(p, [], 8)["name"] == "qwen05-baseline"
    assert lab.next_experiment(p, [], 4) is None
    names = [e["name"] for e in p]
    again = lab.next_experiment(p, names, 64)
    assert again["name"] == "qwen15-baseline-r2" and again["seed"] == 2
    assert lab.next_experiment(p, names + ["qwen15-baseline-r2"], 64)["name"] == "qwen15-lr3e5-r2"


def test_train_args_are_what_train_mlx_reads():
    args = lab.train_args(lab.next_experiment(plan(), [], 16))
    assert args[:2] == ["--base", "mlx-community/Qwen2.5-1.5B-Instruct-4bit"]
    assert args[args.index("--lr") + 1] == "1e-05" and args[-3:] == ["--seed", "0", "--skip-over-length"]


def test_bad_plan_values_are_refused_before_they_reach_a_command_line():
    for bad in ({"name": "x; rm -rf ~", "base": "a/b"}, {"name": "ok", "base": "a/b --out /"}, {"name": "ok", "base": "a/b", "iters": 0}):
        with pytest.raises(ValueError):
            lab.check_entry(bad)


def test_done_counts_only_ok_results(tmp_path):
    (tmp_path / "2026-12-26-qwen15-baseline.json").write_text(json.dumps({"status": "ok"}))
    (tmp_path / "2026-12-27-qwen15-lr3e5.json").write_text(json.dumps({"status": "failed"}))
    (tmp_path / "2026-12-28-qwen05-baseline-r2.json").write_text(json.dumps({"status": "ok"}))
    (tmp_path / "notes.json").write_text("{}")
    assert lab.done_names(str(tmp_path)) == ["qwen15-baseline", "qwen05-baseline-r2"]
    assert lab.done_names(str(tmp_path / "missing")) == []


def test_record_keeps_measured_numbers_only(tmp_path):
    e = lab.next_experiment(plan(), [], 16)
    out = tmp_path / "out"
    out.mkdir()
    (out / "eval.json").write_text(json.dumps({"label_accuracy": 0.8, "n": 200}))
    (out / "train_summary.json").write_text(json.dumps({"minutes": 31.0}))
    meta = tmp_path / "meta.json"
    meta.write_text(json.dumps({"train": 100, "train_total": 120, "from": "live", "atoms": 7}))
    path = lab.record(str(tmp_path / "results"), e, "ok", str(out), str(meta), "2026-12-26", "Apple M3 Pro", 18, "abc1234", 12, "log")
    got = json.loads(open(path, encoding="utf-8").read())
    assert os.path.basename(path) == "2026-12-26-qwen15-baseline.json"
    assert got["status"] == "ok" and got["eval"]["label_accuracy"] == 0.8 and got["train_summary"]["minutes"] == 31.0
    assert got["machine"] == {"chip": "Apple M3 Pro", "memory_gb": 18} and got["paused_minutes"] == 12
    assert got["dataset"] == {"train": 100, "train_total": 120, "from": "live"} and "log_tail" not in got
    # a stopped run carries no numbers even if a stale eval.json is lying about
    path = lab.record(str(tmp_path / "results"), e, "time_limit", str(out), str(meta), "2026-12-27", "", 18, "", 0, "x" * 5000)
    got = json.loads(open(path, encoding="utf-8").read())
    assert got["eval"] is None and got["train_summary"] is None and len(got["log_tail"]) == 2000
    # "ok" without an eval.json is a failure, not a result
    path = lab.record(str(tmp_path / "results"), e, "ok", str(tmp_path / "nothing"), str(meta), "2026-12-28", "", 18, "", 0, "")
    assert json.loads(open(path, encoding="utf-8").read())["status"] == "failed"


def make_lab(tmp_path):
    root = tmp_path / "zeus-lab"
    (root / "olo-commons" / "zeus" / "out" / "lab-qwen15-baseline").mkdir(parents=True)
    (root / "olo-commons" / "zeus" / "out" / "lab-qwen15-baseline" / "adapters.safetensors").write_bytes(b"w" * 4000)
    (root / "olo-commons" / "zeus" / "out" / "zeus-v60").mkdir()
    (root / "olo-commons" / "zeus" / "out" / "zeus-v60" / "eval.json").write_text("{}")
    (root / "olo-commons" / "zeus" / "data" / "mlx").mkdir(parents=True)
    (root / "olo-commons" / "zeus" / "data" / "mlx" / "train.jsonl").write_bytes(b"d" * 1000)
    (root / "olo-commons" / "zeus" / "data" / "train.jsonl").write_bytes(b"d" * 500)
    (root / "olo-commons" / "zeus" / "data" / "gold").mkdir()
    (root / "olo-commons" / "zeus" / "data" / "gold" / "gold-2026-12-18.jsonl").write_text("{}")
    for model in ("models--mlx-community--Qwen2.5-1.5B-Instruct-4bit", "models--mlx-community--Qwen2.5-0.5B-Instruct-4bit"):
        (root / "hf-cache" / "hub" / model).mkdir(parents=True)
        (root / "hf-cache" / "hub" / model / "weights").write_bytes(b"m" * 2000)
    (root / "venv").mkdir()
    (root / "venv" / "python").write_text("x")
    (root / "results-repo" / "results").mkdir(parents=True)
    (root / "results-repo" / "results" / "2026-12-26-qwen15-baseline.json").write_text("{}")
    (root / "lab.log").write_bytes(b"a" * 3000 + b"TAIL")
    return root


def test_clean_removes_run_leftovers_and_keeps_the_rest(tmp_path):
    root = make_lab(tmp_path)
    (root / lab.MARKER).write_text("")
    got = lab.clean(str(root), keep_base="mlx-community/Qwen2.5-1.5B-Instruct-4bit", log_cap_kb=1)
    z = root / "olo-commons" / "zeus"
    assert not (z / "out" / "lab-qwen15-baseline").exists() and not (z / "data" / "mlx").exists() and not (z / "data" / "train.jsonl").exists()
    assert not (root / "hf-cache" / "hub" / "models--mlx-community--Qwen2.5-0.5B-Instruct-4bit").exists()
    assert (root / "hf-cache" / "hub" / "models--mlx-community--Qwen2.5-1.5B-Instruct-4bit" / "weights").exists()
    assert (z / "out" / "zeus-v60" / "eval.json").exists() and (z / "data" / "gold" / "gold-2026-12-18.jsonl").exists()
    assert (root / "venv" / "python").exists() and (root / "results-repo" / "results" / "2026-12-26-qwen15-baseline.json").exists()
    log = (root / "lab.log").read_bytes()
    assert len(log) == 1024 and log.endswith(b"TAIL")
    assert got["freed_bytes"] == 4000 + 1000 + 500 + 2000 + (3004 - 1024)
    # a second pass finds nothing to do
    assert lab.clean(str(root), keep_base="mlx-community/Qwen2.5-1.5B-Instruct-4bit", log_cap_kb=1) == {"freed_bytes": 0, "removed": []}


def test_clean_refuses_a_folder_that_is_not_a_lab(tmp_path):
    root = make_lab(tmp_path)
    with pytest.raises(SystemExit):
        lab.clean(str(root))
    assert (root / "olo-commons" / "zeus" / "out" / "lab-qwen15-baseline" / "adapters.safetensors").exists()


def test_clean_does_not_follow_a_link_out_of_the_lab(tmp_path):
    root = make_lab(tmp_path)
    (root / lab.MARKER).write_text("")
    outside = tmp_path / "precious"
    outside.mkdir()
    (outside / "thesis.txt").write_text("keep me")
    os.symlink(str(outside), str(root / "olo-commons" / "zeus" / "out" / "lab-link"))
    lab.clean(str(root))
    assert (outside / "thesis.txt").read_text() == "keep me"


def test_cli_next_and_gate(tmp_path, capsys):
    plan_path = os.path.join(os.path.dirname(__file__), "..", "lab", "plan.json")
    save = tmp_path / "experiment.json"
    assert lab.main(["next", "--plan", plan_path, "--results", str(tmp_path), "--mem-gb", "16", "--save", str(save)]) == 0
    lines = capsys.readouterr().out.strip().split("\n")
    assert lines[0] == "qwen15-baseline" and lines[1].startswith("mlx-community/") and lines[2] == "--base"
    assert json.loads(save.read_text())["seed"] == 0
    assert lab.main(["gate", "--pmset", BATTERY, "--idle-ns", HOUR_NS, "--free-kb", PLENTY, "--hour", "2"]) == 3


def test_now_skips_hours_idle_and_once_a_day_but_not_power_or_disk():
    busy = str(10 * 10**9)
    assert lab.gate(AC, busy, PLENTY, 14, "2026-12-26", "2026-12-26", now=True) == (True, "ok")
    assert lab.gate(BATTERY, busy, PLENTY, 14, "", "2026-12-26", now=True) == (False, "on battery")
    assert lab.gate(AC, busy, str(5 * 1048576), 14, "", "2026-12-26", now=True)[1].startswith("only 5 GB free")
    assert lab.main(["gate", "--pmset", AC, "--idle-ns", busy, "--free-kb", PLENTY, "--hour", "14", "--now"]) == 0


def test_a_small_mac_gets_batch_1_and_shorter_examples():
    # 25 December 2026: the 0.5B model at batch 2 and 3,072 tokens was killed by macOS on an 8 GB M2.
    e = lab.next_experiment(plan(), [], 8)
    assert e["name"] == "qwen05-baseline" and e["batch_size"] == 1 and e["max_seq_length"] == 1536
    args = lab.train_args(e)
    assert args[args.index("--batch-size") + 1] == "1" and args[args.index("--max-seq-length") + 1] == "1536"
    big = lab.next_experiment(plan(), [], 32)
    assert big["batch_size"] == 2 and big["max_seq_length"] == 3072
    assert lab.next_experiment(plan(), [e["name"]], 8)["name"] == "qwen05-layers24"
