# Boundary Defense (Parse, Don't Validate), Error Design, and Prohibiting Constraint Evasion

## 1. Parse, Don't Validate

- Parse external input (CLI arguments, HTTP requests, environment variables, files) into domain types **once at the boundary**, and trust those types inside the core without re-validating.
- Do not pass primitives (`String`, `u64`, etc.) around for IDs, keys, names, or amounts.
- At serialization boundaries (serde), use `#[serde(try_from = "String", into = "String")]` so JSON keeps plain strings while deserialization always runs through the smart constructor.
- Keep CLI parser or web framework concerns (`clap::ValueEnum`, etc.) out of domain types; convert with `From` / `TryFrom` in the shell.

## 2. Error Types and Railway-Oriented Programming

- Define core failures as structured error enums (`thiserror` in Rust) so callers can branch with `match`.
- Give error fields domain types (`OrderId`, `Sku`, etc.) rather than `String`.
- Restrict type-erased errors (`anyhow::Error` / `Box<dyn Error>`) to the outermost application shell (around `main`).
- Do not use `unwrap()` / `expect()` / `panic!` / `unreachable!` / `todo!` in non-test core code (type-first stubs follow the exception rule in `fddd-type-model` step 5).

## 3. Prohibiting Constraint-Evading Behavior

This list is the single definition of constraint-evading behavior. The `fddd-review` checklist and `audit.sh` reference this definition; `audit.sh` flags only the line-scannable items as candidates. When facing type errors, all of the following workarounds are prohibited:
1. **Regressing to Validate, Don't Parse:** Scattering defensive branches such as `if s.is_empty()` inside the core instead of parsing into a type.
2. **Type downgrading:** Weakening a `NonEmpty`, newtype, or ADT specified in design or Claims down to a plain array, `Int`, or `String`.
3. **String Stuffing:** Stuffing arbitrary strings into an unrelated error variant instead of extending the error enum.
4. **Dummy branches / swallowing:** Masking missing variants with `_ => Ok(())` or empty branches when adding a variant.
5. **Warning suppression:** Silencing checks with `#[allow(clippy::...)]`, `@ts-ignore`, `eslint-disable`, `-Wno-incomplete-patterns`, etc.
6. **Proof escapes:** Bypassing proofs in Lean / Coq / Dafny with `sorry`, `admit`, unapproved additions of `axiom`, `{:verify false}`, etc.
