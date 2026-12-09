---
name: fddd-type-model
license: MIT
description: Based on glossary.md, events.md, and claims.yml, design algebraic data types (ADTs), newtypes, state-transition type signatures, Result-typed errors, and external boundary schemas type-first before writing implementation logic. Triggers on "type modeling", "ADT design", "model state transitions in types", "lock down type signatures first", "型モデリング", "ADT設計", "状態遷移を型で表す", "型シグネチャを先に固める", etc. Do not use for implementing business logic, DB/infrastructure implementation, running formal verification models, or PR review.
---

# Type-First Design for Functional ADTs, State Machines, and Boundary Schemas

Before writing implementation bodies, rule out all invalid states preventable by the compiler through type definitions and transition signatures. Degree of freedom: medium. Do not write logic bodies until type checking passes.

For script paths, `scripts/...` is relative to this skill's directory, and `<skill-name>/scripts/...` (for example, `<fddd-discover>/scripts/check_claims.sh`) is relative to that skill's directory. Run both with the repository root as the working directory.

## Conditional Reference Files (Read Only When Needed)

- Checking rules for ADTs, state enums, two-layer commands, and external representations → `references/adt-and-state.md`
- Checking Parse-don't-validate at external boundaries, error types, and prohibited constraint evasion → `references/boundary-defense.md`
- Referencing concrete patterns when the target language is Rust → `references/rust-patterns.md`
- When project-specific library choices or conventions (`AGENTS.md`, `.claude/rules/*.md`, etc.) exist, those take precedence.

## Procedure

1. **Check prerequisites and read primary artifacts:**
   - Read `docs/domain/<ctx>/glossary.md`, `events.md`, and `claims.yml`, and verify that `<fddd-discover>/scripts/check_claims.sh` returns `gate` = `PASS` (valid structure, zero `blocking: true` `undecided` Claims, and passing coverage for all `verified` `formal-check` Claims). Except for local type changes on existing code (Scenario C), if these are missing or blockers remain, return to the `fddd` router or `fddd-discover` first.
   - Extract all Claims categorized as `type-enforced`.
   - When multiple reasonable options exist for state ownership or public boundaries, inspect call sites and sketch at least two candidates with their types and call examples. Apply the same external-contract operations to each option, fill in every column of the table below in the final report, and state the chosen option and rationale. For local changes whose shape is fixed by an existing contract, cite that contract and proceed.

     | Option | State Owner | Call Example per Operation | Enforceable Claims (Type / Runtime) | What Callers Need to Know |
     |---|---|---|---|---|
2. **Organize modules by domain concept:**
   - Do not dump types into one file by kind such as `types.*` or `models.*`; split files by domain concept (concern). Judge by whether types that change for the same reason live in the same file and whether unrelated concepts are mixed into one file.
3. **Design value objects and boundary parsing:**
   - Represent all primitives such as IDs, keys, names, and monetary amounts as newtypes with validating smart constructors (`parse` / `new`).
   - Always route serialization boundaries through smart constructors as well (never let raw deserialization bypass validation).
4. **Define types for state machines, commands, and events:**
   - Prohibit flat structures using `bool` + `Option` or multiple `Option`s; represent states paired with their valid data as sum types (ADTs / enums).
   - Split commands with different preconditions—such as create and update—into two layers (e.g., `Create` / `Update(OpenOrderCommand)`), and share payload structs between commands and events when operations share multiple identical fields.
5. **Finalize pure transition signatures (stubs only):**
   - Finalize the function signatures for `decide(state, cmd, ctx) -> Result<Event | Vec<Event>, DomainError>`, `evolve(state, event) -> State`, and derived views.
   - **Stub exception rule:** Only during this type-first phase, unimplemented function bodies may use stubs such as `todo!("CLM-xxx")` (or `throw new Error("TODO: CLM-xxx")` in TS). These stubs must reach zero by the pass gate of the next phase, `fddd-implement-verify`; keep them during this phase.
   - Stubs must pass the project's linter without suppressing warnings. In Rust, keep public boundary functions as `pub` stubs and avoid creating unused private helpers (`pub` reachable functions do not trigger `dead_code`). Also make functions intended to be called from tests `pub`. Do not add `#[allow(dead_code)]` or `#[allow(unused)]`.
6. **Prohibit constraint evasion:**
   - Prohibit all constraint-evading behaviors listed in `references/boundary-defense.md` §3.
   - Do not write tautological restatement comments (such as `/// Order ID.`); document only invariants, contracts, and design rationale.
7. **Run type checks and finalize mapping:**
   - Pass the project's linter and type checker (Rust: `cargo fmt --all -- --check` and `cargo clippy --workspace --all-targets -- -D warnings`, TS: `tsc --noEmit` and linter, Go: `gofmt -l .` and `go vet ./...`, Python: `mypy --strict` / `pyright` and linter, etc.). Leave the repository in a state where project CI passes even if committed right after the type phase.
   - Do not suppress warnings. Resolve any `dead_code` warnings on stubs via public boundaries, test references, or removing unused helpers.
   - Map concrete types and signatures to every `type-enforced` Claim in `claims.yml`.

## Pass Gate and Return Paths

- **Pass criteria:** Project linter and type checker pass without warning suppression, and every `type-enforced` Claim in `claims.yml` is linked to a concrete type or signature. In end-to-end execution (`fddd`), proceed directly to `fddd-formal-verify` (if `formal-check` Claims exist) or `fddd-implement-verify`.
- **Category adjustment and return paths:**
  - If a Claim marked `type-enforced` turns out to be better suited for runtime checks and can move to `test-enforced` or `formal-check` without weakening the Claim's `statement`, update its `category` in `claims.yml` and continue.
  - Only if an emergency brake condition is hit (specification contradiction causing major rework, external contract break, or deleting/relaxing a Claim), return to `fddd-discover` and confirm with the human.
