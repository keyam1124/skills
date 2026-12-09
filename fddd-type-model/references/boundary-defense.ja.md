エージェント向けの正本は [boundary-defense.md](boundary-defense.md) です。

# 境界防御（Parse, don't validate）・エラー設計・制約回避の禁止

## 1. Parse, don't validate

- 外部入力（CLI 引数・HTTP リクエスト・環境変数・ファイル）は**境界で一度だけ**ドメイン型へパースし、コア内部では型を信頼して再検査しない。
- プリミティブ（`String` / `u64` 等）のまま ID・キー・名前・金額を受け渡さない。
- シリアライズ境界（serde）では `#[serde(try_from = "String", into = "String")]` を使い、JSON 上は素の文字列を保ったままデシリアライズ時に必ずスマートコンストラクタを通す。
- CLI パーサや Web フレームワークの都合（`clap::ValueEnum` 等）をドメイン型に持ち込まず、シェル側で `From` / `TryFrom` 変換する。

## 2. エラー型と Railway-Oriented Programming

- コアの失敗は構造化エラー enum（Rust なら `thiserror`）で定義し、呼び出し側が `match` で分岐できるようにする。
- エラーのフィールドも `String` ではなくドメイン型（`OrderId`, `Sku` 等）を持たせる。
- 型消去エラー（`anyhow::Error` / `Box<dyn Error>`）はアプリケーション最外殻（`main` 周辺）のみに限定する。
- コアの非テストコードで `unwrap()` / `expect()` / `panic!` / `unreachable!` / `todo!` を使わない（型先行工程のスタブは `fddd-type-model` の手順 5 の例外規定に従う）。

## 3. 制約回避行動（Constraint-Evading Behavior）の禁止

この一覧を制約回避行動の唯一の定義とする。`fddd-review` のチェックリストと `audit.sh` はこの定義を参照し、`audit.sh` は行単位で検出できる項目だけを候補として出す。型エラーに直面した際、以下の逃避は禁止する：
1. **Validate, Don't Parse への退行**: 型でパースせず `if s.is_empty()` 等の防御的分岐を内部に並べる。
2. **型の格下げ**: 設計・Claim で定めた `NonEmpty`・newtype・ADT を普通の配列・`Int`・`String` へ緩める。
3. **String Stuffing**: 既存エラー enum を拡張せず、無関係なエラーバリアントへ文字列を詰め込む。
4. **ダミー分岐・握りつぶし**: バリアント追加時に `_ => Ok(())` や空分岐で誤魔化す。
5. **警告抑制**: `#[allow(clippy::...)]`, `@ts-ignore`, `eslint-disable`, `-Wno-incomplete-patterns` 等で検査を黙らせる。
6. **証明回避**: Lean / Coq / Dafny の `sorry`・`admit`・`axiom` の無断追加・`{:verify false}` 等で証明を省く。
