---
name: fddd-formal-verify
license: MIT
description: Use when checking completion status from existing verification evidence (e.g., "verify whether formal verification is complete", "形式検証が完了しているか確認して"). Also use when modeling formal-check Claims—such as multi-step transitions, concurrent operations, permissions, and reachability—in Quint / Alloy 6 / TLA+ / Z3 / Lean 4, and running model checking, mutation verification (anti-vacuity checks), and counterexample analysis.
---

# Formal Specification, Model Checking, and Anti-Vacuity Verification

Treat verifier execution outputs and counterexamples found on mutated models as primary evidence. Checking completion status ends by cross-checking existing evidence. When asked to create/modify a model or run verification, follow the recommended 6 steps below. The steps are in recommended order; when an existing model already has sufficient evidence, stages may be combined. What cannot be omitted is the pass-gate evidence (model, exploration bounds, passing results, mutant-kill evidence, and `coverage.yml` records).

For script paths, `scripts/...` is relative to this skill's directory, and `<skill-name>/scripts/...` (for example, `<fddd-discover>/scripts/check_claims.sh`) is relative to that skill's directory. Run both with the repository root as the working directory.

## Checking Completion Status

1. Run `<fddd-review>/scripts/check_drift.sh specs/<ctx>/coverage.yml`. If missing coverage, `INCOMPLETE`, or content drift is detected, report incomplete together with the affected Claim IDs or paths. If the check itself cannot run, report the reason and what scope could be checked.
2. If `CLEAN`, cross-check the coverage entries and `specs/<ctx>/evidence/` results, exploration bounds, and anti-vacuity evidence against the current text of every target Claim. If all pass-gate conditions are met, report completion on record and the verified bounds; otherwise report the missing evidence and affected Claim IDs.
3. Return the verdict based on existing records without modifying the working tree. Only run model checking or regenerate evidence within the scope of an execution request.

## Conditional Reference Files and Scripts

- Deciding which formal verification tool to use → `references/tool-selection.md` (default is **Quint**)
- Quint progressive modeling, `coverage.yml` format, and evidence log layout → `references/quint-patterns.md`
- Running Quint (shared budget across typecheck and search, `verify`/`run` separation, strict `ERROR`/`FAIL`/`INDETERMINATE` separation, safe JSON output) → `scripts/run_quint.sh`
- Mutant-kill verification and JSON output usage → `scripts/check_mutant.py --help` (`--file` with `--old` / `--new` handles creating the mutation, verifying the baseline passes, and cleaning up)

## Recommended 6 Steps (Pass-Gate Evidence Is Mandatory)

1. **Check prerequisites and extract target Claims:**
   - Extract `formal-check` Claims from `docs/domain/<ctx>/claims.yml`. If missing or blockers remain, return to the `fddd` router.
   - Choose a tool according to `references/tool-selection.md`. Write in native syntax without wrapping in a custom DSL.
2. **Progressive modeling:**
   - Define types, initial state, atomic actions, and invariants in order, checking each stage. See [Progressive Modeling](references/quint-patterns.md) for Quint structure.
   - When an existing implementation exists, do not write a textbook model; model operations with a 1-to-1 correspondence to real code symbols.
3. **Model checking with explicit exploration bounds and time budget:**
   - Record exploration bounds and execution timeout according to the project's command conventions. `run_quint.sh --timeout` sets the combined budget for typechecking plus search in a single runner invocation.
   - **Standardize verdict definitions:**
     - `PASS`: No violation found within the recorded bounds (`max_steps`, etc.). This is a bounded exploration result and makes no claim beyond the recorded bounds.
     - `PASS_SIMULATION`: `run` (simulation) finished without finding a counterexample across the recorded seed, depth, and sample count. Requires human approval (`decision_ref` in `coverage.yml`).
     - `FAIL`: A counterexample was found (invariant violation).
     - `INDETERMINATE`: Aborted before reaching the recorded bounds, timed out, or the tool is not installed so verification could not complete.
     - `ERROR`: Typecheck, syntax, import, or runtime error; presence of violations cannot be determined.
   - Save the chosen verifier's result together with exploration bounds as evidence for `PASS`. For Quint, use `scripts/run_quint.sh --mode verify <spec.qnt> <invariant>`. If `--mode run` completes without detecting a counterexample, record `PASS_SIMULATION` along with seed, depth, and sample count.
   - **Never treat `INDETERMINATE` as a pass.**
   - Exits from `INDETERMINATE`: First try adjusting exploration bounds or simplifying the model to reach `PASS`. If unresolvable and it becomes necessary to report a missing tool, compromise verification scope (switching to `PASS_SIMULATION`), or withdraw `formal-check`, trigger the emergency brake and ask the human.
