# Quint Progressive Modeling and `coverage.yml` Contract

## 1. Progressive Modeling Order

1. **Types and constants:** Define minimal domain sets with `type` / `const` → `quint typecheck`
2. **State variables and initialization:** Define `var` and `action init` → `quint typecheck`
3. **Atomic operations:** Define `action`s and `action step` corresponding 1-to-1 to domain commands → verify reachability with `quint run --max-steps=20 --seed=42`
4. **Verify invariants:** Define `val inv_<property>: bool` (e.g., `inv_no_double_payment`) for each `formal-check` Claim, map it to the Claim ID via `spec` in `coverage.yml` → check with `scripts/run_quint.sh --mode verify <spec.qnt> <inv_name>`
5. **Anti-vacuity verification:** Use `scripts/check_mutant.py --file <spec.qnt> --old <text> --new <text> -- <runner...> {spec}` to verify baseline pass, mutation diff, and `FAIL` with counterexample, and save the log to `specs/<ctx>/evidence/` (the script deletes the temporary mutant file)
6. **Reachability witnesses:** Define `wit_<scenario>` demonstrating reachability, confirm it produces a counterexample, and record it in `witnesses[]` (§5)

## 2. `specs/<ctx>/coverage.yml` Template

```yaml
context: <context>
claims_file: docs/domain/<context>/claims.yml
# check_drift.sh --sync records sha256 per protected path
synced_digests:
tool: quint <version>
protected_paths:
  - specs/<context>/model.qnt
  - src/<context>/decide.rs
  - src/<context>/evolve.rs
claims:
  - id: CLM-002
    spec: specs/<context>/model.qnt::inv_no_double_payment
    mode: verify                    # verify | run
    max_steps: 10                   # recorded exploration bound
    max_samples: 1000               # only for run
    seed: 42                        # only for run
    run_note: "max-steps 15 timed out (INDETERMINATE) at 180s"  # attempted bound note (optional)
    result: PASS                    # PASS | PASS_SIMULATION | FAIL | INDETERMINATE
    assumptions: Payment is recorded only once; retries use the same order ID.
    scenarios: Paying an already-paid order / paying a different order.
    conformance_scope: Verify that the implementation decide rejects payment on an already-paid order and does not add a record.
    mutant_evidence: specs/<context>/evidence/CLM-002-mutant.json
    mutant_note: removed already-paid guard
    conformance_test: tests/acceptance.rs::...
    decision_ref: dec-...           # required for PASS_SIMULATION (human approval reference)
witnesses:
  - claim: CLM-002
    spec: specs/<context>/model.qnt::wit_payment_reaches_paid
    mode: verify
    max_steps: 10
    scenario: An unpaid order can be paid and reach the paid state.
    evidence: specs/<context>/evidence/wit_payment_reaches_paid.witness.json
```

Run `<fddd-review>/scripts/check_drift.sh specs/<ctx>/coverage.yml` from the repository root (`<fddd-review>` is the fddd-review skill directory, `<ctx>` is the target context name). To sync, pass `--sync` right after the script name. Claims are checked against `claims_file`. One Claim may be mapped to multiple invariants or mutant evidences. `CLEAN` indicates full coverage of Claim IDs, matching contents of protected paths, and complete results and evidence.

## 3. Recording Rules

- Only `PASS` / `PASS_SIMULATION` / `FAIL` / `INDETERMINATE` are allowed for `result`. `FAIL` and `INDETERMINATE` cause `check_drift.sh` to report `INCOMPLETE` (exit 3); any value outside this allowed set—including the runner's `ERROR`—causes `check_drift.sh` to report `ERROR` (exit 2). Resolve a runner `ERROR` before recording a result.
- Every `PASS` / `PASS_SIMULATION` Claim entry must include `assumptions`, `scenarios`, `conformance_scope`, `max_steps`, and `mutant_evidence`. `PASS_SIMULATION` also requires `decision_ref` (reference to human approval).
- The `mutant_evidence` JSON must contain `mutant_killed: true`. The `witnesses[].evidence` JSON must contain `status: FAIL` and `violation: true`.
- Put notes on `run` in `run_note`, and record exploration bounds in `max_steps` (plus `max_samples` and `seed` for simulation).
- When any file in `protected_paths` differs from `synced_digests`, `fddd-review` (`<fddd-review>/scripts/check_drift.sh`) detects it as spec drift. On implementation completion, update `conformance_test` in `fddd-implement-verify` and re-sync `synced_digests` with `check_drift.sh --sync`.

