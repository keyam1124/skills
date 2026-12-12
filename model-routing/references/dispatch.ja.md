# 派遣リファレンス

各エージェントへの到達方法と、上限とタスク失敗の見分け方。マシン固有の詳細は設定が持つ。このファイルは間違えやすい形をまとめる。

## Effort ラダー

共通ラダーは `minimal < low < medium < high < xhigh < max < ultra`。すべてのエージェントがすべての段階を持つわけではない。

| エージェント | パラメーター | 受け付ける段階 |
|---|---|---|
| DSH | ネイティブなサブエージェントの `reasoningEffort`、またはプロファイル既定 | `low` … `max`（現在のプロファイルは `max` が既定） |
| Codex | `-c model_reasoning_effort=<level>`、または `config.toml` の `reasoning_effort` | `none`、`minimal`、`low`、`medium`、`high`、`xhigh`、`max`、`ultra` |
| Claude Code | 起動時の `--effort <level>`。`Agent` ツールは継承することがある | `low`、`medium`、`high`、`xhigh`、`max` |
| Pi | `--thinking <level>`、または `--model` の `:<level>` 接尾辞 | `off`、`minimal`、`low`、`medium`、`high`、`xhigh`、`max` |

段階が拒否されたら、二度と渡さない。その以下で最も高い受け付ける段階に合わせ、そう言う。

## DSH

- 既定モデルと Effort は `~/.dsh/profiles/<profile>/cordis.patch.yml` の `agent-default-model` にある。現在の web プロファイルは `opencode-go/deepseek-v4.1-flash` の `max`。
- Codex は `subagent_oar` ツール経由で届く。`codex` CLI は既定にしない。web プロファイルのランタイムは次のとおり。
  - `codex` — Codex のネイティブ既定（`~/.dsh/AGENTS.md` によると `gpt-6.2-sol`、`medium`）。
  - `codex-sol-high` — `gpt-6.2-sol`、`high`。
  - `codex-terra-medium` — `gpt-6.1-terra`、`medium`。

これらの別名は古い GPT モデルに固定されている。Astra 用の OAR ランタイムは無いため、この設定の `codex` エージェントは DSH から `codex exec` を使う。DSH を Astra の OAR に切り替える前に、Astra 用ランタイムを追加する。

- `subagent_oar` は一往復。ブリーフは自己完結で書き、親は同じ子に追加指示を送れない。
- ネイティブなサブエージェントは同じプロバイダーを扱う。`subagent_oar` はそれが公開するエージェントにだけ使う。

## Codex

```sh
codex exec -m gpt-6.3-astra -c model_reasoning_effort=high - < brief.md
```

- `-` は標準入力からブリーフを読む。`exec` が非対話の面。プロバイダーが名前を変えたら `pi --list-models` か Codex のモデル一覧で Astra の ID を確認する。
- `~/.codex/config.toml` は既定モデル（`model`）と Effort（`model_reasoning_effort`）を持つ。このスキルから書き換えず、呼び出しごとに上書きする。
- Codex のステータス行は `5h` と週次のウィンドウを表示できる。プランやアカウントを名指しする quota エラーはアカウント単位。モデルを名指しするものはそのモデルを飛ばす。
- Codex ハーネスの中では `spawn_agent` がネイティブな面。モデルと reasoning effort のパラメーターは版で変わる。公開されているものを渡し、無ければ上のフラグで起動して `effort=inherited` と記録する。

## Claude Code

```sh
claude -p --model claude-opus-5-5 --effort high < brief.md
```

- `-p`/`--print` が非対話。`--model` は ID、`--effort` は `low` … `max`。
- Claude Code ハーネスの中では、`Agent` ツールはモデルを受け付けるが Effort は受け付けないことがある。その場合、セッションの `--effort` が適用される段階。どちらも無ければ `effort=inherited` と記録する。
- Claude の上限は結果テキストに出る（`usage limit reached`、`5-hour limit`、`weekly limit`、`resets at`）。リセット文言を `retry_after` の根拠にする。

## Pi

