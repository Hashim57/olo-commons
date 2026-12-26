#!/usr/bin/env python3
"""Prints the Edge Functions a push should deploy, for .github/workflows/deploy-functions.yml.

  python3 scripts/deploy_list.py <before> <sha> <main>

The functions changed between <before> and <sha>, without those that <main> has changed again since. Every push waits
for its own approval, so an older run can still be waiting after a newer one has been approved: on 26 December 2026
run 72 (olo-ingest of pull request 153) was still waiting after run 73 had deployed the olo-ingest of pull request 155,
and approving it would have put the older ingester back without a word. A function that main has moved past belongs to
the newer push's run; one that only the older push changed is still deployed here.
"""
import subprocess
import sys

ALL = ["olo-ingest", "olo-query", "olo-answer", "olo-feedback", "olo-brain-ask"]
BY_HAND = {"olo-connect"}  # runs on Olo's own project (qykgvrbpwylqnpncqvto), deployed by hand; never here


def changed(a, b, cwd=None):
    """The function folders that differ between two commits, or None when git cannot compare them (a force push, a new branch)."""
    r = subprocess.run(["git", "diff", "--name-only", a, b, "--", "functions/"], capture_output=True, text=True, cwd=cwd)
    if r.returncode:
        return None
    return sorted({p.split("/")[1] for p in r.stdout.splitlines() if p.count("/") >= 2})


def to_deploy(before, sha, main, cwd=None):
    """(functions to deploy, functions left to a newer run)"""
    mine = changed(before, sha, cwd) or ALL  # nothing to compare with, or only the workflow changed: every function
    newer = changed(sha, main, cwd)
    if newer is None:
        raise RuntimeError(f"cannot compare {sha} with {main}")
    mine = [f for f in mine if f not in BY_HAND]
    return [f for f in mine if f not in newer], [f for f in mine if f in newer]


if __name__ == "__main__":
    deploy, left = to_deploy(*sys.argv[1:4])
    if left:
        print(f"::warning::Not deployed from this older push, because main has changed them since: {', '.join(left)}. Approve the newest run instead.", file=sys.stderr)
    print(" ".join(deploy))
