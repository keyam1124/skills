# Routing policy

The exact order of decisions, and the cases that are easy to get wrong.

## Select a primary

Use `models.<id>.vendor`, falling back to the model account's `provider`. Apply `vendor: different_from_parent` and `select: cross_vendor` before checking availability. When the parent vendor is unknown, report the skipped check and keep the candidates. If the vendor filter removes every candidate, stop.

- `first` (default) and `cross_vendor` select one target. Prefer a user-named eligible candidate, otherwise use file order. If no candidate is usable and at least one reachable candidate is capped or blocked, start fallback from the preferred reachable candidate. If none are reachable, report the missing adapters and stop.
- `all` runs one seat per eligible target. Drop unavailable seats without replacement, including seats that fail after retries. Require at least two seats before dispatch and for a panel result. Each seat uses the same preflight checks.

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

Check the adapter and any model-specific limits as well as the account. Use `state.py check <account>` (exit 0 for usable, 3 for unavailable). Stop on a state read error.

## Failure handling

- `quota` and `auth` proceed directly to the state rules below. For `rate`, wait 30–60 seconds or the indicated delay and retry once. For `transient`, retry once. For `model-missing`, report the rejected slug and skip it for this run.
- For `task`, retry once with evidence and missing context. Raise effort by at most one supported step within the configured ceiling. A second task failure permits one final chain attempt on the same account under the filters below. Report the evidence and stop after that attempt. Task failures leave account state unchanged.
- Classify each new failure. Apply state changes before considering another target. A panel uses its seat rule above. For a single target, use the following chain when the primary is unavailable due to a limit or block, or after handling a failure.

## Fallback

Use the policy's `max_hops` and `fallback_forms`, then the corresponding defaults. With neither hop limit set, walk the chain once. Keep one cursor and attempt count for the entire task. A retry on the same target consumes no hop. `max_hops: 0` allows zero switches.

```
if policy.on_limit == "stop": report and stop
previous = primary
hops = 0
for target in chain:
    if hops >= max_hops: break
    skip primary and targets already tried
    skip manual targets, missing adapters and rejected slugs
    skip unavailable accounts and models capped for this run
    skip vendors excluded by the role or policy.require_different_vendor
    skip forms outside fallback_forms
    if task escalation and account(target) != account(previous): skip
    if confirm_cross_form and form(target) != form(previous): pause for approval
    announce the switch and dispatch
    hops += 1
    previous = target
    if success: return
    classify failure and update state
    if final task attempt: break
    apply failure handling before continuing
report attempts and skipped candidates
```

## State

Use `python3 ~/.agents/skills/model-routing/scripts/state.py` with `cap <account> --kind quota|rate|auth`. Prefer `--until` with an ISO reset timestamp, otherwise pass `--minutes` for a custom cooldown (defaults are 300 for quota and 15 for rate). Keep one entry per account and the latest 20 events. Store only non-sensitive diagnostic details.

- `quota` → `status: capped`, `retry_after` = parsed reset or `now + defaults.cooldown`.
- `rate` (second hit) → `status: capped`, `kind: rate`, `retry_after` = `now + defaults.rate_cooldown` (15m) or the `retry-after` value.
- `auth` → `status: blocked`, no automatic expiry.
- success on that account → remove a **cap**. A **block** stays until a human clears it.
- expired entries are ignored; `gc` removes them.

Never write a cap for a `model-missing` or `task` failure. A bad model id is a config bug, not a used-up account.

A model-specific cap is not an account cap. If the error names one model (a weekly Opus limit, for example), skip every target of that model for this run, including panel seats, and follow the policy to another model. Another model on the same account is eligible. Do not write an account entry. Write the account cap only when the error names the account or the plan, or a window shared across the account.

Serialize state updates. Use `clear <account>` after success for an expired cap. Reserve clearing an auth block for a human.

## Worked cases

### 1. OpenCode Go rate limit in the middle of a task

`implementation` runs on `flash-high` (DSH, OpenCode Go subscription). The plan returns `429 rate_limit_exceeded`. Wait once, retry; the retry also fails. Record a `rate` cap for `opencode-go` for `rate_cooldown` (15m), then walk `standard`:

- `astra-med` (OpenAI subscription) — usable. Run it.
- Report: `fallback: flash-high -> astra-med (opencode-go rate; policy=standard)`.

The task restarts from scratch on the new target with the same brief. Do not hand a half-finished artifact to the fallback as if it were verified.

### 2. A subscription cap with no fallback

For a DeepSeek parent, `review` runs on `astra-med`. Codex returns `You've hit your usage limit. Try again at 3:00 PM.` Record `openai-sub` capped until 15:00. `independent` has a chain, so skip the capped `astra-high` and continue to `opus-high`. If the policy were `no-fallback`, stop and report:

```
stopped: astra-med (openai-sub quota, retry_after=2026-12-11T15:00:00Z)
policy=no-fallback has no chain. No work was run on another account.
```

Do not silently run the review on the parent model.

### 3. Claude 5-hour limit

`final-review` runs on `opus-high`. Claude Code returns `Claude usage limit reached. Resets at 14:00.` Record `anthropic-sub` capped. `independent` requires a different vendor from the parent. If the parent is DeepSeek, `astra-high` (OpenAI) qualifies; if the parent is Codex/OpenAI, `astra-high` does not, so try `flash-max`. Say which check ran.

### 4. Rejected model id

A target's slug is wrong for the installed CLI (`model not found`). Do not mark the account and do not retry the same slug. Report the bad slug and apply the fallback policy. Fix the config before the next run.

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

### 8. Subscription-only fallback

`standard` lists `astra-med`, `sonnet-high`, `opus-high`, and `flash-high`. `fallback_forms: [subscription]`. Add an API target to the chain, for example a metered `gpt-api` on `form: api`. The resolver skips it with the other ineligible hops and continues to the next subscription target. Do not mark the account and do not ask; the policy already excludes it. Report the skip as `form not allowed`.

### 9. Failing test

`implementation` on `flash-high` fails the same test twice. The example `standard` chain offers only other accounts and the original target. Report both failures and stop. An eligible same-account alternative would get one final attempt.

## Effort adjustment

Apply the first matching `allocation.effort_adjust` rule. Record `effort=inherited` when the tool cannot set effort. A role's target already encodes the normal level; adjustment is for the exceptional case the role cannot know in advance.

```
base = effective = target.effort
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
route: role=implementation target=flash-high agent=dsh model=deepseek-v4.1-flash effort=high account=opencode-go form=subscription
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
