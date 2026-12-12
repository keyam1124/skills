# Routing policy

The exact order of decisions, and the cases that are easy to get wrong.

## Resolve

```
task
  -> role      first `when` that matches the dominant work
  -> targets   role.use, filtered by vendor and availability
  -> target    select: first | all | cross_vendor
  -> effort    target.effort + at most one adjustment; a positive delta never lowers the base
  -> account   target.model.account
```

Stop at the first step that cannot produce an eligible target. A role with no eligible target is a routing failure, not permission to use the parent model.

## Preflight

For every target, read its account from the state:

```
entry = state.accounts[account]

blocked  if entry.status == "blocked"
capped   if entry.status == "capped" and (entry.retry_after is missing or in the future)
usable   otherwise
```

An expired cap is usable. Clear it after a successful run, not before; the run itself is the proof.

A cap that names the account is account-wide. If `openai-sub` is capped, these are all out:

- `astra-high` (codex, gpt-6.3-astra, high)
- `astra-med` (codex, gpt-6.3-astra, medium)
- `astra-low` (codex, gpt-6.3-astra, low)

Do not probe a capped account to see if it recovered early. Use the recorded `retry_after`.

## Fallback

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

`max_hops` counts dispatches, not skips. A chain of five targets where three accounts are capped costs at most `max_hops` real attempts.

`fallback_forms` defaults to `defaults.fallback_forms` and a policy may override it. It filters chain hops only; a role's primary target runs regardless. With `[subscription]`, an API account is a valid account type but never a fallback.

A `manual` agent has no automated adapter, so it is always skipped as a fallback hop. Antigravity is not manual: it uses `agy -p` through `kind: cli`.

Form is `accounts[<model.account>].form`; it is not a field on a target. `confirm_cross_form` is checked against the **previous attempt's** form, not the primary's. Before the first attempt, the previous form is the primary's. A subscription → API → subscription walk asks twice if both crossings are configured.

## State

The state file is a cache of observed limits, not a scheduler.

- `quota` → `status: capped`, `retry_after` = parsed reset or `now + defaults.cooldown`.
- `rate` (second hit) → `status: capped`, `kind: rate`, `retry_after` = `now + defaults.rate_cooldown` (15m) or the `retry-after` value.
- `auth` → `status: blocked`, no automatic expiry.
- success on that account → remove a **cap**. A **block** stays until a human clears it.
- expired entries are ignored; `gc` removes them.

Never write a cap for a `model-missing` or `task` failure. A bad model id is a config bug, not a used-up account.

A model-specific cap is not an account cap. If the error names one model (a weekly Opus limit, for example), skip every target of that model for this run, including panel seats, and follow the policy to another model. Another model on the same account is eligible. Do not write an account entry. Write the account cap only when the error names the account or the plan, or a window shared across the account.

If two runs hit the same account at once, last write wins. That is acceptable: both observed the same cap. Do not add locking to a personal routing cache.

## Worked cases

### 1. OpenCode Go rate limit in the middle of a task

`implementation` runs on `flash-high` (DSH, OpenCode Go subscription). The plan returns `429 rate_limit_exceeded`. Wait once, retry; the retry also fails. Record a `rate` cap for `opencode-go` for `rate_cooldown` (15m), then walk `standard`:

- `astra-med` (OpenAI subscription) — usable. Run it.
- Report: `fallback: flash-high -> astra-med (opencode-go rate; policy=standard)`.

The task restarts from scratch on the new target with the same brief. Do not hand a half-finished artifact to the fallback as if it were verified.

### 2. A subscription cap with no fallback

`review` runs on `astra-med`. Codex returns `You've hit your usage limit. Try again at 3:00 PM.` Record `openai-sub` capped until 15:00. `independent` has a chain, so continue to `opus-high`. If the policy were `no-fallback`, stop and report:

```
stopped: astra-med (openai-sub quota, retry_after=2026-12-11T15:00:00Z)
policy=no-fallback has no chain. No work was run on another account.
```

