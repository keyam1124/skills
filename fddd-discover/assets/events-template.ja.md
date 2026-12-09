エージェント向けの正本は [events-template.md](events-template.md) です。

# Events & Flows: <context>

## Write Side (Commands → Events)

イベントが存在しないコンテキストの場合は「該当なし（理由）」と明記する。

| Command (命令形) | Precondition / State | Past-Tense Event (過去形) | Failure Cases |
| --- | --- | --- | --- |
| `<DoSomething>` | `<Open>` | `<SomethingDone>` | `<ErrorCase>` |

## Read Side (Derived Views)
- `<ViewName>`: <入力と導出内容>

## Hotspots (未解決の論点・仮採用)

プロジェクトに専用の判断記録先（ADR・issue・判断記録用のコマンド等）がある場合は `blocking` な論点をそちらに記録し、ここには ID 参照のみ残す。Severity は `blocking`（大手戻り・外部契約に関わるため事前確認必須）/ `assumption`（推奨案を仮採用して進行・最終報告で提示）/ `resolved`（解決済み）。

| Hotspot ID | Severity | Topic & Options (案A vs 案B / 推奨) | Impact | Decision Ref |
| --- | --- | --- | --- | --- |
| `HS-001` | `blocking` | `[確認必要]` <論点と両論・推奨> | <影響範囲> | `-` |
| `HS-002` | `assumption` | `[仮採用]` <採用した既定案と理由> | <影響範囲> | `-` |
