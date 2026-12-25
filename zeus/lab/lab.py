#!/usr/bin/env python3
"""Helpers for the Zeus lab: experiments on an Apple Silicon Mac that never become a release.

  lab.py gate    decide whether a run may start now (power, idle time, disk, hour, one a day)
  lab.py next    choose the next experiment from zeus/lab/plan.json
  lab.py record  write one result file from a finished (or failed) run
  lab.py clean   delete what a run left behind, inside the lab folder only

Standard library only, so the shell script can call it before the virtualenv exists. The
shell script (zeus-lab.sh) does everything that needs macOS; what can be tested on any
machine lives here (zeus/tests/test_lab.py).
"""
import argparse
import json
import os
import re
import shutil
import sys
from datetime import date

MARKER = ".zeus-lab"
NAME_RE = re.compile(r"[a-z0-9][a-z0-9-]{0,40}")
BASE_RE = re.compile(r"[A-Za-z0-9][A-Za-z0-9._-]*/[A-Za-z0-9][A-Za-z0-9._-]*")
STATUSES = ("ok", "failed", "time_limit")


def on_ac_power(pmset_text):
    """True when `pmset -g batt` says the Mac is on mains power. Unknown output counts as battery."""
    return "'AC Power'" in (pmset_text or "")


def idle_seconds(idle_ns):
    """Seconds since the last key press or pointer move, from ioreg's HIDIdleTime (nanoseconds). 0 if unknown."""
    try:
        return max(0, int(str(idle_ns).strip())) / 1e9
    except ValueError:
        return 0.0


def in_hours(hour, window):
    """Is `hour` (0 to 23) inside "start-end" (start included, end excluded)? "22-6" wraps past midnight.
    An empty window or "0-24" means any hour."""
    window = (window or "").strip()
    if not window:
        return True
    m = re.fullmatch(r"(\d{1,2})-(\d{1,2})", window)
    if not m:
        raise ValueError(f"hours must look like 0-7, got {window!r}")
    start, end = int(m.group(1)), int(m.group(2))
    if start > 24 or end > 24:
        raise ValueError(f"hours go from 0 to 24, got {window!r}")
    if start == end:
        return False
    if start < end:
        return start <= hour < end
    return hour >= start or hour < end


def gate(pmset_text, idle_ns, free_kb, hour, last_run, today, hours="0-7", min_idle_min=15, min_free_gb=20, now=False):
    """(ok, reason). A run starts only on mains power, in the allowed hours, after the Mac has been left
    alone for a while, with room on the disk, and at most once a day. now=True is a run the person started by
    hand (zeus-lab.sh --now): the hours, idle time and once-a-day rule are skipped, mains power and disk are not."""
    if not now and last_run == today:
        return False, "already ran today"
    if not now and not in_hours(hour, hours):
        return False, f"outside the allowed hours ({hours})"
    if not on_ac_power(pmset_text):
        return False, "on battery"
    idle_min = idle_seconds(idle_ns) / 60
    if not now and idle_min < min_idle_min:
        return False, f"the Mac is in use (idle {idle_min:.0f} min, need {min_idle_min})"
    free_gb = int(free_kb or 0) / 1048576
    if free_gb < min_free_gb:
        return False, f"only {free_gb:.0f} GB free, need {min_free_gb}"
    return True, "ok"


def check_entry(e):
    """A plan entry with its values checked, because they end up on a command line."""
    if not NAME_RE.fullmatch(str(e.get("name", ""))):
        raise ValueError(f"bad experiment name: {e.get('name')!r}")
    if not BASE_RE.fullmatch(str(e.get("base", ""))):
        raise ValueError(f"bad base model id: {e.get('base')!r}")
    out = {"name": e["name"], "base": e["base"], "note": str(e.get("note", ""))}
    for key, kind, default in (("num_layers", int, 12), ("iters", int, 600), ("batch_size", int, 2),
                               ("max_seq_length", int, 3072), ("min_mem_gb", int, 8), ("lr", float, 1e-5)):
        value = kind(e.get(key, default))
        if value <= 0:
            raise ValueError(f"{key} must be positive in {e['name']}")
        out[key] = value
    return out


def done_names(results_dir):
    """Names of the experiments that already have a result with status ok: "2026-12-26-qwen15-baseline.json"
    gives "qwen15-baseline". A failed or stopped run is tried again."""
    names = []
    if os.path.isdir(results_dir):
        for f in sorted(os.listdir(results_dir)):
            m = re.fullmatch(r"\d{4}-\d{2}-\d{2}-(.+)\.json", f)
            if not m:
                continue
            try:
                with open(os.path.join(results_dir, f), encoding="utf-8") as fh:
                    if json.load(fh).get("status") == "ok":
                        names.append(m.group(1))
            except (OSError, ValueError):
                pass
    return names


# Mac memory below which an experiment is made lighter (fit_to_memory). On 25 December 2026 the first lab run, the
# 0.5B model at batch 2 and 3,072 tokens on an 8 GB M2, was killed by macOS (exit -9) while computing its first
# validation loss, before any step was saved.
SMALL_MEM_GB = 12
SMALL_BATCH = 1
SMALL_SEQ = 1536


