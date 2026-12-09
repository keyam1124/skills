[English](AGENTS.md)（エージェントが読む正本）

# 開発ルール

1. **スクリプトの変更:** 不具合を直すときは、先に `tests/test_scripts.py` へ失敗するテストを足してから直す。変更後は `python3 -m unittest discover -s tests` を通す。
2. **書き方:** `SKILL.md`・`references/`・`assets/`・`README.md`・`AGENTS.md`・コメントは、過去の版を知らない初見の読者向けに現在の振る舞いだけを肯定形で書く。特定のプロジェクトの名前・パス・コマンドはスキルに書かず、「プロジェクトの作業ルール（`AGENTS.md` 等）」として参照する。
3. **行動評価:** fDDD のスキルの手順を変えたときは、変更前後のエージェントの行動を評価ケースで比べる。評価ケースは利用側のリポジトリ `keyam1124/tasky` の `evals/fddd/cases.md` にある。その `evals/fddd/setup.py` に、このリポジトリのパスを `--skills`、比較元のコミットを `--old-skills-ref` として渡す。
4. **スキルの追加:** 最上位に `<name>/SKILL.md` を置き、frontmatter の `name` をディレクトリ名と同じにして `license: MIT` を書き、ルートの `LICENSE` を `<name>/LICENSE.txt` に写す。
5. **言語規約（英語ベース + `.ja` 兄弟ファイル）:** すべての文書とテンプレート（`README.md`・`AGENTS.md`・`*/SKILL.md`・`*/references/*.md`・`*/assets/*`）は英語を正本とし、エージェントは英語版のみを読む。各ファイルには日本語の `.ja` 兄弟ファイル（`.ja.md` または `.ja.yml`）を並べて置き、同じコミットで両方を更新する。`SKILL.ja.md` はハーネスがスキルとして扱わないよう YAML frontmatter を置かない。
