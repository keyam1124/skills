---
name: fddd-review
license: MIT
context: fork
argument-hint: "[<base-ref>] [<ctx>] [--core <dir>]..."
allowed-tools: Read, Grep, Glob, Bash(git diff *), Bash(git log *), Bash(git show *), Bash(git status *), Bash(git merge-base *), Bash(git rev-parse *), Bash(git rev-list *), Bash("${CLAUDE_SKILL_DIR}/scripts/audit.sh" *), Bash("${CLAUDE_SKILL_DIR}/scripts/check_drift.sh" *), Bash("${CLAUDE_SKILL_DIR}/../fddd-discover/scripts/check_claims.sh" *)
disallowed-tools: Edit, Write, NotebookEdit
description: fDDD 成果物（claims.yml・coverage.yml・ADT/decide/evolve）を対象に、制約回避行動（警告抑制・型の格下げ・String Stuffing）、未変更型ファイル放置、仕様ドリフトを独立コンテキスト（読み取り専用サブエージェント）で監査する際に使用。「fddd-review」「制約回避チェック」「仕様ドリフト確認」「fDDD 監査」等で発火。一般的なバグ探し・スタイルレビュー・新規実装・ファイル編集・要件の初期探索には使わない。
---

# 独立コンテキスト監査（制約回避・形式検証健全性・ドリフト・ゴールポストずらし点検）

実装セッションの思い込み（バイアス）を排除するため、**読み取り専用権限の独立コンテキスト（サブエージェント）** で実行する（Claude Code は `context: fork`、Codex 等は読み取り専用の独立タスクとして起動）。通し実行（`fddd`）では `fddd-implement-verify` 完了後に自動起動し、単独監査依頼（シーン D）でも同じ手順で実行する。ファイル編集は行わず、重要度（Critical / High / Medium / Low）付きの監査レポートを返す。

スクリプトのパスは、`scripts/…` がこのスキルのディレクトリ、`<スキル名>/scripts/…`（例: `<fddd-discover>/scripts/check_claims.sh`）がそのスキルのディレクトリを基準とする。どちらもリポジトリのルートを作業ディレクトリにして実行する。

## 呼び出し契約（引数と既定値）

呼び出し側は `<base-ref> <ctx> [--core <dir>]...` を渡す（各要素は省略できる）。位置引数が 1 つだけのときは `git rev-parse --verify <token>` が成功すれば base-ref、失敗すれば ctx として扱う。base-ref を省略して ctx だけを渡すときは `- <ctx>` と書く（`-` は既定の base-ref を表す）。Claude Code のスキルでは `$ARGUMENTS` がそのまま入る。

- **base-ref**: 比較の起点。`-` または省略時は `git merge-base HEAD origin/HEAD`、失敗時は `git merge-base HEAD main`、どちらも得られなければ `git rev-list --max-parents=0 HEAD`（最初のコミット）を使う。呼び出し側（`fddd` ルーターのシーン D、`fddd-implement-verify`）は、対象ブランチが分岐した mainline の commit を渡す。
- **ctx**: 対象コンテキスト名。省略時は `git diff --name-only <base-ref>...HEAD` と `git diff --name-only HEAD` の `docs/domain/<ctx>/`・`specs/<ctx>/` から決める。候補が 0 件または複数なら、見つかった ctx をすべて監査し、レポートに列挙する。
- **--core**: 純粋コアのディレクトリ（複数可）。省略時は `docs/domain/<ctx>/glossary.md` の Directory Layout、次にプロジェクトの作業ルール（`AGENTS.md` 等）の順で決める。決められないときは `--core` なしで実行し、レポートに「純粋性 A1/A2/A9/A10/A8 は未実行」と理由を書く。

引数が欠けたまま監査範囲を推測できないときは、推測した範囲と未実行のゲートをレポートの先頭に書く。編集や外部状態の変更で補わない。

## 重要度の判定基準

| 重要度 | 判定基準 | 対応 |
| --- | --- | --- |
| **Critical** | Claim・外部契約・不変条件に反する。データ損失や誤った完了（未検証の `verified`、証拠なしの `PASS`）を許す。ゲートや検証を無効化して通している。 | 納品不可。修正と再検証の後に再監査する。 |
| **High** | 不正な状態や遷移を作れる。Claim の削除・緩和や `formal-check` の格下げが差分にある。再現手順または契約を根拠に示せる。 | 納品前に修正する。同じ指摘で 2 回差し戻しても解消しなければ人へ返す。 |
| **Medium** | 現時点の振る舞いは正しいが、証拠の範囲が足りない、テストが変異を検出できない、境界や型の置き場所が将来の変更で壊れやすい。 | 同一 PR で直すか、追跡先（タスク・issue）をレポートに書いて合意する。 |
| **Low** | 命名・コメント・表現・重複など、振る舞いに影響しない。 | 任意。修正する場合は同じ PR に含める。 |

再現も静的な裏付けも得られない候補は重要度を付けず、未確認事項に置く。

## 参照チェックリストと機械監査スクリプト

