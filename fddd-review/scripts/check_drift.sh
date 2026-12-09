#!/usr/bin/env bash
# Check whether any protected_paths listed in specs/<ctx>/coverage.yml have
# changed since the last sync, that coverage lists every formal-check Claim in
# claims_file regardless of status, that every entry has a passing result with
# kill evidence, and that reachability witnesses hold.
#
# synced_digests maps each protected_path to a sha256 of its current content
# (for a directory, every non-hidden file under it except __pycache__, keyed by
# relative path).
# Any content difference—committed or uncommitted—is reported as DRIFT.
#
# Paths in coverage.yml (claims_file, protected_paths, mutant_evidence and
# witness evidence) are repository-root relative. The repository root is the git
# top level of the directory that holds coverage.yml; outside git it is the
# current directory.
#
# Evidence freshness: when an evidence JSON records spec and spec_sha256, the
# recorded hash must match the current content of that spec, and a recorded
# invariant must match the name after "::" in the coverage entry's spec.
#
# Usage:
#   check_drift.sh <specs/<ctx>/coverage.yml>         # check
#   check_drift.sh --sync <specs/<ctx>/coverage.yml>  # rewrite synced_digests to the current content
#
# Result contract:
#   PASS / PASS_SIMULATION -> the claim has evidence for the recorded bound.
#   FAIL / INDETERMINATE   -> not complete; check_drift reports INCOMPLETE.
#   PASS_SIMULATION additionally needs decision_ref: the human approval that
#   accepted simulation instead of a bounded proof.
#
# Exit codes:
#   0 -> CLEAN (or SYNCED)
#   1 -> DRIFT (protected_paths content differs from synced_digests)
#   2 -> Usage error, missing/invalid coverage.yml or claims_file, missing synced_digests,
#        or coverage IDs that differ from the formal-check IDs in claims_file
#   3 -> INCOMPLETE (non-passing result, missing approval or evidence, evidence
#        that is not a JSON object or is stale, or a reachability witness that is
#        missing or did not produce a counterexample)
#
# YAML loading: PyYAML if installed, otherwise Ruby's bundled Psych.

set -u

MODE=check
if [ "${1-}" = "--sync" ]; then
  MODE=sync
  shift
fi

