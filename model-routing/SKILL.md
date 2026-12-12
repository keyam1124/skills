---
name: model-routing
description: Assign work to an agent, model, effort, and account from a declarative routing table, with explicit fallback when a subscription usage limit is hit. Use when choosing a model or subagent, delegating across Codex, Claude Code, Pi, or DSH, handling a quota or usage-limit error, editing model assignments, or on /model-routing. モデル割当、サブスク上限、フォールバックの設計や変更にも使う。
license: MIT
---

# Model routing

Decide who runs the work, on which account, at what effort, and what happens when that account is capped. The routing table is the source of truth. This skill is the procedure that reads it.

It answers four questions for every delegated task:

1. **Who** — agent (Codex, Claude Code, Pi, DSH) and model.
2. **On what** — provider account and form: subscription, metered API, or local. Forms classify accounts; `fallback_forms` decides which may be fallback hops.
3. **How hard** — effort level within the model's ladder.
4. **If capped** — fall back down an explicit chain, or stop.

## Files

- Config: `~/.agents/model-routing.yml` (`MODEL_ROUTING_CONFIG` overrides).
- Limit state: `~/.agents/model-routing.state.json` (`MODEL_ROUTING_STATE` overrides).

Read the config at the start of any task that will delegate. If it is missing or fails validation, run **Setup** at the end of this file. Never invent an account, model, slug, or effort level.

The schema lives in `references/config.md`, the per-agent commands and limit signals in `references/dispatch.md`, and the edge cases in `references/policy.md`. Open the relevant one before dispatching to an agent you have not used in this session.

## 1. Resolve the role

Walk `roles` in file order and take the first whose `when` matches the task's **dominant** work, not every incidental step. `use` is a target id or a list of targets. Use `defaults.role` when nothing matches.

If the task mixes kinds, split it and resolve each part separately. A feature that also needs a prose report is two dispatches, not one compromise role.

Before dispatching, state the resolution on one line:

```
route: role=<id> target=<id> agent=<agent> model=<model> effort=<effort> account=<account> form=<form>
```

For a panel or a list, one line per seat.

### Selecting from a list

- `select: first` (default) — the first eligible target after the vendor and availability filters.
- `select: all` — one subagent per target. This is a panel; drop a seat when its account is unavailable, its model is capped for the run, or its adapter is missing, and keep at least two seats, or report that the panel cannot run. Do not replace a dropped seat with another target.
- `select: cross_vendor` — the first target whose `models.<model>.vendor` differs from the parent's vendor. If the parent vendor is unknown, take the first eligible target and say the vendor check did not run.

Vendor is `models.<model>.vendor`, or `accounts.<model.account>.provider` when the model omits it. `vendor: different_from_parent` on a role applies the same filter to `use` before selection. A role with that constraint and no eligible target stops; it does not silently run on the parent's vendor.

A role with several targets picks the target the user named; otherwise the first.

## 2. Set the effort

Start from `targets.<id>.effort`. Apply at most one rule from `allocation.effort_adjust`, first match wins:

- A positive delta never lowers the target. Take the lower of `target.effort + delta` and `allocation.effort_ceiling`, then never go below `target.effort`.
- A negative delta lowers the target, but not below `allocation.effort_floor` and never above the target.
- Then clamp to the levels listed in `models.<model>.efforts`; if the level is missing, use the highest listed level at or below it.

With no rule, keep the target's explicit effort, which may be above the ceiling. The ceiling limits automatic adjustment, not a deliberate target such as a `max` judge seat.

Pass the effort only when the dispatch surface can apply it. If it cannot, record `effort=inherited`; never claim a level that was not set.

## 3. Preflight the account

Read the state file. An account is unavailable when either is true:

- `status: capped` and `retry_after` is in the future or missing.
- `status: blocked` (auth failure) until a human clears it.

An expired cap is available. Clear it when the run succeeds, not before.

Check every target before dispatch, panel seats included. An account-level limit marks every target whose model points at that account, including the same model reached through another agent. A limit that names one model is model-specific: skip every target of that model for the run and keep the account usable for other models.

Use the helper when Python 3 is available; otherwise edit the JSON in the same shape.

