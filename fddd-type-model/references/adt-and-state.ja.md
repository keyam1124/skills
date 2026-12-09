エージェント向けの正本は [adt-and-state.md](adt-and-state.md) です。

# ADT・状態機械・コマンド設計規則

## 目次
1. 直積と直和の組み合わせ
2. 状態と「ない」の表現
3. 2 層コマンドとペイロード共有
4. 網羅的 match と外部表現（serde）

---

## 1. 直積と直和の組み合わせ

- **AND は直積（struct）**: 同時にすべて必須な値の組。
- **OR は直和（enum）**: 同時には成り立たない場合分け。各バリアントにはその場合だけ意味のあるデータを持たせる。
- **共通部分は外、違う部分は内**: 全バリアントに共通するフィールド（`event_id`, `occurred_at`, `actor` 等）は外側 struct（エンベロープ）に出し、バリアントごとに重複させない。
- 仕様が許す値の数より多い状態を作れる型は、不正状態の温床になる。

## 2. 状態と「ない」の表現

- `is_cancelled: bool` + `cancelled_at: Option<Timestamp>` のようなフラグ＋Option を禁止し、`Active | Cancelled { at: Timestamp }` の状態 enum にする。
- 「どれか 1 つ以上」を複数の `Option` で表さない（全部 `None` が作れる）。直和型にする。
- 業務上の意味を持つ「ない」（未発送・対象外・保留等）は `Option` ではなく名前付きバリアントにする。
- 種別・状態を文字列（`kind: String`, `status == "paid"`）で持たない。境界で enum にパースする。

## 3. 2 層コマンドとペイロード共有

- 前提状態が異なるコマンド（作成と更新など）は 2 層に分ける（例: `OrderCommand::Create(PlaceOrder) | OrderCommand::Update(OpenOrderCommand)`）。
- 判断時の状態は既存投影からの借用ビュー（例: `CommandState<'a> { Uncreated, Open(&'a OrderProjection), Closed }`）で導出すると、過去ログの再生互換を壊さずデッド腕を型で消せる。
- 集約の操作が多いときは `OpenOrderCommand` を概念ごとのサブコマンド（`payment::Command`, `shipping::Command` 等）へ入れ子にし、各概念モジュールに `decide` と複雑な再生処理を置く。
- コマンドとイベントで複数フィールドが一致する操作は名前付きペイロード構造体を共有する。

## 4. 網羅的 match と外部表現（serde）

- ドメイン enum への `match` に `_ =>` を書かない。バリアント追加時に漏れをコンパイルエラーで検知する。
- ドメイン enum に `#[non_exhaustive]` を付けない（公開クレート互換上やむを得ない場合のみ理由を `///` に記載）。
- 振る舞いはバリアントごとのトレイト実装（`dyn` 分散）ではなく、enum への 1 つの `match` 関数にまとめる。
- 外部に出る enum の serde 表現は内部タグ `#[serde(tag = "<識別フィールド名>", rename_all = "snake_case")]`（例: `"type"`）（中身が struct の newtype バリアントは `flatten` なしで平坦展開される）か隣接タグ（`tag` + `content`）を明示する。`#[serde(untagged)]` は禁止。
- 外部契約（永続化フォーマット・API）を壊さないため、型を再編しても serde 外形を保ち、golden ラウンドトリップテストで確認する。
