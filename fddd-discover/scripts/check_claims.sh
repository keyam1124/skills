#!/usr/bin/env bash
# Validate docs/domain/<ctx>/claims.yml structure, report whether any blocking
# undecided claims remain, and confirm that every verified formal-check claim
# has a passing coverage entry.
#
# Usage:
#   check_claims.sh [--coverage <specs/<ctx>/coverage.yml>] <docs/domain/<ctx>/claims.yml>
#
# Coverage lookup: the --coverage path when given, otherwise the first existing
# file among specs/<context>/coverage.yml and specs/<claims directory name>/coverage.yml
# under the repository root (the current directory outside git), then
# coverage.yml next to claims.yml. A verified formal-check claim passes only when its
# coverage entry has result PASS or PASS_SIMULATION.
#
# Output: one JSON object on stdout
#   {"status": "OK"|"INVALID", "gate": "PASS"|"PENDING", "errors": [...], "pending": [...],
#    "counts": {...}, "coverage_file": <path|null>}
# A YAML load failure or a non-mapping top level prints only status and errors.
# A usage error prints {"status": "INVALID", "reason": ...} on stderr.
#
# Exit codes:
#   0 -> Valid and gate PASS (no blocking undecided claims, formal evidence complete)
#   1 -> Valid but gate PENDING (blocking undecided claims or missing/incomplete coverage)
#   2 -> Invalid file or unreadable input
#
# YAML loading: PyYAML if installed, otherwise Ruby's bundled Psych.

set -u

