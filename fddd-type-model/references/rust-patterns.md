# Concrete Rust Type Modeling Patterns

## Contents
1. Newtypes and Smart Constructors (with serde Boundary)
2. State Enums and Sum Types
3. Two-Layer Commands, CommandState, and Payload Sharing
4. Result Composition (ROP) and Error Types
5. Examples of Over-Engineering
6. Stubs in the Type-First Phase

---

## 1. Newtypes and Smart Constructors

```rust
#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(try_from = "String", into = "String")]
pub struct Sku(String);

impl Sku {
    pub fn parse(raw: &str) -> Result<Self, SkuError> {
        let s = raw.trim();
        if s.is_empty() { return Err(SkuError::Empty); }
        Ok(Self(s.to_owned()))
    }
    pub fn as_str(&self) -> &str { &self.0 }
}
```

- Using `try_from` / `into` preserves plain-string compatibility in JSON representations.
- Do not implement `Deref<Target = str>` (prevents accidental confusion with `String`).

## 2. State Enums and Sum Types

```rust
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "state", rename_all = "snake_case")]
pub enum Payment {
    Unpaid,
    Paid { at: Timestamp, transaction: TransactionId },
}
```

## 3. Two-Layer Commands, CommandState, and Payload Sharing

```rust
enum CommandState<'a> { Uncreated, Open(&'a OrderProjection), Closed }

pub enum OrderCommand {
    Create(PlaceOrder),
    Update(OpenOrderCommand),
}

pub enum OpenOrderCommand {
    Payment(payment::Command),
    Shipping(shipping::Command),
    Cancel(CancelReason),
}

#[derive(Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum OrderEvent {
    Placed(PlaceOrder), // internal tag + struct produces flat JSON without flatten
    Cancelled { reason: CancelReason },
}

pub fn decide(proj: &OrderProjection, cmd: OrderCommand, ctx: &Context) -> Result<OrderEvent, OrderError> {
    match (command_state(proj), cmd) {
        (CommandState::Uncreated, OrderCommand::Create(p)) => Ok(OrderEvent::Placed(p)),
        (CommandState::Open(_) | CommandState::Closed, OrderCommand::Create(_)) => Err(OrderError::AlreadyPlaced),
        (CommandState::Uncreated, OrderCommand::Update(_)) => Err(OrderError::NotPlaced),
        (CommandState::Closed, OrderCommand::Update(_)) => Err(OrderError::Cancelled),
        (CommandState::Open(open), OrderCommand::Update(op)) => decide_open(open, op, ctx),
    }
}
```

## 4. Result Composition (ROP)

- Sequence checks vertically with `?` and `let ... else`; do not cram them into a single expression with combinators.
- Put domain types (`OrderId`, `Sku`, etc.) in error fields rather than `String`.

## 5. Examples of Over-Engineering

- Single-implementation traits, unused type parameters, or custom `Monad` / `Functor`-style wrappers.
- Mechanically extracting even trivial few-line `match` arms into separate functions, inflating thin relay dispatches.
- Introduce abstraction only when it reduces "invalid values that can be constructed" or "caller-side branching and duplication."

## 6. Stubs in the Type-First Phase

Stubs in the type-first phase must pass the project's linter (`cargo clippy --workspace --all-targets -- -D warnings`) without suppressing warnings.

```rust
pub fn decide(
    projection: &OrderProjection,
    command: OrderCommand,
    context: &Context,
) -> Result<Vec<OrderEvent>, OrderError> {
    let _ = (projection, command, context);
    todo!("CLM-002")
}
```

- For unimplemented stubs, consume parameters with `let _ = (arg, ...);` so `unused_variables` is not triggered (keep the same parameter names as the real implementation).
- Keep public boundary functions as `pub` stubs (being reachable exempts them from `dead_code`).
- Also mark functions called from tests as `pub`. Do not create unused private helpers.
- Do not add `#[allow(dead_code)]` or `#[allow(unused)]`. When warnings appear, resolve them via visibility scope, test references, or removing unnecessary helpers.