```bash
python3 ~/.agents/skills/model-routing/scripts/state.py check openai-sub
python3 ~/.agents/skills/model-routing/scripts/state.py cap openai-sub --kind quota --until 2026-12-11T15:00:00Z --detail "usage limit"
python3 ~/.agents/skills/model-routing/scripts/state.py clear openai-sub
```

`check` exits 0 when usable and 3 when capped or blocked. Pass `--minutes` when your configured `cooldown` or `rate_cooldown` differs from the helper's defaults (300 and 15 minutes).

## 4. Dispatch

Use the current harness's native subagent tool when the target's agent is reachable there. Match the surface, not the model name:

| Harness | Native surface |
|---|---|
| Claude Code | `Agent` |
| Codex | `spawn_agent` |
| Pi | `subagent` |
| DSH | its native subagent tool |
| T3 Code | `delegate_task` |

When the target's agent differs from the current harness, use `agents.<id>`:

- `kind: native` — only valid inside that agent. From elsewhere, the target is unreachable; do not pretend.
- `kind: cli` — build the command from `command`, substituting `{slug}`, `{effort}`, `{model}`, and `{prompt_file}`. Run it from the target worktree. Prefer stdin for the brief.
- `kind: subagent_oar`, or a `from_dsh` block with that kind — DSH only. Use `target.runtime` first, then `runtime_by_effort[<effort>]`, then `default_runtime`.
- `kind: manual` — do not dispatch. Report the app, model, and effort, ask the user to run the task there, and wait for the result. Manual targets are never fallback-eligible.

If no adapter exists, stop and report the target plus the adapter that is missing. Never substitute a different target by hand.

If the role has `read_only: true`, give the subagent no write tools.

Give every subagent a self-contained brief: goal, scope, constraints, exact verification, and what to return. A worker inherits none of this conversation.

## 5. Handle failure

Classify before acting. **A task failure is not a limit.** Account-level `signals` extend the quota and rate text for that account; use them before the generic patterns.

| Class | Signals | Action |
|---|---|---|
| `quota` | usage limit, quota, plan limit, weekly/monthly limit, credits exhausted | Mark the account capped. Follow the policy. |
| `rate` | 429, too many requests, retry-after, slow down | Wait once (30–60 s) and retry the same target. A second hit marks the account cool for `defaults.rate_cooldown` (default 15m) or the retry-after value, then follows the policy. |
| `auth` | 401/403, invalid key, not logged in, OAuth expired | Mark the account blocked. Follow the policy. Never retry blindly. |
| `model-missing` | model not found, unknown model, unsupported model | Do not mark the account. Follow the policy. |
| `transient` | 5xx, timeout, connection reset | Retry once, then follow the policy. |
| `task` | tests fail, wrong output, refusal, incomplete artifact | Escalate: retry, then the next chain target. Never mark the account. |

Parse a reset time from the error when it is present ("resets at 15:00", "try again in 2h"). Otherwise use `now + defaults.cooldown` for a quota, or `now + defaults.rate_cooldown` for a rate.

If the error names one model (for example a weekly Opus limit), skip every target of that model for this run, including panel seats, and follow the policy to the next eligible model. A different model on the same account is eligible. Do not write an account entry. Mark the account only when the error names the account or the plan, or a window shared across the account.

### Fallback

`policies.<id>.on_limit` decides.

- `stop` — do not use another target. Report the failure class, the account and reset time if a limit caused it, and the chain that was available. A policy with an empty chain is the explicit "no fallback" choice.
- `fallback` — walk `chain` in order. Skip the role's own target, a target whose account is unavailable, a target whose agent has no adapter, a target whose account form is not in `fallback_forms` (the policy's, else `defaults.fallback_forms`), or a target whose vendor equals the parent's vendor when the policy sets `require_different_vendor: true`. Dispatch at most `max_hops` fallbacks, counting attempts, not skips.

If `defaults.confirm_cross_form` is true and the next hop changes form (subscription to metered API, or the reverse), stop and report the proposed hop instead of running it. An explicit chain entry is consent to its cost; this flag is for stricter runs.

Say every switch out loud:

```
fallback: astra-med -> opus-high (openai-sub quota; policy=independent)
```

Never switch silently. An API target is not a fallback here even when it appears in a chain; `fallback_forms` decides, and this machine lists only `subscription`.

