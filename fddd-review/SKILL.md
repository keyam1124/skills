---
name: fddd-review
license: MIT
context: fork
argument-hint: "[<base-ref>] [<ctx>] [--core <dir>]..."
allowed-tools: Read, Grep, Glob, Bash(git diff *), Bash(git log *), Bash(git show *), Bash(git status *), Bash(git merge-base *), Bash(git rev-parse *), Bash(git rev-list *), Bash("${CLAUDE_SKILL_DIR}/scripts/audit.sh" *), Bash("${CLAUDE_SKILL_DIR}/scripts/check_drift.sh" *), Bash("${CLAUDE_SKILL_DIR}/../fddd-discover/scripts/check_claims.sh" *)
disallowed-tools: Edit, Write, NotebookEdit
description: Audit fDDD artifacts (claims.yml, coverage.yml, ADT/decide/evolve) in an isolated context (read-only subagent) for constraint-evading behavior (warning suppression, type downgrading, String Stuffing), stale unchanged type files, and specification drift. Triggers on "fddd-review", "constraint evasion check", "spec drift check", "fDDD audit", "制約回避チェック", "仕様ドリフト確認", "fDDD 監査", etc. Do not use for general bug hunting, style review, new implementation, file editing, or initial requirements discovery.
---

# Isolated-Context Audit (Constraint Evasion, Formal Soundness, Drift, and Goalpost Moving)

To eliminate implementation-session bias, run in a **read-only isolated context (subagent)** (in Claude Code via `context: fork`; in Codex and other harnesses as a read-only isolated task). In end-to-end execution (`fddd`), this runs automatically after `fddd-implement-verify` completes, and follows the same procedure for standalone audits (Scenario D). Never edit files; return an audit report with severities (Critical / High / Medium / Low).

For script paths, `scripts/...` is relative to this skill's directory, and `<skill-name>/scripts/...` (for example, `<fddd-discover>/scripts/check_claims.sh`) is relative to that skill's directory. Run both with the repository root as the working directory.

## Invocation Contract (Arguments and Defaults)

Callers pass `<base-ref> <ctx> [--core <dir>]...` (any element may be omitted). When only a single positional argument is given, treat it as `base-ref` if `git rev-parse --verify <token>` succeeds, otherwise as `ctx`. To omit `base-ref` and pass only `ctx`, write `- <ctx>` (`-` represents the default `base-ref`). In Claude Code skills, `$ARGUMENTS` is passed verbatim.

- **base-ref:** Comparison baseline. When `-` or omitted, use `git merge-base HEAD origin/HEAD`; if that fails, use `git merge-base HEAD main`; if neither exists, use `git rev-list --max-parents=0 HEAD` (the root commit). Callers (Scenario D in the `fddd` router, `fddd-implement-verify`) pass the mainline commit from which the branch diverged.
- **ctx:** Target context name. When omitted, infer from `docs/domain/<ctx>/` and `specs/<ctx>/` in `git diff --name-only <base-ref>...HEAD` and `git diff --name-only HEAD`. If zero or multiple candidates match, audit every discovered `ctx` and list them in the report.
- **--core:** Pure core directory (repeatable). When omitted, determine from Directory Layout in `docs/domain/<ctx>/glossary.md`, falling back to the project's workflow rules (`AGENTS.md`, etc.). If indeterminable, run without `--core` and state in the report: "Purity checks A1/A2/A9/A10/A8 were not run" along with the reason.

When missing arguments prevent inferring the audit scope, state the inferred scope and unexecuted gates at the top of the report. Do not compensate by editing files or changing external state.

## Severity Criteria

| Severity | Criteria | Action |
| --- | --- | --- |
| **Critical** | Violates Claims, external contracts, or invariants. Allows data loss or false completion (unverified `verified`, `PASS` without evidence). Bypasses gates or verification to pass. | Cannot deliver. Fix, re-verify, and re-audit. |
| **High** | Allows constructing invalid states or transitions. Diff contains deleted or relaxed Claims or downgraded `formal-check`. Provable with reproduction steps or contract references. | Fix before delivery. If still unresolved after two fix-and-re-review rounds on the same finding, hand back to the human. |
| **Medium** | Current behavior is correct, but evidence coverage is insufficient, tests cannot catch mutations, or boundary/type placement is brittle under future changes. | Fix in the same PR or agree on a tracking item (task/issue) recorded in the report. |
| **Low** | Naming, comments, phrasing, duplication, etc. with no behavioral impact. | Optional. If fixed, include in the same PR. |

Candidates with neither reproduction nor static backing are not assigned a severity and go under Unconfirmed Items.

## Reference Checklists and Automated Audit Scripts