Do not silently run the review on the parent model.

### 3. Claude 5-hour limit

`final-review` runs on `opus-high`. Claude Code returns `Claude usage limit reached. Resets at 14:00.` Record `anthropic-sub` capped. `independent` requires a different vendor from the parent. If the parent is DeepSeek, `astra-high` (OpenAI) qualifies; if the parent is Codex/OpenAI, `astra-high` does not, so try `flash-max`. Say which check ran.

### 4. Rejected model id

A target's slug is wrong for the installed CLI (`model not found`). Do not mark the account and do not retry the same slug. Move to the next target and report the bad slug. Fix the config before the next run.

### 5. Panel seat capped

`panel` uses `[flash-high, astra-high, opus-high]` with `select: all`. `openai-sub` is capped. Drop the `astra-high` seat, run the other two, and report:

```
panel: 2/3 seats (astra-high dropped: openai-sub quota until 15:00)
```

Below two seats, stop and report that the panel cannot run. A one-model panel is not a panel.

### 6. Judge with an unknown parent vendor

`judge` uses `select: cross_vendor`. The current model is not exposed to the tool. Take the first target, run it, and say `vendor check did not run`. Do not invent the parent's vendor from the harness name; the harness can host several vendors.

### 7. A single model is capped

`judgment` runs on `opus-high`. Claude Code returns a weekly Opus limit while Sonnet still answers. Skip every Opus target for the rest of the run, including `opus-max`. `standard` walks to `astra-med` (a different account) first, then `sonnet-high` (the same account, now eligible). Do not mark `anthropic-sub` capped; the account still works.

### 8. API is a type, not a fallback

`standard` lists `astra-med`, `sonnet-high`, `opus-high`, and `flash-high`. `fallback_forms: [subscription]`. Add an API target to the chain, for example a metered `gpt-api` on `form: api`. The resolver skips it with the other ineligible hops and continues to the next subscription target. Do not mark the account and do not ask; the policy already excludes it. Report the skip as `form not allowed`.

### 9. Task failure, not a limit

The implementation compiles but a test fails. That is a `task` failure. Retry once on the same target with the failing test and the relevant code. If it fails again, move to the next target in the policy chain. If that target also fails, stop and report every attempt. Do not record an account cap and do not touch `confirm_cross_form`.

## Effort adjustment

Apply at most one rule. A role's target already encodes the normal level; adjustment is for the exceptional case the role cannot know in advance.

```
base = target.effort
if delta > 0: effective = max(base, min(base + delta, ceiling))
if delta < 0: effective = min(base, max(base + delta, floor))
effective = highest level in model.efforts <= effective
```

Examples with `ceiling: xhigh`:

- `astra-med` + 1 (security or concurrency review) → `high`.
- `astra-high` + 1 (final review or multi-module change) → `xhigh`.
- `astra-low` − 2 (mechanical) → `low` (floor).
- `flash-high` + 1 → `xhigh`.
- `flash-high` + 2 → `xhigh` (ceiling), not `max`.
- `opus-high` + 1 → `xhigh`.
- `flash-max` + 1 → `max` (the positive delta never lowers the base, even though the ceiling is `xhigh`).

An explicit target at `max` stays at `max`; the ceiling does not demote a deliberate choice. A negative delta can still lower it for routine work.

## Reporting contract

Every dispatch ends with enough information that a reader can reproduce the choice:

```
route: role=implementation target=flash-high agent=dsh model=deepseek-v4.1-flash effort=high account=opencode-go form=api
```

On a switch:

```
fallback: flash-high -> astra-med (opencode-go rate; policy=standard; hop 1/2)
```

On a stop:

```
stopped: role=final-review target=opus-high (anthropic-sub quota; retry_after=...; policy=independent)
```

The report also names dropped panel seats, inherited efforts, and skipped vendor checks. Nothing else is required.
