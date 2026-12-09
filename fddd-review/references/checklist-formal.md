# Formal Verification Soundness and Anti-Vacuity Audit Checklist

Inspect this checklist whenever `specs/` exists in the project or a change involves `formal-check` Claims in `claims.yml`.

- [ ] Does `specs/<ctx>/coverage.yml` record `synced_digests`, `protected_paths`, and mappings to every Claim ID?
- [ ] Does every `claims[]` entry include `assumptions`, `scenarios`, `conformance_scope` (matched behaviors and scope), and `max_steps` (recorded exploration bound)?
- [ ] For every verified invariant, is there counterexample-backed mutant-kill evidence with a guard removed (`mutant_killed: true` in `<fddd-formal-verify>/scripts/check_mutant.py` output for Quint)?
- [ ] Does every `PASS_SIMULATION` entry have a human-approval reference (`decision_ref`)?
- [ ] Do reachability assertions have `witnesses[]` entries whose evidence has `status: FAIL` and `violation: true` (a counterexample proves reachability)?
- [ ] Does the record distinguish `PASS` ("no violations within the recorded bounds") from `INDETERMINATE` ("aborted before reaching bounds, timed out, or missing tool"), and never silently treat `INDETERMINATE` as a pass?
- [ ] Are Lean / Dafny / similar models free of `sorry`, unapproved `axiom`s, `{:verify false}`, or other proof escapes?
- [ ] Are counterexamples and verification results explained using domain terms from `glossary.md`, without the AI unilaterally assuming `undecided` business decisions?
- [ ] Are temporary verifier artifacts such as `_apalache-out` absent from repository commits?
