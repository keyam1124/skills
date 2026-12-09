# Formal Verification Tool Selection Matrix

Tools are not interchangeable; each answers a different kind of question. Select using the criteria below and avoid choosing an unnecessarily heavy tool.

| Domain Question to Verify | Recommended Default | Strengths / Rationale | When to Avoid |
| --- | --- | --- | --- |
| Aggregate lifecycles, multi-step business flows, concurrency, retries, idempotency | **Quint** | Expresses TLA+ semantics in a statically typed, programmer-friendly syntax with a seamless `typecheck → run → verify` workflow. | Complex liveness proofs under strict fairness (→ TLA+). |
| Permissions (RBAC), ownership, multi-tenancy, screen transitions, structural/relational constraints | **Alloy 6** | Native relational logic; quickly finds structural bug counterexamples in small scopes (3–5 elements). | Temporal concurrent interleavings or fairness constraints. |
| Liveness under fairness ("is guaranteed to eventually complete") | **TLA+ / TLC** | Strong track record for weak and strong fairness verification. Establish safety in Quint first and migrate only when needed. | Simple safety properties or one-shot generation from natural language. |
| Single pure predicates, conditional branches, config consistency, equivalence of old vs. new logic | **Z3 (SMT)** | Directly decides satisfiability or equivalence without writing a state-machine model. | Multi-step state transitions or temporal properties. |
| Sequential algorithms or implementation code itself | **Dafny / Verus (Rust)** | Benefits heavily from Z3 proof automation with high success rates for implementation verification. | Exploring abstract models at design time. |
| Unbounded universal quantification, algebraic laws, preventing cyclic glossary definitions | **Lean 4** | Enables universal proofs independent of bounds; machine-audits zero `sorry` and zero non-standard axioms. | Searching for state bugs where bounded model checking suffices. |
