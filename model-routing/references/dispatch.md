# Dispatch reference

How to reach each agent and how to tell a limit from a task failure. The config carries the per-machine details; this file carries the shapes that are easy to get wrong.

## Effort ladders

The common ladder is `minimal < low < medium < high < xhigh < max < ultra`. Not every agent exposes every level.

| Agent | Parameter | Accepted levels |
|---|---|---|
| DSH | `reasoningEffort` on the native subagent, or the profile default | `low` … `max` (the current profile defaults to `max`) |
| Codex | `-c model_reasoning_effort=<level>` or `reasoning_effort` in `config.toml` | `none`, `minimal`, `low`, `medium`, `high`, `xhigh`, `max`, `ultra` |
| Claude Code | `--effort <level>` at launch; the `Agent` tool may inherit it | `low`, `medium`, `high`, `xhigh`, `max` |
| Pi | `--thinking <level>`, or the `:<level>` suffix on `--model` | `off`, `minimal`, `low`, `medium`, `high`, `xhigh`, `max` |

If a level is rejected, do not pass it again. Clamp to the highest accepted level at or below it and say so.

## DSH

- Default model and effort live in `~/.dsh/profiles/<profile>/cordis.patch.yml` under `agent-default-model`. The current web profile is `opencode-go/deepseek-v4.1-flash` at `max`.
- Codex is reached through the `subagent_oar` tool, not the `codex` CLI. The configured runtimes in the web profile are:
  - `codex` — the native Codex default (`gpt-6.2-sol`, `medium`, per `~/.dsh/AGENTS.md`).
  - `codex-sol-high` — `gpt-6.2-sol`, `high`.
  - `codex-terra-medium` — `gpt-6.1-terra`, `medium`.

These aliases are pinned to the old GPT models. Astra has no OAR runtime, so the `codex` agent in this config uses `codex exec` from DSH. Add an Astra OAR runtime before switching DSH to OAR for Astra.

- `subagent_oar` is one-shot: the brief must be self-contained, and the parent cannot send a follow-up into the same child.
- Native subagents handle the same provider. Use `subagent_oar` only for the agents it exposes.

## Codex

```sh
codex exec -m gpt-6.3-astra -c model_reasoning_effort=high - < brief.md
```

- `-` reads the brief from stdin. `exec` is the non-interactive surface. Confirm the Astra id with `pi --list-models` or Codex's model list if the provider renames it.
- `~/.codex/config.toml` holds the default model (`model`) and effort (`model_reasoning_effort`). Do not rewrite it from this skill; override per invocation.
- The Codex status line can show `5h` and weekly windows. A quota error that names the plan or account is account-wide; one that names a model skips that model.
- Inside the Codex harness, `spawn_agent` is the native surface; its model and reasoning-effort parameters vary by version. Pass what it exposes; otherwise launch with the flags above and record `effort=inherited`.

## Claude Code

```sh
claude -p --model claude-opus-5-5 --effort high < brief.md
```

- `-p`/`--print` is non-interactive. `--model` takes the id; `--effort` takes `low` … `max`.
- Inside the Claude Code harness, the `Agent` tool accepts a model but may not accept an effort. The session's `--effort` is then the level that applies. If neither is set, record `effort=inherited`.
- Claude usage limits are reported in the result text (`usage limit reached`, `5-hour limit`, `weekly limit`, `resets at`). Treat the reset text as the source for `retry_after`.

## Pi

```sh
pi -p --model anthropic/claude-opus-5-5:high < brief.md
# equivalent:
pi -p --model anthropic/claude-opus-5-5 --thinking high < brief.md
```

- `--model` accepts `provider/id` and an optional `:<thinking>` suffix. `--thinking` overrides the suffix. Prefer `--thinking` when the model id itself contains a colon, as `ollama/gemma4:26b` does.
- `pi --list-models` enumerates what is available; `~/.pi/agent/settings.json` holds `defaultModel`, `defaultProvider`, and `enabledModels`.
- Pi's model ids include the provider prefix. A DSH model id may not; keep the two in separate slugs.
- The `subagent` extension may accept a model and a thinking level. Pass them when it does; otherwise use the CLI.

## Antigravity (Google AI Pro)

- `agy -p` runs one non-interactive prompt.
- Command: `agy -p --model gemini-4-neon --effort high "$(cat brief.md)"`. `--effort` accepts `none`, `low`, `medium`, `high`, `xhigh`, `max`.
- Use the base model id (`gemini-4-neon`, `gemini-4-hydrogen`) and let `--effort` choose the level. The logs show the resolved names `gemini-4-neon-high` and `gemini-4-hydrogen-medium`; that is the model plus effort, not a separate id to pass.
- Google AI Pro is a subscription. It is not a metered API.
- If `agy -p` blocks on tool permissions, add `--dangerously-skip-permissions` (or `--mode auto`) to the command in the config.

## T3 Code

- Use `delegate_task` with `target.providerInstanceId` and `target.model`. Effort goes in `target.options` only when the provider exposes it.
- T3 does not understand DSH runtime aliases. Use the model id (`gpt-6.3-astra`), not an OAR alias such as `codex-sol-high`.

## Passing the brief

Write the brief to a file, then let the command read it from stdin. This avoids shell length limits and quoting bugs.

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

Run from the target worktree. Give each parallel worker its own worktree or output path. Do not paste the parent conversation into the brief.

If a CLI does not read the brief from stdin in your version, pass it as the prompt argument instead (`claude -p "$(cat brief.md)"`, `pi -p "$(cat brief.md)"`). Verify once with `--help`; do not guess.

## Limit signals

| Class | Typical text | Notes |
|---|---|---|
| `quota` | `usage limit`, `quota exceeded`, `insufficient_quota`, `plan limit`, `weekly limit`, `credits exhausted` | Account-wide when it names the account, plan, or shared window; model-specific when it names one model. |
| `rate` | `429`, `too many requests`, `rate_limit_exceeded`, `retry-after`, `slow down` | Short-lived. One wait and retry, then a short cooldown (`rate_cooldown`, 15m by default). |
| `auth` | `401`, `403`, `invalid api key`, `not logged in`, `OAuth token expired` | Re-authenticating is a human action. Block the account. |
| `model-missing` | `model not found`, `unknown model`, `unsupported model`, `invalid model` | The account is fine. Move to the next target. |
| `transient` | `500`, `502`, `503`, `504`, `timeout`, `connection reset` | One retry, then fallback. |
| `task` | failing tests, wrong output, refusal, incomplete artifact | Not a limit. Escalate. |

A bare `429` is a rate limit, not proof of a quota. A quota word in the same message wins.

## Cross-vendor checks

Use `models.<model>.vendor`, or `accounts.<model.account>.provider` when the model omits it. Do not use the account provider as a proxy when they differ. An API reseller can host another vendor's model: OpenCode Go hosting DeepSeek is still DeepSeek for independence.

The parent vendor is the vendor of the model answering the current turn. If it is unknown, the check did not run; say so instead of guessing.

## What not to do

- Do not launch a target whose adapter is missing and call it "the closest model".
- Do not use a DSH runtime alias as a model id, or a Pi slug in Codex.
- Do not retry a rejected model id. It will be rejected again.
- Do not treat a task failure as a quota and burn the fallback chain.
- Do not put keys or tokens in the config, the state, or the brief.
