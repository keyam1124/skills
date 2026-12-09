エージェント向けの正本は [checklist-architecture.md](checklist-architecture.md) です。

# Bounded Context・物理境界・仕様ドリフト 監査チェックリスト

## Functional Core / Imperative Shell と Bounded Context

- [ ] コアディレクトリに時刻・乱数・ID 生成・ファイル・ネットワーク・環境変数・プロセス・標準出力が混入していないか
- [ ] 時刻・ID・読込結果がトレイト注入（1 実装の `trait Repository` / `Clock` 等）でなく引数で渡されているか
- [ ] Bounded Context の単位で純粋コアのディレクトリが切られ、純粋な導出モデル（読み取り用のビュー等）がコア外に浮いていないか
- [ ] I/O シェル操作がシェル用ディレクトリ（`adapters/` 等）に集約され、トップレベルに宙ぶらりんなファイルや `*Service` / `*Manager` が置かれていないか
- [ ] 依存の向きが「シェル → 純粋コア」の一方向であり、依存の向きを機械検査するテスト（Rust なら `cargo metadata` で crate 依存を見るもの等）があれば通過し、なければ import を確認したか

## 仕様ドリフト・ゴールポストずらし・外部契約

- [ ] 仕様ドリフトを次の両方の差分で確認したか（未ステージの変更だけを見ない）
  - `git diff <base-ref>...HEAD -- docs/domain/`（分岐後にコミットされた変更）
  - `git diff HEAD -- docs/domain/`（作業ツリーの未コミット変更）
- [ ] 上の差分で、既存の Claim が無断で削除・緩和されていないか、`formal-check` が無断で格下げされていないか
- [ ] `events.md` の `assumption`（仮採用）に、本来 `blocking` とすべき大手戻り論点や外部契約変更が紛れ込んでいないか
- [ ] `check_drift.sh` が `protected_paths` の中身の変化（`synced_digests` との不一致）を報告する場合、再検証と `check_drift.sh --sync` による `synced_digests` の更新が行われているか
- [ ] 永続化・API・CLI の外部契約が壊れておらず、golden ラウンドトリップテストが通過しているか
- [ ] 利用者向け操作が変わった場合、README やドキュメントのコマンド例が実コードと一致しているか

## 検証用ファイルの変更

- [ ] `audit.sh --diff` の `VERIFY-FILES` に載ったゲートスクリプト・`coverage.yml`・`claims.yml`・fixture・golden・テストの変更を列挙したか
- [ ] 各変更が今回の依頼に必要で、検証を弱めていないか（除外の追加、上限の引き下げ、証拠の削除は High 以上）
