"""scripts/deploy_list.py on a small throwaway git repository."""
import os
import subprocess
import sys

import pytest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import deploy_list as dl  # noqa: E402


@pytest.fixture
def repo(tmp_path):
    def git(*args):
        return subprocess.run(["git", "-c", "user.name=t", "-c", "user.email=t@example.org", "-c", "commit.gpgsign=false", *args],
                              cwd=tmp_path, check=True, capture_output=True, text=True).stdout.strip()

    def commit(**files):
        for name, text in files.items():
            path = tmp_path / "functions" / name.replace("_", "-") / "index.ts"
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text)
        git("add", "-A")
        git("commit", "-q", "--allow-empty", "-m", "x")
        return git("rev-parse", "HEAD")

    git("init", "-q")
    return str(tmp_path), commit


def test_an_older_waiting_push_leaves_what_main_changed_again(repo):
    cwd, commit = repo
    start = commit(olo_ingest="1", olo_query="1")
    older = commit(olo_ingest="2", olo_query="2")
    newer = commit(olo_ingest="3")
    # olo-query is only in the older push, so its run still deploys it; olo-ingest belongs to the newer one
    assert dl.to_deploy(start, older, newer, cwd) == (["olo-query"], ["olo-ingest"])
    assert dl.to_deploy(older, newer, newer, cwd) == (["olo-ingest"], [])


def test_the_newest_push_deploys_as_before(repo):
    cwd, commit = repo
    start = commit(olo_ingest="1")
    head = commit(olo_ingest="2", olo_connect="1")
    assert dl.to_deploy(start, head, head, cwd) == (["olo-ingest"], [])  # olo-connect is deployed by hand
    # a before commit git does not know, or a push that changed no function: every function
    assert dl.to_deploy("0" * 40, head, head, cwd) == (dl.ALL, [])
    assert dl.to_deploy(head, commit(), "HEAD", cwd) == (dl.ALL, [])


def test_an_unknown_main_stops_the_deploy(repo):
    cwd, commit = repo
    start, head = commit(olo_ingest="1"), commit(olo_ingest="2")
    with pytest.raises(RuntimeError):
        dl.to_deploy(start, head, "no-such-ref", cwd)
