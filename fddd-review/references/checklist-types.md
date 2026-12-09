# Types, Constraint Evasion, and State Transition Audit Checklist

## Constraint-Evading Behavior (Highest-Priority Detection)

The single source of truth for the definition and full list of constraint-evading behavior is [boundary-defense.md §3](../../fddd-type-model/references/boundary-defense.md#3-prohibiting-constraint-evading-behavior). `audit.sh`'s CE / CE-PROOF checks only flag line-scannable items; inspect the remaining items in actual code.

- [ ] Does the code avoid every §3 item (regressing to Validate, Don't Parse; type downgrading; String Stuffing; dummy branches; warning suppression; proof escapes)?
- [ ] When adding a new feature, were all type definition files that the new feature requires updated?

## Types, Invariants, and Errors

- [ ] Are IDs, keys, names, etc. constructed exclusively via newtype + validating `parse` / `new`, including through serde?
- [ ] Are states represented without `bool` + `Option` or multiple `Option`s?
- [ ] Are all `match` statements on domain enums free of `_ =>` and enumerating every variant?
- [ ] Are domain enums free of `#[non_exhaustive]` and `#[serde(untagged)]`?
- [ ] Is non-test core code free of `unwrap` / `expect` / `panic!` / `unreachable!` / `todo!` / `unimplemented!` (including type-phase stubs)?
- [ ] Do core error enum fields hold domain types, with no `anyhow` or `String` errors leaking into the core?

## State Transitions and Readability

- [ ] Are validation rules free of duplicate maintenance between `decide` and `evolve` (consolidate precondition definitions in one place; use `decide` to reject violations, and make `evolve` a total function that never rejects recorded events)?
- [ ] Are commands with different preconditions (create vs. update) split into two layers, with no dead match arms or field repacking?
- [ ] Are types, functions, and files separated by domain concept (judged by mixed concerns and growing relay dispatches)?
- [ ] Are public `&mut` parameters and proliferations of tautological restatement comments absent?
