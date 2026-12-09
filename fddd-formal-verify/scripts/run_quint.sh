#!/usr/bin/env bash
# Quint runner with a single shared timeout budget (default 180s), process-group
# cleanup, isolated temp cwd, strict separation of type/syntax ERROR vs invariant
# FAIL (violation), and safe JSON output via python3.
#
# Usage:
#   run_quint.sh [--mode verify|run] [--max-steps N] [--max-samples N] [--seed N] [--timeout SEC] <spec.qnt> <invariant>
#
# Exit codes:
#   0 -> PASS (verify) or PASS_SIMULATION (run)
#   1 -> FAIL (invariant violation detected)
#   2 -> INDETERMINATE (missing tool / invalid usage / missing spec)
#   3 -> INDETERMINATE (timeout exceeded)
#   4 -> ERROR (typecheck, syntax, import, or non-violation execution error)

set -u

exec python3 - "$@" <<'PY'
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time


def emit(payload: dict, code: int) -> int:
    print(json.dumps(payload, ensure_ascii=False))
    return code


def parse_args(argv: list[str]):
    mode = "verify"
    max_steps = 10
    max_samples = 10000
    seed = 42
    timeout_sec = 180
    pos: list[str] = []

    i = 0
    while i < len(argv):
        a = argv[i]
        if a in ("-h", "--help"):
            return ("HELP", None)
        elif a == "--mode":
            if i + 1 >= len(argv):
                return ("ERR", "missing value for --mode")
            mode = argv[i + 1]
            i += 2
        elif a == "--max-steps":
            if i + 1 >= len(argv) or not argv[i + 1].isdigit():
                return ("ERR", "--max-steps must be a non-negative integer")
            max_steps = int(argv[i + 1])
            i += 2
        elif a == "--max-samples":
            if i + 1 >= len(argv) or not argv[i + 1].isdigit():
                return ("ERR", "--max-samples must be a non-negative integer")
            max_samples = int(argv[i + 1])
            i += 2
        elif a == "--seed":
            if i + 1 >= len(argv) or not argv[i + 1].isdigit():
                return ("ERR", "--seed must be a non-negative integer")
            seed = int(argv[i + 1])
            i += 2
        elif a == "--timeout":
            if i + 1 >= len(argv) or not argv[i + 1].isdigit():
                return ("ERR", "--timeout must be a non-negative integer")
            timeout_sec = int(argv[i + 1])
            i += 2
        elif a.startswith("-"):
            return ("ERR", f"unknown option: {a}")
        else:
            pos.append(a)
            i += 1

    if mode not in ("verify", "run"):
        return ("ERR", f"unsupported mode: {mode} (use verify or run)")
    if len(pos) != 2:
        return ("ERR", "usage: run_quint.sh [--mode verify|run] [--max-steps N] [--max-samples N] [--seed N] [--timeout SEC] <spec.qnt> <invariant>")
    spec_path, invariant = pos
    if not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", invariant):
        return ("ERR", f"invalid invariant identifier: {invariant}")
    return ("OK", (mode, max_steps, max_samples, seed, timeout_sec, spec_path, invariant))


def run_step(cmd: list[str], cwd: str, deadline: float):
    remaining = deadline - time.monotonic()
    if remaining <= 0:
        return ("TIMEOUT", 124, "")
    proc = subprocess.Popen(
        cmd,
        cwd=cwd,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        start_new_session=True,
    )
    try:
        out, _ = proc.communicate(timeout=remaining)
        return ("DONE", proc.returncode, out)
    except subprocess.TimeoutExpired:
        try:
            os.killpg(proc.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        out, _ = proc.communicate()
        return ("TIMEOUT", 124, out)


def main() -> int:
    kind, val = parse_args(sys.argv[1:])
    if kind == "HELP":
        return emit({"status": "INDETERMINATE", "reason": "usage: run_quint.sh [--mode verify|run] [--max-steps N] [--max-samples N] [--seed N] [--timeout SEC] <spec.qnt> <invariant>"}, 2)
    if kind == "ERR":
        return emit({"status": "INDETERMINATE", "reason": val}, 2)

    mode, max_steps, max_samples, seed, timeout_sec, spec_path, invariant = val

    if not os.path.isfile(spec_path):
        return emit({"status": "INDETERMINATE", "reason": "spec file not found", "spec": spec_path}, 2)
    if shutil.which("quint") is None:
        return emit({"status": "INDETERMINATE", "reason": "quint CLI is not installed"}, 2)

    abs_spec = os.path.abspath(spec_path)
    deadline = time.monotonic() + timeout_sec

    with tempfile.TemporaryDirectory(prefix="fddd-quint-") as tmp_dir:
        st, rc, out = run_step(["quint", "typecheck", abs_spec], tmp_dir, deadline)
        if st == "TIMEOUT":
            return emit({"status": "INDETERMINATE", "reason": f"timeout exceeded ({timeout_sec}s) during typecheck", "invariant": invariant}, 3)
        if rc != 0:
            return emit({
                "status": "ERROR",
                "violation": False,
                "phase": "typecheck",
                "invariant": invariant,
                "exit_code": rc,
                "tail": "\n".join(out.splitlines()[-15:]),
            }, 4)

        if mode == "verify":
            cmd = ["quint", "verify", f"--invariant={invariant}", f"--max-steps={max_steps}", abs_spec]
        else:
            cmd = [
                "quint", "run",
                f"--invariant={invariant}",
                f"--max-samples={max_samples}",
                f"--max-steps={max_steps}",
                f"--seed={seed}",
                abs_spec,
            ]

        st, rc, out = run_step(cmd, tmp_dir, deadline)
        if st == "TIMEOUT":
            return emit({"status": "INDETERMINATE", "reason": f"timeout exceeded ({timeout_sec}s) during {mode}", "invariant": invariant}, 3)

        if rc == 0:
            status = "PASS" if mode == "verify" else "PASS_SIMULATION"
            payload = {"status": status, "mode": mode, "invariant": invariant, "max_steps": max_steps}
            if mode == "run":
                payload["max_samples"] = max_samples
                payload["seed"] = seed
            return emit(payload, 0)

        violation_re = re.compile(r"\[violation\]|invariant\b.*violated|found an issue", re.IGNORECASE)
        is_violation = bool(violation_re.search(out))
        if is_violation:
            return emit({
                "status": "FAIL",
                "violation": True,
                "mode": mode,
                "invariant": invariant,
                "exit_code": rc,
                "tail": "\n".join(out.splitlines()[-20:]),
            }, 1)

        return emit({
            "status": "ERROR",
            "violation": False,
            "phase": mode,
            "invariant": invariant,
            "exit_code": rc,
            "tail": "\n".join(out.splitlines()[-15:]),
        }, 4)


if __name__ == "__main__":
    raise SystemExit(main())
PY