if [ $# -ne 1 ] || [ ! -f "$1" ]; then
  printf '{"status":"ERROR","reason":"usage: check_drift.sh [--sync] <specs/<ctx>/coverage.yml>"}\n' >&2
  exit 2
fi

exec python3 - "$MODE" "$1" <<'PY'
import hashlib
import json
import os
import re
import subprocess
import sys


def load_yaml(path):
    try:
        import yaml  # type: ignore
        with open(path, encoding="utf-8") as f:
            return yaml.safe_load(f)
    except ImportError:
        pass
    ruby = (
        "require 'yaml'; require 'json'; require 'date'; "
        "puts JSON.generate(YAML.safe_load(File.read(ARGV[0]), permitted_classes: [Date, Time]))"
    )
    try:
        out = subprocess.run(["ruby", "-e", ruby, path], capture_output=True, text=True)
    except FileNotFoundError:
        raise RuntimeError("no YAML loader: install PyYAML or Ruby")
    if out.returncode != 0:
        raise RuntimeError(out.stderr.strip() or "ruby YAML load failed")
    return json.loads(out.stdout)


def fail(reason, **extra):
    print(json.dumps({"status": "ERROR", "reason": reason, **extra}, ensure_ascii=False))
    sys.exit(2)


def incomplete(reason, **extra):
    print(json.dumps({"status": "INCOMPLETE", "reason": reason, **extra}, ensure_ascii=False))
    sys.exit(3)


def repo_root(start):
    try:
        out = subprocess.run(
            ["git", "-C", start, "rev-parse", "--show-toplevel"], capture_output=True, text=True
        )
        if out.returncode == 0 and out.stdout.strip():
            return out.stdout.strip()
    except FileNotFoundError:
        pass
    return os.getcwd()


def resolve(root, path):
    return path if os.path.isabs(path) else os.path.join(root, path)


def read_json(root, path):
    try:
        with open(resolve(root, path), encoding="utf-8") as f:
            payload = json.load(f)
    except (OSError, json.JSONDecodeError) as e:
        return {"_error": str(e)}
    if not isinstance(payload, dict):
        return {"_error": "evidence must be a JSON object"}
    return payload


def stale_reason(root, payload, entry_spec):
    """Why the evidence no longer matches the current spec, or None."""
    spec = payload.get("spec")
    recorded = payload.get("spec_sha256")
    if isinstance(spec, str) and isinstance(recorded, str):
        current_sha = path_sha256(resolve(root, spec))
        if current_sha != recorded:
            return f"spec_sha256 does not match the current {spec}"
    if isinstance(entry_spec, str) and "::" in entry_spec:
        spec_file, name = entry_spec.split("::", 1)
        if isinstance(spec, str) and os.path.normpath(spec) != os.path.normpath(spec_file.strip()):
            return f"evidence spec {spec} differs from coverage spec {spec_file.strip()}"
        invariant = payload.get("invariant")
        if isinstance(invariant, str) and invariant != name.strip():
            return f"evidence invariant {invariant} differs from coverage spec {name.strip()}"
    return None


def path_sha256(path):
    """sha256 of a file, or of a directory's non-hidden files keyed by relative path."""
    if os.path.isfile(path):
        with open(path, "rb") as f:
            return hashlib.sha256(f.read()).hexdigest()
    if not os.path.isdir(path):
        return "missing"
    h = hashlib.sha256()
    for root, dirs, files in os.walk(path):
        dirs[:] = sorted(d for d in dirs if not d.startswith(".") and d != "__pycache__")
        for name in sorted(n for n in files if not n.startswith(".")):
            full = os.path.join(root, name)
            rel = os.path.relpath(full, path).replace(os.sep, "/")
            with open(full, "rb") as f:
                h.update(f"{rel}\0{hashlib.sha256(f.read()).hexdigest()}\n".encode())
    return h.hexdigest()


def text_field(entry, key):
    value = entry.get(key)
    return value.strip() if isinstance(value, str) and value.strip() else ""


def positive_int(value):
    return isinstance(value, int) and not isinstance(value, bool) and value > 0


mode, cov_arg = sys.argv[1], sys.argv[2]
cov_path = os.path.abspath(cov_arg)
root = repo_root(os.path.dirname(cov_path))
os.chdir(root)

try:
    cov = load_yaml(cov_path)
except Exception as e:  # noqa: BLE001
    fail(f"YAML load failed: {e}")
if not isinstance(cov, dict):
    fail("coverage.yml top level must be a mapping")

paths = cov.get("protected_paths")
if not isinstance(paths, list) or not all(isinstance(p, str) and p.strip() for p in paths) or not paths:
    fail("no protected_paths listed in coverage.yml")
paths = [p.strip() for p in paths]

RESULTS = {"PASS", "PASS_SIMULATION", "FAIL", "INDETERMINATE"}
entries = cov.get("claims")
if not isinstance(entries, list):
    fail("claims must be a list")
bad = [e for e in entries if not isinstance(e, dict) or not isinstance(e.get("id"), str) or e.get("result") not in RESULTS]
if bad:
    fail(f"each claims[] entry needs a string id and result in {sorted(RESULTS)}", entries=bad)

claims_file = cov.get("claims_file")
if not isinstance(claims_file, str) or not claims_file.strip():
    fail("claims_file must name the source of formal-check claims")
try:
    claims_doc = load_yaml(resolve(root, claims_file.strip()))
except Exception as e:  # noqa: BLE001
    fail(f"claims_file YAML load failed: {e}")
if not isinstance(claims_doc, dict) or not isinstance(claims_doc.get("claims"), list):
    fail("claims_file must contain a claims list")
source = claims_doc["claims"]
if any(not isinstance(c, dict) or not isinstance(c.get("id"), str) for c in source):
    fail("each claim in claims_file needs a string id")
formal = {c["id"] for c in source if c.get("category") == "formal-check"}
covered = {e["id"] for e in entries}
if formal != covered:
    fail("coverage IDs differ from formal-check IDs", missing_ids=sorted(formal - covered),
         unknown_ids=sorted(covered - formal))

passing = [e for e in entries if e["result"] in ("PASS", "PASS_SIMULATION")]
nonpassing = [e for e in entries if e["result"] not in ("PASS", "PASS_SIMULATION")]
problems = []

for e in nonpassing:
    problems.append(
        {
            "claim": e["id"],
            "spec": e.get("spec"),
            "kind": "non-passing-result",
            "result": e["result"],
        }
    )

for e in passing:
    for key in ("assumptions", "scenarios", "conformance_scope", "mutant_evidence"):
        if not text_field(e, key):
            problems.append({"claim": e["id"], "spec": e.get("spec"), "kind": f"missing-{key}"})
    if not positive_int(e.get("max_steps")):
        problems.append({"claim": e["id"], "spec": e.get("spec"), "kind": "missing-max_steps"})
    if e["result"] == "PASS_SIMULATION" and not text_field(e, "decision_ref"):
        problems.append(
            {
                "claim": e["id"],
                "spec": e.get("spec"),
                "kind": "missing-decision_ref",
                "reason": "PASS_SIMULATION needs the reference to the human approval",
            }
        )
    evidence = text_field(e, "mutant_evidence")
    if evidence:
        payload = read_json(root, evidence)
        if "_error" in payload:
            problems.append(
                {"claim": e["id"], "kind": "unreadable-mutant-evidence", "evidence": evidence,
                 "reason": payload["_error"]}
            )
        elif payload.get("mutant_killed") is not True:
            problems.append(
                {"claim": e["id"], "kind": "mutant-not-killed", "evidence": evidence}
            )
        elif stale_reason(root, payload, e.get("spec")):
            problems.append(
                {"claim": e["id"], "kind": "stale-mutant-evidence", "evidence": evidence,
                 "reason": stale_reason(root, payload, e.get("spec"))}
            )

witnesses = cov.get("witnesses")
if witnesses is not None:
    if not isinstance(witnesses, list):
        fail("witnesses must be a list when present")
    for i, w in enumerate(witnesses):
        if not isinstance(w, dict):
            fail(f"witnesses[{i}] must be a mapping")
        claim = w.get("claim")
        if not isinstance(claim, str) or claim not in covered:
            fail(f"witnesses[{i}].claim must name a covered formal-check Claim ID", claim=claim)
        if not positive_int(w.get("max_steps")):
            problems.append({"claim": claim, "kind": "witness-missing-max_steps", "witness_index": i})
        if not text_field(w, "scenario"):
            problems.append({"claim": claim, "kind": "witness-missing-scenario", "witness_index": i})
        evidence = text_field(w, "evidence")
        if not evidence:
            problems.append({"claim": claim, "kind": "witness-missing-evidence", "witness_index": i})
            continue
        payload = read_json(root, evidence)
        if "_error" in payload:
            problems.append(
                {"claim": claim, "kind": "witness-unreadable-evidence", "evidence": evidence,
                 "reason": payload["_error"]}
            )
        elif payload.get("status") != "FAIL" or payload.get("violation") is not True:
            problems.append(
                {
                    "claim": claim,
                    "kind": "witness-not-reachable",
                    "evidence": evidence,
                    "result": payload.get("status"),
                }
            )
        elif stale_reason(root, payload, w.get("spec")):
            problems.append(
                {"claim": claim, "kind": "witness-stale-evidence", "evidence": evidence,
                 "reason": stale_reason(root, payload, w.get("spec"))}
            )

current = {p: path_sha256(resolve(root, p)) for p in paths}

if problems:
    incomplete("coverage is not complete", problems=problems)

if mode == "sync":
    with open(cov_path, encoding="utf-8") as f:
        lines = f.read().splitlines()
    block = ["synced_digests:"] + [f"  {json.dumps(p)}: {d}" for p, d in current.items()]
    start = next((i for i, l in enumerate(lines) if re.match(r"^synced_digests:\s*(\{\}\s*)?(#.*)?$", l)), None)
    if start is None:
        anchor = next((i for i, l in enumerate(lines) if re.match(r"^protected_paths:", l)))
        lines[anchor:anchor] = block
    else:
        end = start + 1
        while end < len(lines) and lines[end].startswith((" ", "\t")):
            end += 1
        lines[start:end] = block
    with open(cov_path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    print(json.dumps({"status": "SYNCED", "synced_digests": current}, ensure_ascii=False))
    sys.exit(0)

recorded = cov.get("synced_digests")
if not isinstance(recorded, dict) or not recorded:
    fail("synced_digests not found in coverage.yml (run check_drift.sh --sync after verifying)")

changed = sorted(p for p in set(recorded) | set(current) if recorded.get(p) != current.get(p))
if changed:
    print(json.dumps({"status": "DRIFT", "changed_paths": changed}, ensure_ascii=False))
    sys.exit(1)

print(json.dumps({"status": "CLEAN", "checked_paths": paths}, ensure_ascii=False))
sys.exit(0)
PY
