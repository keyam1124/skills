---
name: fddd-formal-verify
license: MIT
description: 「形式検証が完了しているか確認して」など、既存の検証証拠から完了状況を判定するときに使用。複数ステップ遷移、並行操作、権限、到達性などの formal-check Claim を Quint / Alloy 6 / TLA+ / Z3 / Lean 4 等でモデル化し、モデル検査・ミューテーション検証（反空虚検証）・反例分析を行うときにも使う。
---

# 形式仕様記述・モデル検査・反空虚検証

検証器の実行結果と、変異モデルで見つかった反例を一次証拠とする。完了状況の確認は既存証拠の照合で完結する。モデルの作成・変更や検証の実行を依頼されたときは、下記の推奨 6 ステップに進む。手順は推奨順であり、既存モデルが十分な証拠を持つ場合は段階の一部を統合してよい。省略できないのは通過ゲートの証拠（モデル・探索範囲・合格結果・ミュータント殺害証拠・`coverage.yml` の記録）である。

スクリプトのパスは、`scripts/…` がこのスキルのディレクトリ、`<スキル名>/scripts/…`（例: `<fddd-discover>/scripts/check_claims.sh`）がそのスキルのディレクトリを基準とする。どちらもリポジトリのルートを作業ディレクトリにして実行する。

## 完了状況の確認

1. `<fddd-review>/scripts/check_drift.sh specs/<ctx>/coverage.yml` を実行する。カバレッジの欠落・`INCOMPLETE`・内容のずれを検出したら、対象の Claim ID またはパスとともに未完了と報告する。検査自体を実行できない場合は理由と確認できた範囲を報告する。
2. `CLEAN` なら、カバレッジと `specs/<ctx>/evidence/` の検査結果・探索範囲・反空虚検証の証拠を、全対象 Claim の現在の文面と照合する。「通過ゲート」の条件を満たす場合は記録上の完了と検証範囲を、満たさない場合は不足する証拠と対象の Claim ID を報告する。
3. 作業ツリーを保持したまま、既存の記録に基づく判定を返して終了する。モデル検査や証拠の再生成は実行依頼の範囲で行う。

## 条件付き参照ファイル・スクリプト

- どの形式検証ツールを使うか判断するとき → `references/tool-selection.md`（既定は **Quint**）
- Quint 段階的モデリング・`coverage.yml` 形式・証拠ログ配置 → `references/quint-patterns.md`
- Quint 実行（型検査と探索で共有する期限・`verify`/`run` 分離・`ERROR`/`FAIL`/`INDETERMINATE` 厳密分離・安全 JSON 出力） → `scripts/run_quint.sh`
- ミューテーション殺害確認と JSON 出力の使用法 → `scripts/check_mutant.py --help`（`--file` と `--old` / `--new` で変異の作成・元モデルの成功確認・後片付けまで行う）

## 推奨 6 ステップ（通過ゲートの証拠は省略不可）

1. **前提確認と対象 Claim 抽出**:
   - `docs/domain/<ctx>/claims.yml` から `formal-check` 対象の Claim を抽出する。未作成またはブロッカーが残っているなら `fddd` ルーターへ戻る。
   - `references/tool-selection.md` に従いツールを選ぶ。独自 DSL ラッパーは被せずネイティブ記法で書く。
2. **段階的モデル構築（Progressive Modeling）**:
   - 型、初期状態、原子的な操作、不変条件を順に定義し、各段階を検査する。Quint の構成は [段階的モデリング](references/quint-patterns.md) を参照する。
   - 既存実装がある場合は教科書モデルを書かず、実コードのシンボルと 1 対 1 に対応する操作をモデル化する。
