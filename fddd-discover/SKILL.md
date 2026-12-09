---
name: fddd-discover
license: MIT
description: 関数型DDDの探索工程として、イベントストーミング、Bounded Context（境界づけられたコンテキスト）の切り分け、ユビキタス言語と Claim（不変条件・業務規則など、検証で裏付ける主張）を整理し、docs/domain/<ctx>/{glossary.md,events.md,claims.yml} を作成・更新する際に使用。「ドメインモデリング」「イベントを洗い出して」「Bounded Contextを決めたい」「不変条件を整理して」等で発火。単純な質問応答、一般の要件メモ作成、既存コードのバグ修正、型実装、形式検証実行、コードレビューには使わない。
---

# ドメイン探索・境界設計・証明可能用語集の作成

実装や型設計の前に、業務領域の言葉・整合性境界・Claim をディスク上の一次成果物へ整理する。事前確認は大手戻りにつながる分岐に絞る。

スクリプトのパスは、`scripts/…` がこのスキルのディレクトリ、`<スキル名>/scripts/…`（例: `<fddd-discover>/scripts/check_claims.sh`）がそのスキルのディレクトリを基準とする。どちらもリポジトリのルートを作業ディレクトリにして実行する。

## Standing Mandates（絶対規定）

1. **大手戻り論点と細部の仕分け**: 選んだ案が違うと型・イベント契約・形式モデルごと作り直しになる論点、および外部契約・互換性に影響する論点だけを `blocking` にする。既存規約や妥当なデフォルトから決められる細部は、推奨案を仮採用（`events.md` の `assumption`）として進行する。
2. **1 回まとめ出し（Decision Brief）**: 既存契約を踏まえたドラフト一式（境界・用語・イベント・Claim）と、要判断の `blocking` 論点（両論・推奨案・影響範囲）を 1 回でまとめて提示する。細部の仮採用一覧も併記し、人間の返答を 3 ファイルへ反映したらそのまま下流工程へ進む。
3. **無断解決の禁止と仮採用の明示**: `blocking` な矛盾・曖昧さを AI が黙って片側に寄せない。仮採用した細部は隠さず `events.md` の `assumption` および最終報告の Assumptions に明記する。
4. **過剰モデリングの回避**: 単純な CRUD で DDD や形式検証の投資に見合わないと判断した場合は、その旨を率直に伝えて軽量設計を提案する。

## 手順

1. **既存契約の確認**: 永続化フォーマット・API スキーマ・既存設計文書・作業ルール（`AGENTS.md` 等）を確認する。プロジェクトに意思決定の専用記録先（ADR・issue・判断記録用のコマンド等）がある場合は `blocking` な質問・回答をそちらへ記録し、`docs/` には決定 ID 参照だけを残す（同じ内容の二重確認はしない）。
2. **Bounded Context の見極め**:
   - **ユビキタス言語**（同じ言葉が同じ意味で通じる範囲）と **整合性境界**（1 トランザクション／1 イベントストリームで強整合する範囲）からコンテキストを区切る。
   - 同一の整合性境界・言語を共有する概念を無理に別コンテキストへ割らない。別ライフサイクル・別更新頻度・外部システム同期など明確な切れ目があるときだけ並列コンテキストを切る。
   - コンテキスト内の **Write 側**（状態遷移）と **Read 側**（一覧表示・レポート等の導出モデル）、および **I/O シェル**（永続化・外部通信）の物理ディレクトリ境界もこの段階で整理する。
3. **イベントとコマンドの記録（必須）**:
   - ドメインイベントは動詞の過去形（例: `OrderPlaced`）、コマンドは命令形（例: `PlaceOrder`）で命名する。
   - `assets/events-template.md` を使って `docs/domain/<ctx>/events.md` を作成する（イベントが存在しない場合も「該当なし」と明記する）。
4. **用語集と Claim の記録**:
   - `assets/glossary-template.md` を使って `docs/domain/<ctx>/glossary.md` にユビキタス言語とディレクトリ境界を定義する。
   - `assets/claims-template.yml` を使って `docs/domain/<ctx>/claims.yml` に Claim（型・形式検証・テストのいずれかで裏付ける業務上の主張。不変条件・業務規則・到達性・権限など）を列挙し、各 Claim に検証区分（`category`）を付与する。工程間では `CLM-` で始まる Claim ID で参照し、業務用語の claim（保険の請求など）と区別する。書き終えたら `scripts/check_claims.sh docs/domain/<ctx>/claims.yml` で構造・ブロッカー・形式検証の coverage を検査する：
     - `type-enforced`: 型システム（ADT・newtype・状態遷移シグネチャ）で静的に強制できる性質
     - `formal-check`: 複数ステップ遷移・並行競合・リトライ・冪等性・集約横断ルールなど、形式検証で確かめる性質
     - `test-enforced`: 型や形式モデルより単体・PBT・結合テストで検証するのが適切な性質
     - `undecided`: 業務判断が未確定で人間の決定を待つ項目（大手戻りするものだけ `blocking: true`）
5. **ディレクトリ配置の整理**:
   - 純粋コアは技術レイヤー名（`domain/` 等）ではなくコンテキスト名（例: `<ctx>/`）とし、純粋な導出モデル（読み取り用のビュー等）をコア外に浮かせない。
   - I/O シェルは `adapters/` 等のシェル用ディレクトリに集約し、トップレベルに宙ぶらりんなファイルや `*Service` を置かない。

## 出力成果物とステータス管理

- `docs/domain/<ctx>/glossary.md` — ユビキタス言語と境界定義
- `docs/domain/<ctx>/events.md` — コマンド・過去形イベント・Write/Read 境界・ホットスポット（重要度: `blocking` / `assumption` / `resolved`）
- `docs/domain/<ctx>/claims.yml` — Claim 一覧（スキーマと検証ルールは `assets/claims-template.yml` と `scripts/check_claims.sh` に従う）。仕様変更の妥当性は Git 差分と独立 `fddd-review` で点検する。

## 通過ゲート・差し戻し

- **通過条件**: `blocking` なホットスポットおよび `blocking: true` の `undecided` Claim が 0 件になり、`scripts/check_claims.sh` の `gate` が `PASS` であること。`scripts/check_claims.sh` は `status: verified` の `formal-check` Claim に対応する `specs/<ctx>/coverage.yml` の `PASS` / `PASS_SIMULATION` も要求する（`--coverage <path>` で明示できる）。`blocking` 論点が 0 件ならそのまま次工程へ進み、`blocking` 論点があった場合は人間の返答を 3 ファイルへ反映した時点で次工程へ進む。
- **上流差し戻し元**: 下流工程で緊急ブレーキ条件（大手戻りする仕様矛盾・外部契約変更・制約のダウングレード）に該当した場合のみ、このスキルへ戻って 3 ファイルを更新し人間へ確認する。Claim の `statement` を緩めない区分調整（`type-enforced` / `test-enforced` / `formal-check` 間の見直し）や表現整備は現行工程で更新する。