COVERAGE=""
if [ "${1-}" = "--coverage" ]; then
  if [ $# -lt 3 ] || [ -z "${2-}" ] || [ ! -f "$2" ]; then
    printf '{"status":"INVALID","reason":"usage: check_claims.sh [--coverage <coverage.yml>] <claims.yml>"}\n' >&2
    exit 2
  fi
  COVERAGE="$2"
  shift 2
fi

if [ $# -ne 1 ] || [ ! -f "$1" ]; then
  printf '{"status":"INVALID","reason":"usage: check_claims.sh [--coverage <coverage.yml>] <claims.yml>"}\n' >&2
  exit 2
fi

exec python3 - "$1" "$COVERAGE" <<'PY'
import json
import os
import re
import subprocess
import sys


def load_yaml_text(text):
    try:
        import yaml  # type: ignore
        return yaml.safe_load(text)
    except ImportError:
        pass
    ruby = (
        "require 'yaml'; require 'json'; require 'date'; "
        "puts JSON.generate(YAML.safe_load(STDIN.read, permitted_classes: [Date, Time]))"
    )
    try:
        out = subprocess.run(["ruby", "-e", ruby], input=text, capture_output=True, text=True)
    except FileNotFoundError:
        raise RuntimeError("no YAML loader: install PyYAML or Ruby")
    if out.returncode != 0:
        raise RuntimeError(out.stderr.strip() or "ruby YAML load failed")
    return json.loads(out.stdout)


def load_yaml(path):
    with open(path, encoding="utf-8") as f:
        return load_yaml_text(f.read())


def repo_root():
    try:
        out = subprocess.run(["git", "rev-parse", "--show-toplevel"], capture_output=True, text=True)
        if out.returncode == 0 and out.stdout.strip():
            return out.stdout.strip()
    except FileNotFoundError:
        pass
    return os.getcwd()


def emit(obj, code):
    print(json.dumps(obj, ensure_ascii=False))
    sys.exit(code)


path = sys.argv[1]
explicit_coverage = sys.argv[2]
try:
    doc = load_yaml(path)
except Exception as e:  # noqa: BLE001
    emit({"status": "INVALID", "errors": [f"YAML load failed: {e}"]}, 2)

CATEGORIES = {"type-enforced", "formal-check", "test-enforced", "undecided"}
STATUSES = {"open", "verified", "blocked"}
PASS_RESULTS = {"PASS", "PASS_SIMULATION"}
errors = []
pending = []

if not isinstance(doc, dict):
    emit({"status": "INVALID", "errors": ["top level must be a mapping"]}, 2)

if not isinstance(doc.get("context"), str) or not doc["context"].strip():
    context = ""
    errors.append("context: non-empty string required")
else:
    context = doc["context"].strip()

claims = doc.get("claims")
counts = {c: 0 for c in sorted(CATEGORIES)}
if not isinstance(claims, list) or not claims:
    errors.append("claims: non-empty list required")
    claims = []

seen = set()
for i, c in enumerate(claims):
    where = f"claims[{i}]"
    if not isinstance(c, dict):
        errors.append(f"{where}: mapping required")
        continue
    cid = c.get("id")
    if not isinstance(cid, str) or not re.fullmatch(r"CLM-\d{3}", cid):
        errors.append(f"{where}.id: must match CLM-NNN, got {cid!r}")
    elif cid in seen:
        errors.append(f"{where}.id: duplicate {cid}")
    else:
        seen.add(cid)
        where = cid
    if not isinstance(c.get("statement"), str) or not c["statement"].strip():
        errors.append(f"{where}.statement: non-empty string required")
    cat = c.get("category")
    st = c.get("status")
    if cat not in CATEGORIES:
        errors.append(f"{where}.category: one of {sorted(CATEGORIES)} required, got {cat!r}")
    else:
        counts[cat] += 1
    if st not in STATUSES:
        errors.append(f"{where}.status: one of {sorted(STATUSES)} required, got {st!r}")
    if cat == "undecided":
        blocking = c.get("blocking")
        if not isinstance(blocking, bool):
            errors.append(f"{where}.blocking: true/false required for undecided")
        if blocking is True:
            if not isinstance(c.get("decision_ref"), str) or not c["decision_ref"].strip():
                errors.append(f"{where}.decision_ref: required for blocking undecided")
            if st != "blocked":
                errors.append(f"{where}.status: blocking undecided claims must be blocked")
            pending.append(f"{where}: blocking undecided ({c.get('decision_ref')})")
        elif blocking is False:
            if st not in ("open", "blocked"):
                errors.append(f"{where}.status: non-blocking undecided claims must be open or blocked")
    elif cat in CATEGORIES:
        if not isinstance(c.get("enforcement"), str) or not c["enforcement"].strip():
            errors.append(f"{where}.enforcement: non-empty string required")
        if st == "blocked":
            errors.append(f"{where}.status: blocked is only for undecided claims")

# Resolve the coverage file: explicit path, otherwise specs/<ctx>/coverage.yml.
root = repo_root()
coverage_file = None
coverage_doc = None
if explicit_coverage:
    coverage_file = os.path.abspath(explicit_coverage)
    if not os.path.isfile(coverage_file):
        errors.append(f"coverage: file not found: {explicit_coverage}")
else:
    candidates = []
    directory_ctx = os.path.basename(os.path.dirname(os.path.abspath(path)))
    for ctx in (context, directory_ctx):
        if ctx:
            candidate = os.path.join(root, "specs", ctx, "coverage.yml")
            if candidate not in candidates:
                candidates.append(candidate)
    candidates.append(os.path.join(os.path.dirname(os.path.abspath(path)), "coverage.yml"))
    coverage_file = next((c for c in candidates if os.path.isfile(c)), None)

coverage_entries = {}
if coverage_file:
    try:
        coverage_doc = load_yaml(coverage_file)
    except Exception as e:  # noqa: BLE001
        errors.append(f"coverage: YAML load failed: {e}")
        coverage_doc = None
    if coverage_doc is not None:
        if not isinstance(coverage_doc, dict) or not isinstance(coverage_doc.get("claims"), list):
            errors.append("coverage: top level with a claims list required")
        else:
            for i, entry in enumerate(coverage_doc["claims"]):
                if not isinstance(entry, dict) or not isinstance(entry.get("id"), str):
                    errors.append(f"coverage.claims[{i}]: mapping with a string id required")
                    continue
                coverage_entries.setdefault(entry["id"], []).append(entry)

when = f"coverage_file: {coverage_file}" if coverage_file else "specs/<ctx>/coverage.yml not found"
for c in claims:
    if not isinstance(c, dict) or c.get("category") != "formal-check" or c.get("status") != "verified":
        continue
    cid = c.get("id")
    entries = coverage_entries.get(cid, [])
    passing = [e for e in entries if e.get("result") in PASS_RESULTS]
    if not passing:
        results = [e.get("result") for e in entries]
        if not coverage_file:
            pending.append(f"{cid}: verified formal-check has no coverage ({when})")
        elif not entries:
            pending.append(f"{cid}: verified formal-check has no coverage entry in {coverage_file}")
        else:
            pending.append(f"{cid}: verified formal-check has no PASS/PASS_SIMULATION result (got {results})")

result = {
    "status": "INVALID" if errors else "OK",
    "gate": "PASS" if not errors and not pending else "PENDING",
    "errors": errors,
    "pending": pending,
    "counts": counts,
    "coverage_file": coverage_file,
}
emit(result, 2 if errors else (0 if not pending else 1))
PY
