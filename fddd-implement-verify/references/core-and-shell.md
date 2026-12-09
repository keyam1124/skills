# Functional Core / Imperative Shell, I/O Sandwich, and Dependency Elimination

## 1. Eliminate Dependencies Instead of Injecting Them

- Do not define or inject `trait Repository`, `trait Clock`, or `trait IdGenerator` in the core.
- Have the shell pass read data, generated IDs, and the current timestamp as arguments into the core, and have the core return "events that occurred" or "notifications to send" as values.
- Introduce traits only when two or more real implementations exist and swapping them is required by the specification (place them in the shell and keep them out of domain function signatures).

## 2. The I/O Sandwich Shape

```rust
pub fn execute(store: &OrderStore, id: &OrderId, cmd: OrderCommand, actor: Actor) -> Result<EventEnvelope, ExecuteError> {
    let _lock = store.lock(id)?;                     // I/O
    let events = store.load_events(id)?;             // I/O
    let ctx = Context { actor, now: Utc::now() };    // Effect (time)

    let proj = fold(id.clone(), &events);            // Pure
    let event = decide(&proj, cmd, &ctx)?;           // Pure

    store.append(id, ctx, event)                     // I/O
}
```

## 3. Function, Module, and Comment Discipline

- Do not take `&mut` parameters in public functions (local `mut` confined inside a function is fine).
- Use `let ... else` for early returns and avoid deep `if let` nesting.
- Do not use `Service`, `Manager`, `Helper`, `Util`, `Processor`, `Data`, or `Info` in type or module names.
- Do not write tautological restatement comments (`/// Order ID.`, etc.); put only invariants, contracts, and design rationale in `///`.
- When multiple concepts mix in one function or one file, consider splitting responsibilities by concept (judge by whether they change for the same reason and whether unrelated concepts coexist; do not mechanically split trivial few-line `match` arms into separate functions, inflating thin relay dispatches).