4. **Anti-vacuity verification (mutant killing):**
   - First confirm the original model produces `PASS` (or `PASS_SIMULATION` within the agreed bounds) on the target invariant.
   - Create a mutated model by removing one guard condition or precondition and check for a counterexample to the target invariant. For Quint, run `scripts/check_mutant.py --file <spec.qnt> --old <text> --new <text> -- <runner...> {spec}`. The script verifies the baseline passes, writes a temporary mutant file in the same directory, checks that the mutation altered the content and produced `FAIL` + `violation`, and deletes the temporary file. Save the kill-verdict JSON under `specs/<ctx>/evidence/`. For other verifiers, save the counterexample and execution output for the same invariant.
   - If a mutant survives, do not immediately conclude "vacuous"; revert to `INDETERMINATE`, isolate whether the cause is (1) an equivalent mutant / redundant guard, (2) insufficient exploration bounds, or (3) a vacuous / unreachable invariant, and fix it.
5. **Translate into domain terms and document assumptions:**
   - **On counterexample:** Translate the trace into domain terms from `glossary.md`, explaining "which sequence of domain operations violated which Claim."
   - **On `PASS`:** Summarize the assumptions, exploration bounds, and reachable domain scenarios in domain terms so it is clear that the intended domain transitions were checked.
6. **Persist primary artifacts:**
   - Save the model itself in `specs/<ctx>/*.qnt` (etc.), and execution logs and mutant-kill evidence in `specs/<ctx>/evidence/`.
   - Create or update `specs/<ctx>/coverage.yml` following `references/quint-patterns.md` §2 to map evidence to every `formal-check` Claim. For each Claim, record `assumptions`, `scenarios`, `conformance_scope` (behaviors and scope matched against implementation), and `max_steps` (recorded exploration bound). When `protected_paths` includes implementation files, finish matching against the implementation in `fddd-implement-verify` before syncing; when protecting only the model, sync using the command in that section after model checking passes.
   - Record **reachability** under `witnesses[]`. A witness passes when it produces a counterexample showing "that scenario is reachable", requiring evidence with `status: FAIL` and `violation: true`. `PASS` (no counterexample) means not reached within the recorded bounds and remains incomplete.

## Pass Gate and Return Paths

- **Pass criteria:** For every target `formal-check` Claim, `PASS` (or `PASS_SIMULATION` within human-approved bounds with `decision_ref`), mutant-kill evidence with a counterexample for every invariant, `witnesses[]` and `FAIL` + `violation` evidence for Claims involving reachability, `assumptions`, `scenarios`, `conformance_scope`, and `max_steps` on each Claim, and updated `specs/<ctx>/coverage.yml`. Verify `<fddd-review>/scripts/check_drift.sh specs/<ctx>/coverage.yml` returns `CLEAN`. In end-to-end execution (`fddd`), proceed directly to `fddd-implement-verify`.
- **Return paths:**
  - If a business rule defect or undecided issue is found, or if an unresolvable `INDETERMINATE` requires a compromise → trigger the emergency brake, return to `fddd-discover`, and confirm with the human (also record any `FAIL` result in `coverage.yml`).
  - If a defect is found that can be closed statically in type definitions (strengthening constraints) → improve the types in `fddd-type-model` and continue.
