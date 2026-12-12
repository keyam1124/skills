# ルーティングポリシー

決定の正確な順序と、間違えやすいケース。

## 解決

```
task
  -> role      主たる作業に合う最初の `when`
  -> targets   role.use をベンダーと可用性で絞る
  -> target    select: first | all | cross_vendor
  -> effort    target.effort + 最大1つの調整。正の差分は基準を下げない
  -> account   target.model.account
```

適格なターゲットを作れない最初の段階で止まる。適格なターゲットの無い役割はルーティング失敗であり、親モデルを使う許可ではない。

## 事前確認

ターゲットごとに、そのアカウントを状態から読む。

```
entry = state.accounts[account]

blocked  if entry.status == "blocked"
capped   if entry.status == "capped" and (entry.retry_after is missing or in the future)
usable   otherwise
```

期限切れの上限は使える。成功した実行の後に解除する。実行そのものが証拠であり、その前には解除しない。

アカウントを名指しする上限はアカウント単位。`openai-sub` が上限中なら、次はすべて使えない。

- `astra-high`（codex、gpt-6.3-astra、high）
- `astra-med`（codex、gpt-6.3-astra、medium）
- `astra-low`（codex、gpt-6.3-astra、low）

上限中アカウントが早く回復したか確かめるために叩かない。記録した `retry_after` を使う。

## フォールバック

```
if primary is unusable:
    if policy.on_limit == "stop": report and stop
    else: start at chain[0]

on a classified failure:
    quota  -> record cap; if stop: report and stop; else walk chain
    rate   -> wait once; retry; on a second hit record cooldown and walk chain
    auth   -> record block; if stop: report and stop; else walk chain
    model  -> walk chain (do not record an account state)
    transient -> retry once; then walk chain

walk chain:
    hops = 0
    current_form = accounts[primary.model.account].form
    for target in chain:
        skip if target == primary
        skip if its account is unusable
        skip if no adapter exists
        skip if its form not in fallback_forms
        skip if require_different_vendor and vendor == parent_vendor
        target_form = accounts[target.model.account].form
        if confirm_cross_form and target_form != current_form: stop and report the hop
        dispatch
        current_form = target_form
        hops += 1
        if success: return
        if hops >= max_hops: stop
    report every skipped target and why
```

`max_hops` は派遣を数え、スキップは数えない。5つのターゲットのチェーンで3つのアカウントが上限中なら、実際の試行は最大 `max_hops` 回。

`fallback_forms` は `defaults.fallback_forms` を既定とし、ポリシーが上書きできる。チェーンのホップだけを絞り、役割の主ターゲットは実行される。`[subscription]` なら API アカウントは有効な種別だがフォールバックにはならない。

`manual` エージェントは自動アダプタを持たないため、フォールバックのホップとしては常に飛ばす。Antigravity は manual ではない。`agy -p` を `kind: cli` で使う。

`confirm_cross_form` は **直前の試行** の形態と比べる。主ターゲットの形態ではない。最初の試行前は、直前の形態は主ターゲットのもの。サブスク → API → サブスクと渡るなら、両方の境界で確認する。

## 状態

状態ファイルは観測した上限のキャッシュであり、スケジューラーではない。

- `quota` → `status: capped`、`retry_after` = 読んだリセット時刻、または `now + defaults.cooldown`。
- `rate`（2回目）→ `status: capped`、`kind: rate`、`retry_after` = `now + defaults.rate_cooldown`（15分）または `retry-after` の値。
- `auth` → `status: blocked`、自動失効なし。
- そのアカウントでの成功 → **上限** を解除する。**ブロック** は人間が解除するまで残る。
- 期限切れのエントリは無視し、`gc` が削除する。

`model-missing` や `task` の失敗で上限を書かない。悪いモデル ID は設定のバグであり、使い切ったアカウントではない。

モデル単位の上限はアカウントの上限ではない。エラーが1つのモデルを名指しし（例: Opus の週次上限）、同じアカウントの別モデルがまだ答えるなら、その実行ではそのモデルのすべてのターゲットを飛ばし、次のターゲットを試す。アカウントのエントリは書かない。アカウント、プラン、アカウント共有のウィンドウを名指ししたときだけアカウントの上限を書く。

2つの実行が同時に同じアカウントに当たったら、最後の書き込みが勝つ。両方が同じ上限を観測しているので許容する。個人のルーティングキャッシュにロックを足さない。

## ワークケース

### 1. タスク途中の OpenCode Go レート制限

`implementation` は `flash-high`（DSH、OpenCode Go サブスク）で走る。プランが `429 rate_limit_exceeded` を返す。一度待って再試行し、再試行も失敗する。`opencode-go` に `rate` の上限を `rate_cooldown`（15分）で記録し、`standard` を歩く。

- `astra-med`（OpenAI サブスク）— 使える。実行する。
- 報告: `fallback: flash-high -> astra-med (opencode-go rate; policy=standard)`。

タスクは新しいターゲットで同じブリーフからやり直す。途中の成果物を検証済みのようにフォールバックへ渡さない。

