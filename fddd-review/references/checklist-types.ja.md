エージェント向けの正本は [checklist-types.md](checklist-types.md) です。

# 型・制約回避・状態遷移 監査チェックリスト

## 制約回避行動（最優先で検出）

制約回避行動の定義と全項目は [boundary-defense.md §3](../../fddd-type-model/references/boundary-defense.ja.md#3-制約回避行動constraint-evading-behaviorの禁止) を正とする。`audit.sh` の CE / CE-PROOF は行単位で検出できる項目だけを拾うので、残りは実コードで確認する。

- [ ] §3 の各項目（Validate への退行・型の格下げ・String Stuffing・ダミー分岐・警告抑制・証明回避）に該当しないか
- [ ] 新機能追加時に本来更新されるべき型定義ファイルが未変更のまま放置されていないか

## 型・不変条件・エラー

- [ ] ID・キー・名前などが newtype + 検査付き `parse` / `new` のみで構築され、serde 経由も検査を通るか
- [ ] 状態を `bool` + `Option` や複数 `Option` で表していないか
- [ ] ドメイン enum への `match` に `_ =>` がなく全バリアント列挙されているか
- [ ] ドメイン enum に `#[non_exhaustive]` や `#[serde(untagged)]` がないか
- [ ] コアの非テストコードに `unwrap` / `expect` / `panic!` / `unreachable!` / `todo!` / `unimplemented!`（型先行工程のスタブを含む）がないか
- [ ] コアのエラー enum のフィールドがドメイン型であり、`anyhow` / `String` エラーがコアに漏れていないか

## 状態遷移・可読性

- [ ] 検証ルールが `decide` と `evolve` で二重管理されていないか（前提条件の定義は 1 か所に集約し、`decide` は違反の拒否に使い、`evolve` は記録済みのイベントを拒否しない全域関数にする）
- [ ] 前提状態の異なるコマンド（作成と更新）が 2 層に分かれ、デッド腕やフィールド詰め直しがないか
- [ ] 型・関数・ファイルがドメイン概念ごとに分かれているか（概念の混在と中継ディスパッチの増加で判断する）
- [ ] 公開 `&mut` 引数・自明な言い換えコメントの量産がないか
