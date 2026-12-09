エージェント向けの正本は [rust-patterns.md](rust-patterns.md) です。

# Rust 型モデリング具体パターン

## 目次
1. newtype とスマートコンストラクタ（serde 境界込み）
2. 状態 enum と直和型
3. 2 層コマンド・CommandState・ペイロード共有
4. Result 合成（ROP）とエラー型
5. やりすぎの例
6. 型工程のスタブ

---

## 1. newtype とスマートコンストラクタ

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

- `try_from` / `into` により JSON 表現は素の文字列のまま互換を維持できる。
- `Deref<Target = str>` は付けない（`String` との取り違え防止）。

## 2. 状態 enum と直和型

```rust
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "state", rename_all = "snake_case")]
pub enum Payment {
    Unpaid,
    Paid { at: Timestamp, transaction: TransactionId },
}
```

## 3. 2 層コマンド・CommandState・ペイロード共有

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
    Placed(PlaceOrder), // 内部タグ + struct で flatten なしに平坦 JSON 化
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

## 4. Result 合成（ROP）

- 一連の検査は `?` と `let ... else` で縦に並べる。コンビネータで 1 式に押し込まない。
- エラーのフィールドには `String` ではなくドメイン型（`OrderId`, `Sku` 等）を持たせる。

## 5. やりすぎの例

- 1 実装のトレイト、使われない型パラメータ、`Monad` / `Functor` 風の自作ラッパー。
- 数行の単純な `match` 腕まで機械的に別関数へ切り出して薄い中継ディスパッチを増やすこと。
- 抽象化は「作れてしまう不正な値」か「呼び出し側の分岐・重複」が減るときだけ採る。

## 6. 型工程のスタブ

型先行工程のスタブは、警告を抑制せずにプロジェクトの lint（`cargo clippy --workspace --all-targets -- -D warnings`）を通す。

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

- 本体のないスタブは `let _ = (引数, ...);` で引数を使い、`unused_variables` を出さない（引数名は本実装と同じ名前のまま保つ）。

- 公開境界の関数は `pub` のままスタブにする（到達可能なので `dead_code` の対象にならない）。
- テストから呼ぶ関数も `pub` にする。未使用の private ヘルパーは作らない。
- `#[allow(dead_code)]` / `#[allow(unused)]` は付けない。警告が出る場合は、公開範囲・テストからの参照・不要なヘルパーの削除で解消する。