### 2. フォールバックなしのサブスク上限

`review` は `astra-med` で走る。Codex が `You've hit your usage limit. Try again at 3:00 PM.` を返す。`openai-sub` を15:00まで上限中にする。`independent` にはチェーンがあるので `opus-high` へ進む。ポリシーが `no-fallback` なら、止まって報告する。

```
stopped: astra-med (openai-sub quota, retry_after=2026-12-11T15:00:00Z)
policy=no-fallback has no chain. No work was run on another account.
```

親モデルで黙ってレビューを実行しない。

### 3. Claude の5時間上限

`final-review` は `opus-high` で走る。Claude Code が `Claude usage limit reached. Resets at 14:00.` を返す。`anthropic-sub` を上限中にする。`independent` は親と別ベンダーを要求する。親が DeepSeek なら `astra-high`（OpenAI）が適格。親が Codex/OpenAI なら `astra-high` は適格でないので `flash-max` を試す。どの検査を実行したかを言う。

### 4. 拒否されたモデル ID

ターゲットのスラッグがインストール済み CLI に合わない（`model not found`）。アカウントを記録せず、同じスラッグを再試行しない。次のターゲットへ進み、悪いスラッグを報告する。次の実行の前に設定を直す。

### 5. パネル席が上限

`panel` は `[flash-high, astra-high, opus-high]` を `select: all` で使う。`openai-sub` が上限中。`astra-high` の席を落とし、残り2つを走らせ、報告する。

```
panel: 2/3 seats (astra-high dropped: openai-sub quota until 15:00)
```

2席を下回るなら、止まってパネルを実行できないと報告する。1モデルのパネルはパネルではない。

### 6. 親ベンダー不明の judge

`judge` は `select: cross_vendor` を使う。現在のモデルがツールに公開されていない。最初のターゲットを取り、実行し、`vendor check did not run` と述べる。ハーネス名から親のベンダーを推測しない。ハーネスは複数ベンダーを持てる。

### 7. 1モデルだけが上限

`judgment` は `opus-high` で走る。Claude Code が Opus の週次上限を返し、Sonnet はまだ答える。その実行ではすべての Opus ターゲット（`opus-max` を含む）を飛ばす。`standard` はまず `astra-med`（別アカウント）へ歩き、次に `sonnet-high`（同じアカウント、今は適格）へ進む。`anthropic-sub` を上限中にしない。アカウントはまだ動く。

### 8. API は種別であり、フォールバックではない

`standard` は `astra-med`、`sonnet-high`、`opus-high`、`flash-high` を列挙する。`fallback_forms: [subscription]`。チェーンに API ターゲットを足す。たとえば `form: api` の従量 `gpt-api`。リゾルバーは他の不適格ホップと一緒に飛ばし、次のサブスクリプションターゲットへ進む。アカウントを記録せず、ユーザーにも聞かない。ポリシーが既に除外している。スキップは `form not allowed` と報告する。

### 9. タスク失敗であり、上限ではない

実装はコンパイルできるがテストが落ちる。`task` の失敗。同じターゲットで、落ちたテストと関係するコードを添えて一度再試行する。また失敗したら、ポリシーのチェーンの次のターゲットへ移る。そのターゲットも失敗したら、止まってすべての試行を報告する。アカウントの上限を記録せず、`confirm_cross_form` に触らない。

## Effort の調整

ルールは最大1つ。役割のターゲットが通常の段階を既に表し、調整は役割が事前に知れない例外のためのもの。

```
base = target.effort
if delta > 0: effective = max(base, min(base + delta, ceiling))
if delta < 0: effective = min(base, max(base + delta, floor))
effective = highest level in model.efforts <= effective
```

`ceiling: xhigh` の例。

- `astra-med` + 1（セキュリティまたは並行性のレビュー）→ `high`。
- `astra-high` + 1（最終レビューまたは複数モジュールの変更）→ `xhigh`。
- `astra-low` − 2（機械的）→ `low`（下限）。
- `flash-high` + 1 → `xhigh`。
- `flash-high` + 2 → `xhigh`（上限）、`max` ではない。
- `opus-high` + 1 → `xhigh`。
- `flash-max` + 1 → `max`（正の差分は基準を下げない。上限が `xhigh` でも）。

明示的な `max` ターゲットは `max` のまま。上限は意図的な選択を下げない。負の差分は定型作業のために下げられる。

## 報告契約

すべての派遣は、読者が選択を再現できる情報で終える。

```
route: role=implementation target=flash-high agent=dsh model=deepseek-v4.1-flash effort=high account=opencode-go form=subscription
```

切り替え時。

```
fallback: flash-high -> astra-med (opencode-go rate; policy=standard; hop 1/2)
```

停止時。

```
stopped: role=final-review target=opus-high (anthropic-sub quota; retry_after=...; policy=independent)
```

報告は、落としたパネル席、継承した Effort、実行できなかったベンダー検査も名指しする。それ以外は要らない。
