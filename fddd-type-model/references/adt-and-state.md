# ADT, State Machine, and Command Design Rules

## Contents
1. Combining Product and Sum Types
2. Representing States and "Absence"
3. Two-Layer Commands and Payload Sharing
4. Exhaustive Match and External Representation (serde)

---

## 1. Combining Product and Sum Types

- **AND is a product (struct):** A tuple of values that are all required simultaneously.
- **OR is a sum (enum):** Mutually exclusive cases. Give each variant only the data that is meaningful in that case.
- **Common parts outside, varying parts inside:** Put fields shared across all variants (`event_id`, `occurred_at`, `actor`, etc.) into an outer struct (envelope) rather than duplicating them per variant.
- Any type that can represent more states than the specification allows becomes a breeding ground for invalid states.

## 2. Representing States and "Absence"

- Prohibit flag + `Option` pairs such as `is_cancelled: bool` + `cancelled_at: Option<Timestamp>`; use a state enum such as `Active | Cancelled { at: Timestamp }`.
- Do not represent "at least one of" with multiple `Option`s (which allows all `None`). Use a sum type.
- Represent domain-meaningful "absence" (such as unshipped, excluded, or on hold) as named variants rather than `Option`.
- Do not store kinds or states as strings (`kind: String`, `status == "paid"`). Parse them into enums at the boundary.

## 3. Two-Layer Commands and Payload Sharing

- Split commands with different preconditions (such as create vs. update) into two layers (e.g., `OrderCommand::Create(PlaceOrder) | OrderCommand::Update(OpenOrderCommand)`).
- Deriving the decision-time state as a borrowed view from an existing projection (e.g., `CommandState<'a> { Uncreated, Open(&'a OrderProjection), Closed }`) eliminates dead match arms in the type system without breaking replay compatibility with historical logs.
- When an aggregate has many operations, nest `OpenOrderCommand` into per-concept subcommands (`payment::Command`, `shipping::Command`, etc.), and place `decide` and complex replay logic in each concept module.
- Share a named payload struct for operations where a command and event share multiple identical fields.

## 4. Exhaustive Match and External Representation (serde)

- Do not write `_ =>` in a `match` on a domain enum so missing variants are caught as compile errors when new variants are added.
- Do not add `#[non_exhaustive]` to domain enums (only if unavoidable for public crate compatibility, and document the reason in `///`).
- Consolidate behavior into a single `match` function over the enum rather than per-variant trait implementations (`dyn` dispatch).
- For externally exposed enums, explicitly specify serde representation using internal tagging `#[serde(tag = "<discriminator>", rename_all = "snake_case")]` (e.g., `"type"`; newtype variants wrapping a struct serialize flat without `flatten`) or adjacent tagging (`tag` + `content`). `#[serde(untagged)]` is prohibited.
- To avoid breaking external contracts (persistence formats, APIs), preserve the serde wire shape when refactoring types and verify it with golden round-trip tests.
