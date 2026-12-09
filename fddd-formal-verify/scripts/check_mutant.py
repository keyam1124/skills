#!/usr/bin/env python3
"""Verify that a mutated formal model FAILS with an actual invariant violation
(anti-vacuity check).

Two modes share the same kill rule: a mutant counts as killed only when the
runner returns status FAIL with violation=true.

Mutation mode (recommended) checks the whole sequence itself:
  1. the original model must run as PASS or PASS_SIMULATION;
  2. the requested edits are applied to a temporary copy in the SAME directory
     as the original spec, so relative imports resolve identically;
  3. the copy must differ from the original and the runner must FAIL on it;
  4. the temporary copy is deleted automatically.

  check_mutant.py --file <spec.qnt> --old <text> --new <text> [--old ... --new ...] \\
      -- <runner...> {spec} <args...>

  `{spec}` is replaced by the original path for the baseline run and by the
  temporary mutant path for the mutant run. Give the runner by its path under
  the skill directory, for example <fddd-formal-verify>/scripts/run_quint.sh.

  The kill record includes spec and spec_sha256 of the original spec, so
  check_drift.sh can detect evidence that no longer matches the current spec.
  The temporary copy is also deleted when the run is stopped by SIGTERM or
  SIGINT.

Single-run mode runs one already-prepared mutant and reports whether it was
killed:
  check_mutant.py [--timeout SEC] <runner_cmd...>

Verification results: JSON with mutant_killed=true (exit 0) confirms a kill;
mutant_killed=false (exit 1) means no kill was demonstrated, including a
missing runner command, a non-positive --timeout, or a baseline that did not
pass. Invalid input exits 2: --old/--new without --file, unpaired --old/--new,
an --old text that does not occur exactly once, a mutation that leaves the
file unchanged, or a runner command without {spec}. --help prints usage.
"""

import argparse
import hashlib
import json
import os
import signal
import subprocess
import sys
import tempfile

PASS_STATUSES = ("PASS", "PASS_SIMULATION")


def emit(payload: dict, code: int) -> int:
    print(json.dumps(payload, ensure_ascii=False))
    return code


def run_runner(command, timeout):
    try:
        proc = subprocess.run(command, capture_output=True, text=True, timeout=timeout)
    except FileNotFoundError as exc:
        return None, {"_error": f"runner not found: {exc}"}
    except subprocess.TimeoutExpired:
        return None, {"_error": "runner timed out (INDETERMINATE)"}
    except OSError as exc:
        return None, {"_error": f"failed to execute runner: {exc}"}

    stdout = proc.stdout.strip()
    try:
        result = json.loads(stdout) if stdout else {}
    except json.JSONDecodeError:
        return proc.returncode, {
            "_error": "runner did not emit valid JSON (cannot confirm invariant violation)",
            "runner_stdout": stdout,
            "runner_stderr": proc.stderr.strip(),
        }
    return proc.returncode, result


def killed_result(result):
    return isinstance(result, dict) and result.get("status") == "FAIL" and result.get("violation") is True


def substitute_spec(command, spec_path):
    replaced = False
    out = []
    for arg in command:
        if "{spec}" in arg:
            replaced = True
            out.append(arg.replace("{spec}", spec_path))
        else:
            out.append(arg)
    return out, replaced


