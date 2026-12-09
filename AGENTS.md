# 開発ルール

1. **スクリプトの変更:** 不具合を直すときは、先に `tests/test_scripts.py` へ失敗するテストを足してから直す。変更後は `python3 tests/test_scripts.py` を通す。
2. **書き方:** `SKILL.md`・`references/`・`README.md`・コメントは、過去の版を知らない初見の読者向けに現在の振る舞いだけを肯定形で書く。特定のプロジェクトの名前・パス・コマンドはスキルに書かず、「プロジェクトの作業ルール（`AGENTS.md` 等）」として参照する。
3. **行動評価:** fDDD のスキルの手順を変えたときは、変更前後のエージェントの行動を評価ケースで比べる。評価ケースは利用側のリポジトリ `keyam1124/tasky` の `evals/fddd/cases.md` にある。その `evals/fddd/setup.py` に、このリポジトリのパスを `--skills`、比較元のコミットを `--old-skills-ref` として渡す。
