---
name: fddd-type-model
license: MIT
description: glossary.md・events.md・claims.yml をもとに、実装ロジックを書く前に代数的データ型（ADT）、newtype、状態遷移の型シグネチャ、Result 型エラー、外部境界スキーマを型先行で設計する際に使用。「型モデリング」「ADT設計」「状態遷移を型で表す」「型シグネチャを先に固める」等で発火。ビジネスロジック本体の実装、DB/インフラ実装、形式検証モデル実行、PRレビューには使わない。
---

# 関数型 ADT・状態機械・境界スキーマの型先行設計

実装本体を書く前に、コンパイラで防げる不正状態をすべて型定義と遷移シグネチャで封じる。自由度は「中」。型チェックを通すまでロジック本体は書かない。

スクリプトのパスは、`scripts/…` がこのスキルのディレクトリ、`<スキル名>/scripts/…`（例: `<fddd-discover>/scripts/check_claims.sh`）がそのスキルのディレクトリを基準とする。どちらもリポジトリのルートを作業ディレクトリにして実行する。

## 条件付き参照ファイル（必要時のみ読む）

- ADT・状態 enum・2 層コマンド・外部表現の規則を確認するとき → `references/adt-and-state.md`
- 外部境界の Parse-don't-validate・エラー型・制約回避禁止を確認するとき → `references/boundary-defense.md`
- 対象言語が Rust で具体パターンを参照するとき → `references/rust-patterns.md`
- プロジェクト固有のライブラリ選定・規約（`AGENTS.md` / `.claude/rules/*.md` 等）がある場合はそちらを優先する。

## 手順

1. **前提確認と一次成果物の読込**:
   - `docs/domain/<ctx>/glossary.md`, `events.md`, `claims.yml` を読み、`<fddd-discover>/scripts/check_claims.sh` の `gate` が `PASS`（構造が有効で、`blocking: true` の `undecided` が 0 件、`verified` の `formal-check` に coverage の合格結果がある）であることを確認する。既存コードの局所型変更（シーン C）以外でこれらが未作成またはブロッカーが残っているなら、先に `fddd` ルーターまたは `fddd-discover` へ戻る。
   - `type-enforced` に分類された全 Claim を抜き出す。
   - 状態の持ち主や公開境界に複数の妥当な案があるときは、利用箇所を読み、候補を 2 案以上、型と呼び出し例で描く。各案に外部契約の同じ操作を当て、次の表を全欄埋めて最終報告に載せ、選んだ案と理由を書く。既存の契約で形が決まる局所変更は、その契約を示して進む。

     | 案 | 状態の持ち主 | 各操作の呼び出し例 | 守れる Claim（型／実行時） | 呼び出し側が知る必要のあること |
     |---|---|---|---|---|
2. **概念単位のモジュール配置**:
   - `types.*` / `models.*` のように型の種類で 1 ファイルに詰め込まず、ドメイン概念（関心事）ごとにファイルを切る。判断基準は「同じ理由で変わる型が同じファイルにあるか」「無関係な概念が 1 ファイルに混ざっていないか」とする。
3. **値オブジェクトと境界パースの設計**:
   - ID・キー・名前・金額などのプリミティブはすべて newtype + 検査付きスマートコンストラクタ（`parse` / `new`）にする。
   - シリアライズ境界でも必ずスマートコンストラクタを通す（素のデシリアライズで検査を素通りさせない）。
4. **状態機械・コマンド・イベントの型定義**:
   - `bool` + `Option` や複数 `Option` のフラット構造を禁止し、直和型（ADT / enum）で状態と有効なデータの組を表現する。
   - 作成と更新など前提状態が異なるコマンドは 2 層（例: `Create` / `Update(OpenOrderCommand)`）に分け、複数フィールドが一致する操作はコマンドとイベントでペイロード構造体を共有する。
5. **純粋遷移シグネチャの確定（スタブのみ）**:
   - `decide(state, cmd, ctx) -> Result<Event | Vec<Event>, DomainError>`、`evolve(state, event) -> State`、導出ビューの関数シグネチャを確定する。
   - **スタブの例外規定**: この型先行工程に限り、未実装の関数本体に `todo!("CLM-xxx")`（TS なら `throw new Error("TODO: CLM-xxx")`）のスタブを許可する。これらのスタブは次工程 `fddd-implement-verify` の通過条件で 0 件にする。
   - スタブは警告を抑制せずにプロジェクトの lint を通す。Rust では公開境界の関数を `pub` のままスタブにし、未使用の private ヘルパーを作らない（`pub` の到達可能な関数は `dead_code` の対象にならない）。テストから呼ぶ前提の関数も `pub` にする。`#[allow(dead_code)]` や `#[allow(unused)]` は付けない。
6. **制約回避の禁止**:
   - `references/boundary-defense.md` §3 の制約回避行動をすべて禁止する。
   - 自明な言い換えコメント（`/// Order ID.` 等）は書かず、不変条件・契約・設計理由だけを書く。
7. **型チェックと対応表の確定**:
   - プロジェクトの lint と型チェッカを通す（Rust: `cargo fmt --all -- --check`・`cargo clippy --workspace --all-targets -- -D warnings`、TS: `tsc --noEmit` と linter、Go: `gofmt -l .`・`go vet ./...`、Python: `mypy --strict` / `pyright` と linter 等）。型工程の直後にコミットしてもプロジェクトの CI が通る状態にする。
   - 警告は抑制しない。スタブに由来する `dead_code` 警告が出るときは、公開境界・テストからの参照・未使用ヘルパーの削除で解消する。
   - `claims.yml` の全 `type-enforced` の Claim に具体的な型・シグネチャを紐付ける。

## 通過ゲート・差し戻し

- **通過条件**: プロジェクトの lint と型チェッカが警告抑制なしで通過し、`claims.yml` の全 `type-enforced` の Claim に型・シグネチャが紐付いていること。通し実行（`fddd`）ではそのまま `fddd-formal-verify`（`formal-check` がある場合）または `fddd-implement-verify` へ進む。
- **区分調整と差し戻し**:
  - `type-enforced` にした Claim が実行時検証向きと判明し、Claim の `statement` を緩めずに `test-enforced` や `formal-check` へ移す場合は、`claims.yml` の `category` を更新して続行する。
  - 緊急ブレーキ条件（大手戻りする仕様矛盾・外部契約破壊・Claim の削除や緩和）に当たった場合のみ `fddd-discover` へ差し戻して人間へ確認する。