```sh
pi -p --model anthropic/claude-opus-5-5:high < brief.md
# 同等:
pi -p --model anthropic/claude-opus-5-5 --thinking high < brief.md
```

- `--model` は `provider/id` と任意の `:<thinking>` 接尾辞を取る。`--thinking` が接尾辞を上書きする。モデル ID 自体にコロンがある場合（`ollama/gemma4:26b`）は `--thinking` を優先する。
- `pi --list-models` が利用可能なものを列挙する。`~/.pi/agent/settings.json` は `defaultModel`、`defaultProvider`、`enabledModels` を持つ。
- Pi のモデル ID はプロバイダー接頭辞を含む。DSH のモデル ID は含まないことがある。別々のスラッグにする。
- `subagent` 拡張がモデルと thinking レベルを受け付けるなら渡す。受け付けなければ CLI を使う。

## T3 Code

- `delegate_task` に `target.providerInstanceId` と `target.model` を渡す。Effort はプロバイダーが公開するときだけ `target.options` に入れる。
- T3 は DSH のランタイム別名を理解しない。モデル ID（`gpt-6.3-astra`）を使い、`codex-sol-high` のような OAR 別名を使わない。

## ブリーフを渡す

ブリーフをファイルに書き、コマンドに標準入力から読ませる。シェルの長さ制限と引用の事故を避けられる。

```sh
brief=$(mktemp -t model-routing-brief.XXXXXX)
cat > "$brief" <<'EOF'
Goal:
Scope:
Constraints:
Verification:
Return:
EOF
codex exec -m gpt-6.3-astra -c model_reasoning_effort=high - < "$brief"
rm -f "$brief"
```

ターゲットの worktree で実行する。並列ワーカーにはそれぞれの worktree か出力先を与える。親の会話をブリーフに貼らない。

CLI が標準入力からブリーフを読まない版なら、プロンプト引数で渡す（`claude -p "$(cat brief.md)"`、`pi -p "$(cat brief.md)"`）。一度 `--help` で確認し、推測しない。

## 上限のシグナル

| 分類 | よくある文言 | 備考 |
|---|---|---|
| `quota` | `usage limit`、`quota exceeded`、`insufficient_quota`、`plan limit`、`weekly limit`、`credits exhausted` | アカウント、プラン、共有ウィンドウを名指しするならアカウント単位。1モデルを名指しするならモデル単位。 |
| `rate` | `429`、`too many requests`、`rate_limit_exceeded`、`retry-after`、`slow down` | 短命。一度待って再試行し、その後は短いクールダウン（`rate_cooldown`、既定15分）。 |
| `auth` | `401`、`403`、`invalid api key`、`not logged in`、`OAuth token expired` | 再認証は人間の作業。アカウントをブロックする。 |
| `model-missing` | `model not found`、`unknown model`、`unsupported model`、`invalid model` | アカウントは正常。次のターゲットへ。 |
| `transient` | `500`、`502`、`503`、`504`、`timeout`、`connection reset` | 一度再試行し、フォールバック。 |
| `task` | テスト失敗、誤った出力、拒否、未完成の成果物 | 上限ではない。エスカレーション。 |

裸の `429` は rate 制限であり、quota の証拠ではない。同じメッセージに quota の語があればそちらが勝つ。

## クロスベンダー検査

`models.<model>.vendor` を使う。モデルが省略しているなら `accounts.<model.account>.provider`。両者が違うときにアカウントのプロバイダーを代理にしない。再販が別ベンダーのモデルを持つことがある。OpenCode Go 上の DeepSeek は独立性の判定では DeepSeek のまま。

親のベンダーは現在のターンを答えているモデルのベンダー。不明なら検査は実行できていない。推測せず、そう言う。

## やってはいけないこと

- アダプタの無いターゲットを起動し、「最も近いモデル」と呼ぶ。
- DSH のランタイム別名をモデル ID として使う。Pi のスラッグを Codex で使う。
- 拒否されたモデル ID を再試行する。また拒否される。
- タスク失敗を quota 扱いし、フォールバックチェーンを燃やす。
- キーやトークンを設定、状態、ブリーフに置く。
