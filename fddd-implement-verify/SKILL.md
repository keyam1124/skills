---
name: fddd-implement-verify
license: MIT
description: Based on verified type definitions (and formal specifications when formal-check Claims exist), implement the pure functional domain core (decide / evolve / derived views) and thin I/O shell, and verify before completion with property-based tests (PBT), example-based tests (EBT), and golden / conformance tests. Also use for bug fixes on existing code ("X slips through", "fix X", "〜が通ってしまう", "〜を直して"), adding tests, and testing against real stores ("verify against the real store too", "実ストアでも検証して"). Triggers on "implement pure core", "write decide/evolve", "write PBT and EBT", "implement with I/O sandwich", "純粋コアを実装", "decide/evolve を書く", "PBT と EBT を書く", "I/O サンドイッチで実装", etc. Do not use for initial requirements discovery, type-only upfront design, creating formal verification models, or independent PR review.
---

# Pure Core Implementation, Thin Shell, and Pre-Completion PBT×EBT Verification

Implement the pure core and thin I/O shell without weakening finalized type definitions or formal specifications, and confirm completion using actual test execution logs as primary evidence. Degree of freedom: medium–low.

For script paths, `scripts/...` is relative to this skill's directory, and `<skill-name>/scripts/...` (for example, `<fddd-discover>/scripts/check_claims.sh`) is relative to that skill's directory. Run both with the repository root as the working directory.

## Conditional Reference Files (Read Only When Needed)

- Checking Functional Core / Imperative Shell, I/O sandwich, dependency elimination, and free-function design → `references/core-and-shell.md`
- Checking PBT×EBT hybrid design, golden round-trip, and conformance tests → `references/pbt-and-conformance.md`

## Reproducing Bugs

When fixing a bug, before editing any source code, execute the operation through the reported entry point (CLI, API, store, etc.) and record the inputs, initial state, and difference between expected and observed results. Turn the reproduced operation into a failing test and observe its failure before fixing. Isolate the root cause, and after fixing, repeat the same test and operation from the same entry point and conditions. For operations expected to be rejected, verify both the error and the persisted state. When reproduction fails, continue narrowing down observations and conditions, and report any remaining missing conditions and the attempts and their results as unconfirmed.

## Procedure

1. **Constraint immutability principle (highest priority):**
   - Never weaken type constraints, Claims, or external contracts defined in `fddd-type-model` (downgrading types or removing checks is prohibited). Only when relaxing a constraint becomes unavoidable, trigger the emergency brake, stop implementation, state the reason, and confirm with the user.
   - Internal refactors or type improvements that preserve or strengthen invariants proceed directly and are confirmed in the final report and independent `fddd-review`.
2. **Test-first (derive from `claims.yml` and types):**
   - Write tests upfront for expected behaviors, rejections, and state transitions from each Claim in `claims.yml` and the type-phase signatures. Write EBT with fixed IDs and fixed timestamps (one assertion per case), and target PBT at invariants and transition laws.
   - Run the target tests against the type-phase stubs (`todo!("CLM-xxx")`, etc.) and verify in actual logs that they fail due to unimplemented stubs (`todo!` panic or unimplemented error) or assertion failures. A failure from compile errors alone means the tests did not run, so minimally adjust stubs and re-run.
   - Implement the body only after observing the failure. For existing bug fixes, the failing test from "Reproducing Bugs" serves as this step.
3. **Implement the pure domain core:**
   - Implement every `todo!("CLM-xxx")` or similar stub placed during the type phase, leaving zero stubs or panic paths in non-test code.
   - Consolidate preconditions shared between writes and replay into pure predicate functions. Make `decide` reject violations and `evolve` a total function that applies recorded events without rejecting them. Check write-only constraints in `decide`.
   - Keep I/O, environment variables, processes, current clock, randomness, ID generation, and stdout out of the core. Pass timestamps, IDs, and loaded data as arguments from the shell.