## 4. Evidence Generation Script

Record the model's sha256, exploration bound, mutation details, and verifier version in a single JSON file. Run the script from the repository root and write to `specs/<ctx>/evidence/`. The example below is a generic example for an order context.

```python
import hashlib
import json
import subprocess
import sys

SPEC = "specs/order/model.qnt"
EVIDENCE = "specs/order/evidence/CLM-002-mutant.json"
SKILL_DIR = "<path to the fddd-formal-verify skill>"
RUNNER = SKILL_DIR + "/scripts/run_quint.sh"
MUTANT = SKILL_DIR + "/scripts/check_mutant.py"
OLD = "    if (alreadyPaid) error(\"duplicate payment\"),\n"
NEW = "    if (false) error(\"duplicate payment\"),\n"

def version(command):
    return subprocess.run(command, capture_output=True, text=True).stdout.strip()

def sha256(path):
    with open(path, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()

result = json.loads(subprocess.run(
    [sys.executable, MUTANT, "--file", SPEC, "--old", OLD, "--new", NEW,
     "--", RUNNER, "--mode", "verify", "--max-steps", "10", "{spec}", "inv_no_double_payment"],
    capture_output=True, text=True, check=False,
).stdout)
evidence = {
    **result,
    "spec": SPEC,
    "spec_sha256": sha256(SPEC),
    "tool_version": version(["quint", "--version"]),
    "expected": "KILLED (FAIL + violation)",
    "mutation": "already-paid guard removed",
}
with open(EVIDENCE, "w", encoding="utf-8") as f:
    json.dump(evidence, f, ensure_ascii=False, indent=1)
    f.write("\n")
```

- Recompute `spec_sha256` on every run so stale evidence does not remain after modifying the model.
- Even when overwriting an existing evidence file, first confirm the result matches expectations (`mutant_killed: true`).
- For reachability witnesses as well, attach `expected: "FAIL (reachable)"` and verify `status: FAIL` and `violation: true` before writing.

## 5. Reachability Witnesses

Reachability asserts that "the given business scenario can be reached." The expected passing outcome is a counterexample (`FAIL` + `violation: true`); `PASS` means no counterexample was found, i.e., not reached within the recorded bounds.

```quint
// Negate the target condition as an invariant so reaching it produces a counterexample.
val wit_payment_reaches_paid: bool = not (exists o in orders.keys() {
  status(o) == Paid
})
```

- Run `scripts/run_quint.sh --mode verify --max-steps <N> <spec.qnt> wit_<scenario>` and confirm `FAIL` + `violation: true`.
- Save the evidence to `specs/<ctx>/evidence/wit_<scenario>.witness.json` with `spec` (path relative to the repository root), `spec_sha256`, `status: FAIL`, `violation: true`, and `max_steps`; `check_drift.sh` detects stale evidence only when both `spec` and `spec_sha256` are present.
- Record `claim` (the `formal-check` Claim this reachability witness supports), `scenario`, `max_steps`, and `evidence` in `witnesses[]` of `coverage.yml`. `check_drift.sh` checks `status` and `violation` in the evidence and reports missing evidence, `PASS`, or `INDETERMINATE` as `INCOMPLETE`.
- A witness does not replace safety `PASS`. Keep the invariant's `PASS` and mutant-kill evidence separately in the `claims[]` entry for the same Claim.

## 6. Exploration Bounds and Cutoffs

- Record the attempted bound in `max_steps` (`max_samples` and `seed` for simulation), and note unreached bounds or timeouts in `run_note`.
- `PASS` means no violations within the recorded bounds; make no safety claims beyond those bounds.
- Treat cutoffs before reaching the bound, timeouts, or missing tools as `INDETERMINATE` and never as a pass.