def fit_to_memory(e, mem_gb):
    """An experiment made to fit this Mac: below SMALL_MEM_GB, batch size 1 and at most SMALL_SEQ tokens. The name
    stays the same, so a recipe is still repeated per Mac; the recipe written in the result shows what ran."""
    if mem_gb >= SMALL_MEM_GB:
        return dict(e)
    return dict(e, batch_size=min(e["batch_size"], SMALL_BATCH), max_seq_length=min(e["max_seq_length"], SMALL_SEQ))


def next_experiment(plan, done, mem_gb):
    """The first plan entry this Mac has the memory for and has not finished. When every entry is done, the
    entries are repeated with a new seed ("qwen15-baseline-r2", seed 2), because one run says nothing about
    how much two runs of the same recipe differ. None when no entry fits the Mac."""
    fits = [check_entry(e) for e in plan]
    fits = [e for e in fits if e["min_mem_gb"] <= mem_gb]
    if not fits:
        return None
    done = set(done)
    for e in fits:
        if e["name"] not in done:
            return fit_to_memory(dict(e, seed=0), mem_gb)
    for rep in range(2, 1000):
        for e in fits:
            name = f"{e['name']}-r{rep}"
            if name not in done:
                return fit_to_memory(dict(e, name=name, seed=rep), mem_gb)
    return None


def train_args(e):
    """The arguments for zeus/train_mlx.py, one per line when printed."""
    return ["--base", e["base"], "--num-layers", str(e["num_layers"]), "--lr", repr(e["lr"]), "--iters", str(e["iters"]),
            "--batch-size", str(e["batch_size"]), "--max-seq-length", str(e["max_seq_length"]), "--seed", str(e["seed"]),
            "--skip-over-length"]


def read_json(path):
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return None


def record(dest_dir, experiment, status, out_dir, meta_path, today, chip, mem_gb, commit, paused_min, log_tail):
    """Write dest_dir/<date>-<name>.json and return its path. Only measured numbers go in: eval.json and
    train_summary.json as the trainer wrote them, or nothing when the run did not finish. The machine is
    described by chip and memory only (no name, user or path)."""
    if status not in STATUSES:
        raise ValueError(f"status must be one of {STATUSES}")
    result = {
        "experiment": experiment["name"], "date": today, "status": status,
        "recipe": {k: experiment[k] for k in ("base", "num_layers", "lr", "iters", "batch_size", "max_seq_length", "seed")},
        "note": experiment.get("note", ""),
        "machine": {"chip": chip, "memory_gb": mem_gb},
        "trained_from_commit": commit, "paused_minutes": paused_min,
        "eval": read_json(os.path.join(out_dir, "eval.json")) if status == "ok" else None,
        "train_summary": read_json(os.path.join(out_dir, "train_summary.json")) if status == "ok" else None,
        "dataset": None,
        "comparable_with": "other lab results on the same eval split and eval limit; not the cloud scorecard",
    }
    meta = read_json(meta_path)
    if meta:
        result["dataset"] = {k: meta.get(k) for k in ("train", "train_total", "eval", "from") if k in meta}
    if status == "ok" and not result["eval"]:
        result["status"] = "failed"
        log_tail = (log_tail or "") + "\n(no eval.json was written)"
    if result["status"] != "ok":
        result["log_tail"] = (log_tail or "")[-2000:]
    os.makedirs(dest_dir, exist_ok=True)
    path = os.path.join(dest_dir, f"{today}-{experiment['name']}.json")
    with open(path, "w", encoding="utf-8") as f:
        json.dump(result, f, indent=2, ensure_ascii=False)
        f.write("\n")
    return path


def inside(path, root):
    path, root = os.path.realpath(path), os.path.realpath(root)
    return path != root and path.startswith(root + os.sep)


def tree_bytes(path):
    if os.path.isfile(path) and not os.path.islink(path):
        return os.path.getsize(path)
    total = 0
    for base, _dirs, files in os.walk(path):
        for f in files:
            p = os.path.join(base, f)
            if not os.path.islink(p):
                try:
                    total += os.path.getsize(p)
                except OSError:
                    pass
    return total


def hub_dir_name(base):
    """Hugging Face's cache folder name for a model id: "org/name" gives "models--org--name"."""
    return "models--" + base.replace("/", "--")