def mutation_mode(args):
    if not args.old or len(args.old) != len(args.new):
        return emit({"mutant_killed": False, "reason": "--old and --new must be repeated in pairs"}, 2)
    if "{spec}" not in " ".join(args.command):
        return emit(
            {"mutant_killed": False, "reason": "runner command must contain the {spec} placeholder"},
            2,
        )
    if not os.path.isfile(args.file):
        return emit({"mutant_killed": False, "reason": f"spec not found: {args.file}"}, 2)

    spec_path = os.path.abspath(args.file)
    with open(spec_path, encoding="utf-8") as f:
        original = f.read()
    spec_sha256 = hashlib.sha256(original.encode("utf-8")).hexdigest()
    mutated = original
    edits = []
    for old, new in zip(args.old, args.new):
        count = mutated.count(old)
        if count != 1:
            return emit(
                {"mutant_killed": False, "reason": f"--old must occur exactly once, found {count}: {old[:60]!r}"},
                2,
            )
        mutated = mutated.replace(old, new)
        edits.append({"from": old, "to": new})
    if mutated == original:
        return emit({"mutant_killed": False, "reason": "mutation leaves the spec unchanged"}, 2)

    base_cmd, _ = substitute_spec(args.command, spec_path)
    base_rc, base_result = run_runner(base_cmd, args.timeout)
    if not isinstance(base_result, dict) or "_error" in base_result:
        return emit(
            {
                "mutant_killed": False,
                "reason": "baseline run failed",
                "baseline_exit": base_rc,
                "baseline_result": base_result,
            },
            1,
        )
    if base_result.get("status") not in PASS_STATUSES:
        return emit(
            {
                "mutant_killed": False,
                "reason": f"original model did not pass (status {base_result.get('status')!r})",
                "baseline_exit": base_rc,
                "baseline_result": base_result,
            },
            1,
        )

    directory = os.path.dirname(spec_path)
    stem, ext = os.path.splitext(os.path.basename(spec_path))
    fd, mutant_path = tempfile.mkstemp(prefix=f"{stem}_mutant_", suffix=ext or ".qnt", dir=directory)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(mutated)
        with open(mutant_path, encoding="utf-8") as f:
            if f.read() == original:
                return emit({"mutant_killed": False, "reason": "temporary mutant equals the original spec"}, 1)
        mutant_cmd, _ = substitute_spec(args.command, mutant_path)
        mutant_rc, mutant_result = run_runner(mutant_cmd, args.timeout)
    finally:
        try:
            os.remove(mutant_path)
        except FileNotFoundError:
            pass

    base = {
        "spec": args.file,
        "spec_sha256": spec_sha256,
        "edits": edits,
        "baseline_exit": base_rc,
        "baseline_status": base_result.get("status"),
        "mutant_exit": mutant_rc,
        "runner_result": mutant_result,
    }
    if killed_result(mutant_result):
        return emit({"mutant_killed": True, **base}, 0)
    reason = "mutant survived verification (investigate equivalent mutant, bounds, or vacuous invariant)"
    if isinstance(mutant_result, dict) and "_error" in mutant_result:
        reason = mutant_result["_error"]
    return emit({"mutant_killed": False, "reason": reason, **base}, 1)


def single_run_mode(args):
    rc, result = run_runner(args.command, args.timeout)
    if isinstance(result, dict) and "_error" in result:
        return emit({"mutant_killed": False, "reason": result["_error"], "runner_result": result}, 1)
    if killed_result(result):
        return emit({"mutant_killed": True, "exit_code": rc, "runner_result": result}, 0)
    if isinstance(result, dict) and result.get("status") in PASS_STATUSES:
        return emit(
            {
                "mutant_killed": False,
                "reason": "mutant survived verification (investigate equivalent mutant, bounds, or vacuous invariant)",
                "runner_result": result,
            },
            1,
        )
    status = result.get("status") if isinstance(result, dict) else None
    return emit(
        {
            "mutant_killed": False,
            "reason": f"runner returned non-violation status '{status}' (typecheck/syntax ERROR or INDETERMINATE cannot count as mutant kill)",
            "exit_code": rc,
            "runner_result": result,
        },
        1,
    )


def main() -> int:
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument("--timeout", type=int, default=200)
    parser.add_argument("--file", help="original spec to mutate")
    parser.add_argument("--old", action="append", default=[], help="text to replace (repeatable)")
    parser.add_argument("--new", action="append", default=[], help="replacement text (repeatable)")
    parser.add_argument("command", nargs=argparse.REMAINDER)
    args = parser.parse_args()
    for signum in (signal.SIGTERM, signal.SIGINT):
        signal.signal(signum, lambda num, _frame: sys.exit(128 + num))
    command = args.command[1:] if args.command[:1] == ["--"] else args.command
    args.command = command
    if args.timeout <= 0:
        return emit({"mutant_killed": False, "reason": "timeout must be positive"}, 1)
    if not args.command:
        return emit({"mutant_killed": False, "reason": "missing runner command"}, 1)
    if args.file:
        return mutation_mode(args)
    if args.old or args.new:
        return emit({"mutant_killed": False, "reason": "--old/--new need --file"}, 2)
    return single_run_mode(args)


if __name__ == "__main__":
    raise SystemExit(main())
