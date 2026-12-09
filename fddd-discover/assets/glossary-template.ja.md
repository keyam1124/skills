エージェント向けの正本は [glossary-template.md](glossary-template.md) です。

# Glossary: <context>

## Bounded Context
- **Scope**: <このコンテキストが所有する責務と整合性境界>
- **Out of Scope**: <扱わない責務・他コンテキストとの境界>
- **Directory Layout**:
  - Pure Core: `<context>/`（Write 側: コマンド・イベント・状態遷移、Read 側: 導出ビュー）
  - Imperative Shell: `<shell-dir>/`（永続化・ID/時刻・外部 I/O）

## Ubiquitous Language

| Term | Definition | Notes / Aliases |
| --- | --- | --- |
| `<Term>` | <このコンテキスト内での厳密な意味> | `[確認必要: ...]` |
