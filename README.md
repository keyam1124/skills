# skills

複数のリポジトリで使うエージェント用スキルを置く。各スキルは最上位のディレクトリ（`<name>/SKILL.md`）で、補助ファイルを `references/`・`assets/`・`scripts/` に持つ。

## スキル

| スキル | 役割 |
| --- | --- |
| `fddd` | 関数型 DDD × 形式検証ワークフローの入口。どの工程から始めるかを決める |
| `fddd-discover` | イベントストーミング・Bounded Context・ユビキタス言語・Claim を整理し、`docs/domain/<ctx>/` を作る |
| `fddd-type-model` | 実装前に ADT・newtype・状態遷移の型シグネチャ・境界スキーマを設計する |
| `fddd-formal-verify` | formal-check の Claim を Quint などでモデル化し、モデル検査・ミューテーション検証・反例分析を行う |
| `fddd-implement-verify` | 純粋コアと薄い I/O シェルを実装し、PBT・EBT・適合性テストで実証する |
| `fddd-review` | fDDD 成果物を読み取り専用の独立コンテキストで監査する |

fDDD のスキル同士は、兄弟ディレクトリの相対パス（例: `../fddd-type-model/references/…`）で互いの文書とスクリプトを参照する。スキルを別の場所へ置くときは、全スキルを同じディレクトリに並べる。

## インストール

```bash
./install.sh
```

最上位の各スキルを、次のリンクとしてユーザー単位のスキル置き場に張る。

- `~/.agents/skills/<name>` → このリポジトリの `<name>`（Codex・Pi などが読む）
- `~/.claude/skills/<name>` → `../../.agents/skills/<name>`（Claude Code が読む）

同じ名前の別のファイルやディレクトリがあるときはそのまま残して報告し、終了コード 1 を返す。`./install.sh --uninstall` は、このリポジトリを指すリンクだけを外す。

## プロジェクトの CI から検査スクリプトを使う

`fddd-discover/scripts/check_claims.sh` や `fddd-review/scripts/check_drift.sh` などは、プロジェクトのリポジトリのルートを作業ディレクトリにして実行する。プロジェクト側はスキルの置き場所を環境変数 `FDDD_SKILLS_DIR` で受け取り（未設定時の探し方はプロジェクトの作業ルールで決める）、`"$FDDD_SKILLS_DIR/fddd-review/scripts/check_drift.sh" specs/<ctx>/coverage.yml` のように呼ぶ。CI では、このリポジトリを checkout したディレクトリを `FDDD_SKILLS_DIR` に渡す。

## テスト

```bash
python3 tests/test_scripts.py
```

各スキルの `scripts/` を一時ディレクトリの固定データで検査する。スクリプトを変えたら通す。
