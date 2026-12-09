# Bounded Context, Physical Boundaries, and Specification Drift Audit Checklist

## Functional Core / Imperative Shell and Bounded Contexts

- [ ] Is the core directory free of time, randomness, ID generation, files, networking, environment variables, processes, and stdout?
- [ ] Are timestamps, IDs, and loaded data passed as arguments rather than injected via traits (single-implementation `trait Repository` / `Clock`, etc.)?
- [ ] Are pure core directories partitioned by Bounded Context, with no pure derived models (such as read views) floating outside the core?
- [ ] Are I/O shell operations consolidated in a shell directory (`adapters/`, etc.), with no stray top-level files or `*Service` / `*Manager` types?
- [ ] Is dependency direction strictly one-way (`shell -> pure core`), verified by an automated dependency-direction test if one exists (e.g., checking crate dependencies via `cargo metadata` in Rust), or by inspecting imports otherwise?

## Specification Drift, Goalpost Moving, and External Contracts

- [ ] Was specification drift checked across both diffs (never inspect only unstaged changes)?
  - `git diff <base-ref>...HEAD -- docs/domain/` (changes committed since branching)
  - `git diff HEAD -- docs/domain/` (uncommitted changes in the working tree)
- [ ] In the diffs above, were any existing claims silently deleted or relaxed, or any `formal-check` silently downgraded?
- [ ] Do `assumption` entries in `events.md` hide any high-rework issues or external contract changes that should have been `blocking`?
- [ ] When `check_drift.sh` reports changes in `protected_paths` (mismatch with `synced_digests`), were re-verification and `synced_digests` updates via `check_drift.sh --sync` performed?
- [ ] Are external contracts (persistence, API, CLI) intact and passing golden round-trip tests?
- [ ] When user-facing operations changed, do command examples in the README and documentation match the actual code?

## Changes to Verification Files

- [ ] Are all changed gate scripts, `coverage.yml`, `claims.yml`, fixtures, goldens, and tests listed in `audit.sh --diff`'s `VERIFY-FILES` enumerated?
- [ ] Is every change necessary for the current request and free of verification weakening (added exclusions, lowered bounds, or deleted evidence are High or above)?