3. **探索範囲と時間予算を指定したモデル検査**:
   - プロジェクトの実行コマンドに従い、探索範囲と実行期限を記録する。Quint の `run_quint.sh --timeout` は、ランナー 1 回の型検査と探索の合計時間を指定する。
   - **判定の定義をそろえる**:
     - `PASS`: 記録した上限（`max_steps` 等）の範囲内で違反が見つからない。有界探索の完了であり、上限を超えた範囲の安全性は主張しない。
     - `PASS_SIMULATION`: `run`（シミュレーション）が seed・深さ・サンプル数の範囲で反例を出さずに正常終了した。人間の了承（`coverage.yml` の `decision_ref`）を必要とする。
     - `FAIL`: 反例が出た（不変条件の違反）。
     - `INDETERMINATE`: 記録した上限に届く前に打ち切られた、タイムアウトした、またはツールが未導入で検査を完了できない。
     - `ERROR`: 型検査・構文・import・実行のエラーで、違反の有無を判定できない。
   - 合格（`PASS`）の根拠として、選定した検証器の結果を探索範囲とともに保存する。Quint では `scripts/run_quint.sh --mode verify <spec.qnt> <invariant>` を使う。`--mode run` が反例を検出せず正常終了した場合は `PASS_SIMULATION` とし、seed・深さ・サンプル数を記録する。
   - **`INDETERMINATE` は絶対に合格扱いしない。**
   - `INDETERMINATE` の出口: まず探索境界の調整やモデル簡約で `PASS` にできるか試みる。解決できずツール未導入の案内・検証範囲の妥協（`PASS_SIMULATION` への変更）・`formal-check` の取り下げが必要になった場合は、緊急ブレーキとして人間へ判断を仰ぐ。
4. **反空虚検証（ミューテーション殺害）**:
   - まず元モデルが対象不変条件で `PASS`（または合意済みの範囲で `PASS_SIMULATION`）することを確認する。
   - 対応するガード条件や前提を 1 つ外した変異モデルで、対象不変条件の反例を探す。Quint では `scripts/check_mutant.py --file <spec.qnt> --old <text> --new <text> -- <runner...> {spec}` を使う。スクリプトは元モデルの成功を確認し、同じディレクトリに一時変異ファイルを作り、変異で中身が変わったことと `FAIL` + `violation` を確認してから一時ファイルを消す。殺害判定の JSON を `specs/<ctx>/evidence/` に保存する。他の検証器では同じ不変条件の反例と実行結果を保存する。
   - ミュータントが生存した場合は即座に「空虚」と断定せず `INDETERMINATE` に戻し、① 同値変異・冗長ガード ② 探索範囲不足 ③ 不変条件の空虚・到達不能 のどれかを切り分けて修正する。
5. **業務語翻訳と成立前提の記録**:
   - **反例発見時**: トレースを `glossary.md` の業務語に翻訳し、「どの業務操作の並びでどの Claim が破れたか」を説明する。
   - **`PASS` 時**: 成立前提・探索境界・到達可能な業務シナリオを業務語で要約し、「意図した業務遷移を検査したこと」を説明可能にする。
6. **一次成果物の保存**:
   - モデル本体を `specs/<ctx>/*.qnt`（等）に保存し、実行ログ・ミュータント殺害証拠を `specs/<ctx>/evidence/` に残す。
   - `references/quint-patterns.md` §2 の形式に従って `specs/<ctx>/coverage.yml` を作成・更新し、全 `formal-check` の証拠を対応づける。各 Claim には `assumptions`（成立前提）・`scenarios`（到達可能な業務シナリオ）・`conformance_scope`（照合した振る舞いと範囲）・`max_steps`（記録した探索上限）を書く。保護対象に実装が含まれる場合は、`fddd-implement-verify` で実装との照合を終えてから同期する。モデルだけを保護する場合はモデル検査の通過後に同節のコマンドで同期する。
   - **到達性**は `witnesses[]` に記録する。witness は「そのシナリオに到達できる」ことを示す反例が出ることを合格とし、`status: FAIL` かつ `violation: true` の evidence を要求する。`PASS`（反例なし）は未到達として未完了に置く。

## 通過ゲート・差し戻し

- **通過条件**: 対象全 `formal-check` Claim について `PASS`（または人間が了承した範囲での `PASS_SIMULATION` と `decision_ref`）、全不変条件の反例付きミュータント殺害証拠、到達性を含む Claim の `witnesses[]` と `FAIL` + `violation` の evidence、各 Claim の `assumptions`・`scenarios`・`conformance_scope`・`max_steps`、および `specs/<ctx>/coverage.yml` の更新が完了していること。`<fddd-review>/scripts/check_drift.sh specs/<ctx>/coverage.yml` が `CLEAN` を返すことを確認する。通し実行（`fddd`）ではそのまま `fddd-implement-verify` へ進む。
- **差し戻し**:
  - 業務ルールの欠陥・未決定事項が見つかった場合、または解決不能な `INDETERMINATE` で妥協が必要な場合 → 緊急ブレーキとして `fddd-discover` へ差し戻し人間へ確認する（`FAIL` 結果も `coverage.yml` に記録）。
  - 型定義で静的に封じられる不備が見つかった場合（制約の強化） → `fddd-type-model` で型を改善して続行する。