1. まず `scripts/audit.sh --core <コアディレクトリ> --diff <base-ref> <対象パス>` を実行して機械的な候補を洗い出す。`--diff` は分岐後のコミットと作業ツリーの両方を見て、変更された検証用ファイル（`scripts/`・`evals/`・`coverage.yml`・`claims.yml`・`tests/test_*`・fixture・golden）を `VERIFY-FILES` に列挙する。
2. `specs/*/coverage.yml` がある場合は `scripts/check_drift.sh specs/<ctx>/coverage.yml`（`--sync` を付けない）で `protected_paths` の中身と `synced_digests` の差分（未コミット分含む）、各 Claim の結果・証拠・到達性 witness を機械検査する。`docs/domain/*/claims.yml` は `<fddd-discover>/scripts/check_claims.sh docs/domain/<ctx>/claims.yml` で構造、未解決ブロッカー（`blocking: true`）、`verified` の `formal-check` に対応する coverage の `PASS` / `PASS_SIMULATION` を検査する。
3. 監査観点に応じて以下のチェックリストを読み、該当箇所を実コードで確認する：
   - 型・制約回避・エラー・状態遷移の監査 → `references/checklist-types.md`（制約回避の一覧は [boundary-defense.md §3](../fddd-type-model/references/boundary-defense.md#3-制約回避行動constraint-evading-behaviorの禁止) を正とする）
   - 形式検証・ミューテーション・`INDETERMINATE`・`sorry` の監査 → `references/checklist-formal.md`
   - Bounded Context・物理ディレクトリ境界・仕様ドリフト・ゴールポストずらしの監査 → `references/checklist-architecture.md`

## 監査手順

1. **機械監査の実行**: `scripts/audit.sh`（`specs/` がある場合は `scripts/check_drift.sh`、`docs/domain/` がある場合は `<fddd-discover>/scripts/check_claims.sh`）を実行し、全検出候補を確認する。終了コードが非ゼロの場合はパス誤り等の監査不能状態または違反として報告する。`check_drift.sh` の `INCOMPLETE` は、未完了の Claim と不足する証拠を指す。
2. **「変更されるべきだったのに未変更のファイル」の点検**: 差分だけでなく、新機能や新エラー追加に対して本来更新されるべき型定義・エラー enum・イベント契約・`coverage.yml` が放置されていないかを確認する。
3. **制約回避・空虚検証・ゴールポストずらしの重点確認**:
   - 制約回避行動の全項目を [boundary-defense.md §3](../fddd-type-model/references/boundary-defense.md#3-制約回避行動constraint-evading-behaviorの禁止) に照らす。`audit.sh` の CE / CE-PROOF は行単位で検出できる項目だけを拾い、残りはチェックリストと実コードで確認する。
   - 仕様ドリフトは次の両方の差分で確認する（未ステージの変更だけを見ない）:
     - `git diff <base-ref>...HEAD -- docs/domain/`（分岐後にコミットされた変更）
     - `git diff HEAD -- docs/domain/`（作業ツリーの未コミット変更）
   - 既存の Claim が無断で削除・緩和されていないか、`formal-check` が無断で格下げされていないか、大手戻り論点が `assumption` として握りつぶされていないかを点検する。
   - `check_drift.sh` で `protected_paths` と `synced_digests` の一致を確認し、あわせて `coverage.yml` 上で反例付きミュータント殺害証拠が揃っているか・`PASS_SIMULATION` に人間の了承（`decision_ref`）があるか・到達性 witness が `FAIL` の反例を出しているか・`INDETERMINATE` を合格扱いしていないかを点検する。
   - `audit.sh --diff` の `VERIFY-FILES` に載った検証用ファイル（ゲートスクリプト・評価ハーネス・`coverage.yml`・`claims.yml`・golden fixture・テスト）の変更を列挙し、それぞれが今回の依頼に必要な変更かを確認する。依頼と無関係な緩和や削除は High 以上として報告する。
4. **レポート出力形式**:
   - 先頭に **ゲート結果一覧** を置く。機械監査はスクリプトごと、チェックリストは観点ごとに、`合格` / `不合格` / `未実行`（理由付き）を書く。候補が残っている場合はその件数と内訳も書く。
   - 各指摘に **重要度（Critical / High / Medium / Low）**、**ファイルパス・行番号**、**再現条件または破れる不変条件**、**具体的な修正案**、**差し戻し先スキル**（`fddd-discover` / `fddd-type-model` / `fddd-formal-verify` / `fddd-implement-verify`）を明記する。
   - 挙動に関する指摘は、作業ツリーを変えずに、許可された読み取り専用コマンドの範囲で元の入口から再現し、コマンド・期待値・観測値を添える。許可外の実行や書き込みが必要なときは実行せず、未確認（実行不可）として分けて報告する。型の格下げ・Claim の削除などの静的な違反は、該当する契約と差分を証拠とする。再現も静的な裏付けも得られない候補は、確認できた指摘と分けて未確認事項に置く。

### ゲート結果一覧の例

| ゲート | 対象 | 結果 |
| --- | --- | --- |
| `audit.sh --diff <base>` | `<対象パス>` | 合格（候補 12 件を確認、未解決 0） |
| `check_drift.sh` | `specs/<ctx>/coverage.yml` | 合格（CLEAN） |
| `check_claims.sh` | `docs/domain/<ctx>/claims.yml` | 合格（gate PASS） |
| チェックリスト types | 型・制約回避 | 不合格（High 1 件） |
| チェックリスト architecture | 境界・ドリフト | 未実行（`docs/domain/` がない） |
