#!/usr/bin/env python3
"""Check that a test detects a one-place break in the implementation, using an
isolated copy of the working tree (uncommitted changes included).

Run anywhere inside the repository; --file is relative to the repository root:
  check_impl_mutant.py --file <path> --old <text> --new <text> --expect <regex> -- <test command...>

Steps, all inside a temporary copy:
  1. the unmodified copy runs the test command and must exit 0;
  2. <old> (exactly one occurrence in <file>) is replaced by <new>;
  3. the test command must exit non-zero AND its output must match <expect>
     (name the target test or assertion, so a compile error does not count).
The working tree is fingerprinted before and after and must be unchanged.
Cargo builds share target/impl-mutant/ (CARGO_TARGET_DIR) so dependencies are reused.

Prints one JSON object. Exit codes: 0 killed, 1 not killed, 2 invalid input.
"""

import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile


def emit(payload, code):
    print(json.dumps(payload, ensure_ascii=False))
    sys.exit(code)


def git(*args):
    return subprocess.run(["git", *args], capture_output=True, check=True).stdout


def fingerprint(paths):
    h = hashlib.sha256(git("status", "--porcelain", "-z"))
    for rel in paths:
        h.update(rel.encode() + b"\0")
        if os.path.isfile(rel):
            with open(rel, "rb") as f:
                h.update(hashlib.sha256(f.read()).digest())
    return h.hexdigest()


def run(cmd, cwd, env, timeout):
    try:
        p = subprocess.run(cmd, cwd=cwd, env=env, capture_output=True, text=True, timeout=timeout)
        return p.returncode, p.stdout + p.stderr
    except subprocess.TimeoutExpired as e:
        return None, f"timeout after {timeout}s: {e}"


def tail(text, n=25):
    return "\n".join(text.splitlines()[-n:])


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--file", required=True)
    ap.add_argument("--old", required=True)
    ap.add_argument("--new", required=True)
    ap.add_argument("--expect", required=True, help="regex the failing run's output must contain")
    ap.add_argument("--timeout", type=int, default=900, help="seconds per test run")
    ap.add_argument("command", nargs=argparse.REMAINDER)
    a = ap.parse_args()
    cmd = a.command[1:] if a.command[:1] == ["--"] else a.command
    if not cmd:
        emit({"killed": False, "reason": "test command required after --"}, 2)
    try:
        root = git("rev-parse", "--show-toplevel").decode().strip()
    except (subprocess.CalledProcessError, FileNotFoundError):
        emit({"killed": False, "reason": "run inside a git repository"}, 2)
    os.chdir(root)
    try:
        expect = re.compile(a.expect)
    except re.error as e:
        emit({"killed": False, "reason": f"invalid --expect: {e}"}, 2)
    if not os.path.isfile(a.file):
        emit({"killed": False, "reason": f"file not found: {a.file}"}, 2)
    with open(a.file, encoding="utf-8") as f:
        count = f.read().count(a.old)
    if count != 1:
        emit({"killed": False, "reason": f"--old must occur exactly once in {a.file}, found {count}"}, 2)

    files = [p for p in git("ls-files", "-co", "--exclude-standard", "-z").decode().split("\0") if p]
    before = fingerprint(files)
    env = {**os.environ, "CARGO_TARGET_DIR": os.path.join(root, "target", "impl-mutant")}
    with tempfile.TemporaryDirectory(prefix="impl-mutant-") as tmp:
        copy = os.path.join(tmp, os.path.basename(root))
        for rel in files:
            if os.path.isfile(rel):
                os.makedirs(os.path.join(copy, os.path.dirname(rel)), exist_ok=True)
                # Fresh mtimes: cargo keys path packages by workspace-relative path, so a copied
                # mtime older than a previous run's artifact in the shared target dir reads as fresh.
                shutil.copy(rel, os.path.join(copy, rel), follow_symlinks=False)
        base_rc, base_out = run(cmd, copy, env, a.timeout)
        result = {"file": a.file, "command": cmd, "baseline_exit": base_rc}
        if base_rc != 0:
            after = fingerprint(files)
            emit({**result, "killed": False, "worktree_unchanged": before == after,
                  "reason": "test command fails on the unmodified copy", "baseline_tail": tail(base_out)}, 1)
        target = os.path.join(copy, a.file)
        with open(target, encoding="utf-8") as f:
            text = f.read()
        with open(target, "w", encoding="utf-8") as f:
            f.write(text.replace(a.old, a.new))
        mut_rc, mut_out = run(cmd, copy, env, a.timeout)
    after = fingerprint(files)
    matched = bool(expect.search(mut_out))
    killed = mut_rc not in (0, None) and matched and before == after
    result.update({"mutant_exit": mut_rc, "expected_output_seen": matched, "worktree_unchanged": before == after,
                   "killed": killed, "mutant_tail": tail(mut_out)})
    if not killed:
        result["reason"] = ("working tree changed during the check" if before != after else
                            "mutant run timed out" if mut_rc is None else
                            "test command still passes with the mutation" if mut_rc == 0 else
                            "failure output does not match --expect (e.g. a compile error)")
    emit(result, 0 if killed else 1)


if __name__ == "__main__":
    main()