1. First run `scripts/audit.sh --core <core-dir> --diff <base-ref> <target-path>` to surface mechanical candidates. `--diff` inspects both post-branch commits and the working tree, listing changed verification files (`scripts/`, `evals/`, `coverage.yml`, `claims.yml`, `tests/test_*`, fixtures, goldens) under `VERIFY-FILES`.
2. When `specs/*/coverage.yml` exists, run `scripts/check_drift.sh specs/<ctx>/coverage.yml` (without `--sync`) to machine-check diffs between `protected_paths` contents and `synced_digests` (including uncommitted changes), as well as each Claim's result, evidence, and reachability witnesses. For `docs/domain/*/claims.yml`, run `<fddd-discover>/scripts/check_claims.sh docs/domain/<ctx>/claims.yml` to verify structure, unresolved blockers (`blocking: true`), and `PASS` / `PASS_SIMULATION` coverage for `verified` `formal-check` Claims.
3. Read the checklists corresponding to each audit angle and verify each item against the actual code:
   - Types, constraint evasion, errors, and state transitions → `references/checklist-types.md` (the single source of truth for constraint evasion is [boundary-defense.md §3](../fddd-type-model/references/boundary-defense.md#3-prohibiting-constraint-evading-behavior))
   - Formal verification, mutation checks, `INDETERMINATE`, and `sorry` → `references/checklist-formal.md`
   - Bounded contexts, physical directory boundaries, spec drift, and goalpost moving → `references/checklist-architecture.md`

## Audit Procedure

1. **Run automated audits:** Execute `scripts/audit.sh` (plus `scripts/check_drift.sh` if `specs/` exists, and `<fddd-discover>/scripts/check_claims.sh` if `docs/domain/` exists) and inspect every surfaced candidate. A non-zero exit code is reported as an unrunnable audit state (e.g., bad path) or a violation. `INCOMPLETE` from `check_drift.sh` identifies incomplete Claims and missing evidence.
2. **Check "files that should have changed but did not":** Beyond the diff itself, check whether type definitions, error enums, event contracts, or `coverage.yml` that ought to be updated for a new feature or error were left untouched.
3. **Focus checks on constraint evasion, vacuous verification, and goalpost moving:**
   - Check every item of constraint-evading behavior against [boundary-defense.md §3](../fddd-type-model/references/boundary-defense.md#3-prohibiting-constraint-evading-behavior). `audit.sh`'s CE / CE-PROOF rules only flag line-scannable items; inspect the rest via the checklists and actual code.
   - Check specification drift across both diffs (never inspect only unstaged changes):
     - `git diff <base-ref>...HEAD -- docs/domain/` (changes committed since branching)
     - `git diff HEAD -- docs/domain/` (uncommitted changes in the working tree)
   - Check that no existing Claim was silently deleted or relaxed, no `formal-check` was silently downgraded, and no high-rework issue was swept under `assumption`.
   - Confirm via `check_drift.sh` that `protected_paths` match `synced_digests`, and verify in `coverage.yml` that counterexample-backed mutant-kill evidence is present, `PASS_SIMULATION` has human approval (`decision_ref`), reachability witnesses produce `FAIL` counterexamples, and `INDETERMINATE` is never treated as passing.
   - List every verification file changed in `audit.sh --diff`'s `VERIFY-FILES` (gate scripts, evaluation harnesses, `coverage.yml`, `claims.yml`, golden fixtures, tests) and confirm each change is warranted by the current request. Report unrelated relaxations or deletions as High or above.
4. **Report output format:**
   - Place a **Gate Results Summary** at the top. Record `Pass` / `Fail` / `Not run` (with reason) per script for automated audits and per angle for checklists. If candidates remain, include their count and breakdown.
   - For each finding, specify **Severity (Critical / High / Medium / Low)**, **File path and line number**, **Reproduction condition or violated invariant**, **Concrete fix**, and **Target skill to return to** (`fddd-discover` / `fddd-type-model` / `fddd-formal-verify` / `fddd-implement-verify`).
   - For behavioral findings, reproduce from the original entry point without modifying the working tree using permitted read-only commands, and attach the command, expected output, and observed output. If reproduction requires disallowed commands or writes, do not execute them and report separately as Unconfirmed (cannot execute). Static violations such as type downgrading or Claim deletion cite the relevant contract and diff as evidence. Candidates without reproduction or static backing go into Unconfirmed Items separate from confirmed findings.

### Example Gate Results Summary

| Gate | Target | Result |
| --- | --- | --- |
| `audit.sh --diff <base>` | `<target-path>` | Pass (12 candidates reviewed, 0 unresolved) |
| `check_drift.sh` | `specs/<ctx>/coverage.yml` | Pass (CLEAN) |
| `check_claims.sh` | `docs/domain/<ctx>/claims.yml` | Pass (gate PASS) |
| Checklist types | Types & constraint evasion | Fail (1 High) |
| Checklist architecture | Boundaries & drift | Not run (no `docs/domain/`) |