def clean(lab, keep_base="", log_cap_kb=512):
    """Delete what a run leaves behind and return {freed_bytes, removed}. Everything deleted is inside `lab`,
    which must hold the marker file install.sh writes; anything else is refused. Removed: adapters and
    checkpoints (zeus/out/lab-*), the rebuilt dataset files, every cached base model except keep_base, and
    the start of each log beyond log_cap_kb. Kept: the repo clone, the virtualenv, the results."""
    lab = os.path.realpath(lab)
    if not os.path.isfile(os.path.join(lab, MARKER)):
        raise SystemExit(f"refusing to clean {lab}: no {MARKER} marker, so this is not a lab folder")
    if lab in ("/", os.path.realpath(os.path.expanduser("~"))):
        raise SystemExit("refusing to clean the home folder or the disk root")
    targets = []
    out = os.path.join(lab, "olo-commons", "zeus", "out")
    if os.path.isdir(out):
        targets += [os.path.join(out, d) for d in os.listdir(out) if d.startswith("lab-")]
    data = os.path.join(lab, "olo-commons", "zeus", "data")
    targets += [os.path.join(data, n) for n in ("mlx", "imported", "cache", "train.jsonl", "eval.jsonl", "eval2.jsonl", "eval3.jsonl", "eval3.manifest.json", "meta.json")]
    hub = os.path.join(lab, "hf-cache", "hub")
    if os.path.isdir(hub):
        keep = hub_dir_name(keep_base) if keep_base else None
        targets += [os.path.join(hub, d) for d in os.listdir(hub) if d != keep]
    freed, removed = 0, []
    for t in targets:
        if not os.path.lexists(t) or not inside(t, lab):
            continue
        freed += tree_bytes(t)
        if os.path.isdir(t) and not os.path.islink(t):
            shutil.rmtree(t, ignore_errors=True)
        else:
            os.remove(t)
        removed.append(os.path.relpath(t, lab))
    cap = log_cap_kb * 1024
    for name in os.listdir(lab):
        p = os.path.join(lab, name)
        if name.endswith(".log") and os.path.isfile(p) and not os.path.islink(p) and os.path.getsize(p) > cap:
            size = os.path.getsize(p)
            with open(p, "rb") as f:
                f.seek(size - cap)
                tail = f.read()
            with open(p, "wb") as f:
                f.write(tail)
            freed += size - cap
    return {"freed_bytes": freed, "removed": removed}


def main(argv=None):
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    g = sub.add_parser("gate")
    g.add_argument("--pmset", default="")
    g.add_argument("--idle-ns", default="0")
    g.add_argument("--free-kb", default="0")
    g.add_argument("--hour", type=int, required=True)
    g.add_argument("--last-run", default="")
    g.add_argument("--hours", default="0-7")
    g.add_argument("--min-idle-min", type=int, default=15)
    g.add_argument("--min-free-gb", type=int, default=20)
    g.add_argument("--now", action="store_true", help="a run started by hand: skip the hours, idle time and once-a-day rule")
    n = sub.add_parser("next")
    n.add_argument("--plan", required=True)
    n.add_argument("--results", required=True)
    n.add_argument("--mem-gb", type=int, required=True)
    n.add_argument("--save", required=True, help="where to write the chosen experiment as JSON")
    r = sub.add_parser("record")
    r.add_argument("--experiment", required=True, help="the JSON file `next` saved")
    r.add_argument("--status", required=True, choices=STATUSES)
    r.add_argument("--out", required=True)
    r.add_argument("--meta", required=True)
    r.add_argument("--dest", required=True)
    r.add_argument("--chip", default="")
    r.add_argument("--mem-gb", type=int, default=0)
    r.add_argument("--commit", default="")
    r.add_argument("--paused-min", type=int, default=0)
    r.add_argument("--log", default="")
    c = sub.add_parser("clean")
    c.add_argument("--lab", required=True)
    c.add_argument("--keep-base", default="")
    c.add_argument("--log-cap-kb", type=int, default=512)
    a = ap.parse_args(argv)
    today = date.today().isoformat()
    if a.cmd == "gate":
        last = ""
        if a.last_run and os.path.isfile(a.last_run):
            with open(a.last_run, encoding="utf-8") as f:
                last = f.read().strip()
        ok, reason = gate(a.pmset, a.idle_ns, a.free_kb, a.hour, last, today, a.hours, a.min_idle_min, a.min_free_gb, a.now)
        print(reason)
        return 0 if ok else 3
    if a.cmd == "next":
        with open(a.plan, encoding="utf-8") as f:
            plan = json.load(f)
        e = next_experiment(plan, done_names(a.results), a.mem_gb)
        if not e:
            print("no experiment in the plan fits this Mac's memory")
            return 3
        with open(a.save, "w", encoding="utf-8") as f:
            json.dump(e, f)
        print(e["name"])
        print(e["base"])
        print("\n".join(train_args(e)))
        return 0
    if a.cmd == "record":
        with open(a.experiment, encoding="utf-8") as f:
            e = json.load(f)
        tail = ""
        if a.log and os.path.isfile(a.log):
            with open(a.log, "rb") as f:
                f.seek(max(0, os.path.getsize(a.log) - 2000))
                tail = f.read().decode("utf-8", "replace")
        print(record(a.dest, e, a.status, a.out, a.meta, today, a.chip, a.mem_gb, a.commit, a.paused_min, tail))
        return 0
    if a.cmd == "clean":
        print(json.dumps(clean(a.lab, a.keep_base, a.log_cap_kb)))
        return 0
    return 2


if __name__ == "__main__":
    sys.exit(main())