4. **Implement the thin Imperative Shell (I/O sandwich):**
   - Align every use case to `[Shell] read / determine time & IDs → [Core] fold + decide → [Shell] write / output`.
   - Do not create abstract catch-all classes like `Service`, `Manager`, or `Helper`; use concretely named store types and free functions expressing responsibilities.
5. **Expand PBT × EBT × Golden × Conformance tests:**
   - Bring the tests written upfront to a passing state against the implementation. Write core tests with fixed IDs, fixed timestamps, and **zero I/O**.
   - Lock down invariants and state transition laws with PBT, boundary values, acceptance scenarios, and formal counterexample equivalents with EBT, and persistence/API contracts with golden byte-exact round-trip tests.
   - **Matching `formal-check` against the implementation:** For each Claim, choose a [verification method](references/pbt-and-conformance.md#2-conformance-verification-connecting-specs-and-implementation) and record the test reference, matched behavior, and scope in `coverage.yml`.
   - Whenever a conformance test is newly added or modified, or its target guard or operation order changes, run `scripts/check_impl_mutant.py` to break that single spot in the implementation and verify detection. Using a temporary copy containing uncommitted working-tree changes, the script checks that the unmodified implementation passes, the mutant fails with the target test output matching `--expect`, and the working tree remains unchanged. Save the output JSON. When `killed: false`, follow `reason`: strengthen the test if the mutant did not fail it, or fix the original test, mutation, or `--expect` otherwise and re-run. Only after finishing this check and implementation conformance should you follow the [coverage sync procedure](../fddd-formal-verify/references/quint-patterns.md#2-specsctxcoverageyml-template).
6. **Verification-Before-Completion and automated audit:**
   - When `docs/domain/<ctx>/claims.yml` exists, update `status` to `verified` and `enforcement` to the actual code/test locations for verified Claims.
   - **Never report completion until you verify exit code 0 in actual execution logs** for formatting, strict type checking / linter, full test suite, and documentation checks.
   - In end-to-end execution (`fddd`), immediately after all verification commands PASS, **automatically run `fddd-review` in an isolated context (read-only subagent)**. Pass the branch point commit (`git merge-base HEAD <mainline>`) as the base ref, the target context name as `ctx`, and the pure core directory as `--core`.
   - Fix and re-verify Critical / High findings. If a finding is still unresolved after two fix-and-re-review rounds on the same finding, do not start a third fix; hand back to the human with the remaining findings, attempted fixes, and observed results.
   - Explicitly record decisions provisionally adopted without confirmation (**Assumptions**) and **Out-of-skill actions / Deviations from skills** (actions not documented in skills, or behaviors differing from skills; write `None` if not applicable) in the final report. Propose any decision worth making permanent to the decision destination specified by the project's workflow rules and record its reference.

## Verification Commands (Project Rules Take Precedence When Defined)

- **Rust**: `cargo fmt --all -- --check` / `cargo clippy --workspace --all-targets -- -D warnings` / `cargo test --workspace` / `RUSTDOCFLAGS="-D warnings" cargo doc --workspace --no-deps`
- **TypeScript**: `tsc --noEmit` / linter / test runner
- **Go**: `gofmt -l .` / `go vet ./...` / `go test ./...`
- **Python**: `mypy --strict` (or `pyright`) / linter / `pytest`

## Pass Gate and Return Paths

- **Pass criteria:** Constraint immutability upheld, zero stubs (`todo!`, etc.), test-first failure logs and post-implementation passing logs verified, conformance tests and `coverage.yml` re-sync completed if `formal-check` Claims exist, all verification commands PASS (actual logs verified), documentation and tests updated together for specification changes, delivery and verification-recording steps defined by the project's workflow rules completed, and independent `fddd-review` completed in end-to-end runs (zero Critical / High findings, or handed back to the human with records if still unresolved after two fix-and-re-review rounds on the same finding).
- **Return paths:** Only when an emergency brake condition is discovered during implementation (a specification defect causing major rework, external contract break, or constraint downgrade), avoid ad-hoc workarounds, return to `fddd-discover`, and confirm with the human.
