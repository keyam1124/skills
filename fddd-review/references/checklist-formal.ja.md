エージェント向けの正本は [checklist-formal.md](checklist-formal.md) です。

# 形式検証健全性・反空虚 監査チェックリスト

`specs/` が存在するプロジェクト、または `claims.yml` に `formal-check` がある変更で点検する。

- [ ] `specs/<ctx>/coverage.yml` に `synced_digests`・`protected_paths`・各 Claim ID との対応表が記録されているか
- [ ] 各 `claims[]` エントリに `assumptions`（成立前提）・`scenarios`（業務シナリオ）・`conformance_scope`（照合した振る舞いと範囲）・`max_steps`（記録した探索上限）があるか
- [ ] すべての検証済み不変条件について、ガードを外したミュータントの反例付き殺害証拠があるか（Quint では `<fddd-formal-verify>/scripts/check_mutant.py` の出力が `mutant_killed: true`）
- [ ] `PASS_SIMULATION` に人間の了承の参照（`decision_ref`）があるか
- [ ] 到達性の主張に `witnesses[]` があり、各 evidence の `status` が `FAIL`・`violation` が `true`（反例が出る＝到達できる）か
- [ ] `PASS` を「記録した上限の範囲内で違反なし」、`INDETERMINATE` を「上限に届く前の打ち切り・タイムアウト・ツール未導入」として区別しているか。`INDETERMINATE` を黙って合格扱いしていないか
- [ ] Lean / Dafny 等のモデルに `sorry`、`axiom` の無断追加、`{:verify false}` 等の証明回避が混入していないか
- [ ] 反例や検証結果が `glossary.md` の業務語で説明され、`undecided` な業務判断を AI が独断で前提化していないか
- [ ] リポジトリに `_apalache-out` 等の検証時一時生成物がコミットされていないか