### Escalation on task failure

1. Retry once on the same target with the failure, the evidence, and the missing context.
2. If it fails again, move to the next target in the policy chain, skipping the current target and applying the same account, adapter, form, and vendor filters as a fallback.
3. If the chain is exhausted or that target also fails, stop and report every attempt with its evidence.

Do not raise effort by more than one step per attempt, and do not use a task failure as a reason to change account.

## 6. Record

After the run, update the state for `quota` and `auth`, and for `rate` only after the retry fails. On a success, clear a **cap** on that account and note it. A block stays until a human clears it with `state.py clear`. Keep one entry per account and at most 20 events. Never store prompts, outputs, keys, or tokens.

## 7. Report

For one dispatch, keep the `route:` line. For more than one, end with a table:

| Role | Target | Agent | Model | Effort | Account | Form | Result |
|---|---|---|---|---|---|---|---|

Include every fallback and its reason, every dropped panel seat, every `effort=inherited`, and any vendor check that could not run. Report the account state change when a cap was recorded.

## Hard rules

- The config wins over this file's examples. Edit the config, not the procedure.
- Never use an account that is capped before `retry_after` or blocked.
- API is a type here, not a fallback. An API account is eligible for a fallback hop only when `fallback_forms` lists `api`; this machine lists `subscription` only. With `confirm_cross_form: true`, stop and ask before any form change that `fallback_forms` does allow.
- Never exceed the effort ceiling through automatic adjustment, and never claim an effort that was not applied.
- Never fabricate a model id or slug. A rejected slug is `model-missing`; say which target was rejected.
- One retry for `rate` or `transient`. No loops, no hammering a capped account to see if it recovered.
- Treat a limit as account-wide when it names the account, the plan, or a window shared across the account. A limit that names a model is model-specific even when it also names a window; skip every target of that model. A 429 alone does not prove a quota; classify by the error text, not the status code.
- Task failure escalates; it does not consume the fallback chain as if it were a limit.
- A manual target is never a fallback hop. It runs only when the user runs it, and the skill waits for the result.
- No secrets in the config or the state. Reference environment variables by name in docs, never by value.
- If this skill and a repository `AGENTS.md` disagree about delegation (for example, DSH requires `subagent_oar` for Codex), the repository rule wins. This skill chooses the target; the repository decides the transport.

## Relationship to pstack

pstack writes one model per fixed role to `~/.agents/pstack-models.md`, and each pstack skill reads its own line. The assignment unit here is a **target**: agent + model + effort + account. A pstack line such as `bug-fix: deepseek-v4.1-flash` corresponds to a target like `flash-high` once you choose the agent that runs it and the account that pays for it. Read the pstack file as a hint when creating the config; do not edit it from here.

## Setup

Run this when the config is missing, when the user asks to change assignments, or after adding an agent or account.

1. **Detect.** List the installed agents (`command -v codex claude pi dsh`) and read their model settings: `~/.codex/config.toml`, `~/.claude/settings.json`, `~/.pi/agent/settings.json`, `~/.dsh/profiles/*/cordis.yml` and `cordis.patch.yml`. Check `~/.agents/pstack-models.md` for an existing role mapping.
2. **Confirm the accounts.** For each provider, ask for the form (`subscription`, `api`, `local`), the plan name, and which agents may use it. Do not guess a plan or a billing form. Set `defaults.fallback_forms`; include `api` only if a metered fallback is allowed.
3. **Confirm the assignments.** Propose one target per role and the fallback chain for each policy. Ask which roles must stop instead of falling back.
4. **Write.** Create the config at the path above, using `assets/model-routing.example.yml` as the shape. Keep secrets out. If the config already exists, read it and change only what the user asked; do not regenerate it from the example.
5. **Validate.** Run `ruby ~/.agents/skills/model-routing/scripts/validate.rb` (or the config path). Fix every error. Warnings are choices, not failures. If Ruby is unavailable, check every reference by hand against `references/config.md`.
6. **Show the table.** Print account, form, target, agent, model, effort, and policy for every role. State the fallback behavior in one line per policy.

A minimal config needs one account, one model, one target, one policy, and one role. Add the rest only when they earn their keep.
